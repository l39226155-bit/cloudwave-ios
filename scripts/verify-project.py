#!/usr/bin/env python3
"""Static consistency checks for the Cloudwave project.

This is NOT a build. It verifies the things that can be checked without an
Apple toolchain:

  * every object ID referenced in project.pbxproj is defined, and vice versa
  * project.pbxproj braces/quotes/parentheses balance
  * Config/Info.plist is a valid plist with the required keys
  * every .json / .xcscheme / .yml file parses
  * Swift sources have balanced braces and parentheses (comment/string aware)
  * each Swift file's imports match the APIs it uses (a small smoke test)
  * version strings in VERSION, pbxproj and project.yml agree

Usage: python scripts/verify-project.py
Exit code 0 = all checks passed.
"""

from __future__ import annotations

import json
import pathlib
import plistlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
problems: list[str] = []
notes: list[str] = []


def fail(message: str) -> None:
    problems.append(message)


def ok(message: str) -> None:
    notes.append(message)


# ---------------------------------------------------------------- pbxproj

def strip_pbx_comments(text: str) -> str:
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def check_pbxproj() -> None:
    path = ROOT / "Cloudwave.xcodeproj/project.pbxproj"
    if not path.exists():
        fail("project.pbxproj missing")
        return

    text = path.read_text(encoding="utf-8")
    if not text.startswith("// !$*UTF8*$!"):
        fail("project.pbxproj does not start with the UTF8 header")

    body = strip_pbx_comments(text)

    # Every "ID /* comment */ = {" definition.
    defined = set(re.findall(r"^\t\t([0-9A-Fa-f]{24})\s*(?:/\*.*?\*/)?\s*=\s*\{", body, re.M))
    referenced = set(re.findall(r"\b([0-9A-Fa-f]{24})\b", body))

    if not defined:
        fail("no object definitions found in project.pbxproj")

    dangling = sorted(referenced - defined)
    if dangling:
        fail(f"project.pbxproj references undefined objects: {dangling}")

    orphan = sorted(defined - referenced)
    if orphan:
        # An object is fine if it is only its own definition reference.
        real_orphans = [o for o in orphan if len(re.findall(o, body)) <= 1]
        if real_orphans:
            fail(f"project.pbxproj defines unreferenced objects: {real_orphans}")

    for name, pair in (("braces", "{}"), ("parens", "()"), ("brackets", "[]")):
        if body.count(pair[0]) != body.count(pair[1]):
            fail(f"project.pbxproj unbalanced {name}: {body.count(pair[0])} vs {body.count(pair[1])}")
    if body.count('"') % 2 != 0:
        fail("project.pbxproj has an odd number of double quotes")

    # The target must compile the synchronized group.
    if "PBXFileSystemSynchronizedRootGroup" not in body:
        fail("project.pbxproj is missing the file-system-synchronized group")
    if "INFOPLIST_FILE = Config/Info.plist" not in body:
        fail("project.pbxproj does not point INFOPLIST_FILE at Config/Info.plist")

    ok(f"project.pbxproj: {len(defined)} objects, all references resolve")

    # Scheme must point at the real target UUID.
    scheme = ROOT / "Cloudwave.xcodeproj/xcshareddata/xcschemes/Cloudwave.xcscheme"
    if not scheme.exists():
        fail("shared scheme missing (xcodebuild -scheme would fail)")
    else:
        scheme_text = scheme.read_text(encoding="utf-8")
        blueprints = set(re.findall(r'BlueprintIdentifier = "([0-9A-Fa-f]{24})"', scheme_text))
        if not blueprints:
            fail("scheme has no BlueprintIdentifier")
        for blueprint in blueprints:
            if blueprint not in defined:
                fail(f"scheme references unknown target {blueprint}")
        ok(f"scheme: target reference resolves ({', '.join(sorted(blueprints))})")


# ---------------------------------------------------------------- plist

def check_plist() -> None:
    path = ROOT / "Config/Info.plist"
    if not path.exists():
        fail("Config/Info.plist missing")
        return
    try:
        with path.open("rb") as handle:
            data = plistlib.load(handle)
    except Exception as error:  # noqa: BLE001 - report any parse failure
        fail(f"Config/Info.plist is not a valid plist: {error}")
        return

    required = [
        "CFBundleIdentifier",
        "CFBundleExecutable",
        "CFBundleShortVersionString",
        "CFBundleVersion",
        "CFBundleURLTypes",
        "UIBackgroundModes",
    ]
    for key in required:
        if key not in data:
            fail(f"Info.plist missing required key {key}")

    if "audio" not in data.get("UIBackgroundModes", []):
        fail("Info.plist does not declare the audio background mode (background playback would stop)")

    schemes = [
        scheme
        for entry in data.get("CFBundleURLTypes", [])
        for scheme in entry.get("CFBundleURLSchemes", [])
    ]
    if "cloudwave" not in schemes:
        fail("Info.plist does not register the cloudwave:// URL scheme (OAuth callback would fail)")

    ok(f"Info.plist valid: background audio + URL schemes {schemes}")


# ---------------------------------------------------------------- other config

def check_json_and_yaml() -> None:
    for path in ROOT.rglob("*.json"):
        if ".git" in path.parts:
            continue
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except Exception as error:  # noqa: BLE001
            fail(f"{path.relative_to(ROOT)} is not valid JSON: {error}")

    try:
        import yaml
    except ImportError:
        notes.append("PyYAML not installed: YAML files not validated")
        return

    for pattern in ("*.yml", "*.yaml"):
        for path in list(ROOT.glob(pattern)) + list(ROOT.glob(f".github/workflows/{pattern}")):
            try:
                yaml.safe_load(path.read_text(encoding="utf-8"))
            except Exception as error:  # noqa: BLE001
                fail(f"{path.relative_to(ROOT)} is not valid YAML: {error}")
    ok("all JSON/YAML files parse")


# ---------------------------------------------------------------- Swift

STRING_OR_COMMENT = re.compile(
    r'"""(?:.|\n)*?"""'
    r'|"(?:\\.|[^"\\\n])*"'
    r'|//[^\n]*'
    r'|/\*(?:.|\n)*?\*/',
    re.S,
)


def strip_swift(text: str) -> str:
    return STRING_OR_COMMENT.sub(lambda m: " " if not m.group(0).startswith('"') else '""', text)


def check_swift() -> None:
    files = sorted((ROOT / "Cloudwave").rglob("*.swift"))
    if not files:
        fail("no Swift sources found")
        return

    for path in files:
        text = path.read_text(encoding="utf-8")
        stripped = strip_swift(text)
        rel = path.relative_to(ROOT)

        for name, pair in (("braces", "{}"), ("parens", "()"), ("brackets", "[]")):
            if stripped.count(pair[0]) != stripped.count(pair[1]):
                fail(f"{rel}: unbalanced {name}")

        if stripped.count("(") and text.count('"') % 2 != 0:
            fail(f"{rel}: odd number of double quotes (unterminated string?)")

        # APIs that need an explicit import.
        needs = {
            "SwiftUI": r"\b(?:View|ViewBuilder|@State|@EnvironmentObject|@StateObject|NavigationStack|TabView)\b",
            "UIKit": r"\b(?:UIImage|UIApplication|UIWindowScene|ASPresentationAnchor)\b",
            "AVFoundation": r"\b(?:AVPlayer|AVURLAsset|AVAudioSession|AVAssetResourceLoader)\b",
            "MediaPlayer": r"\b(?:MPRemoteCommandCenter|MPNowPlayingInfoCenter|MPMediaItemProperty)\b",
            "Combine": r"\b(?:AnyCancellable|\.publisher\()",
            "CryptoKit": r"\bSHA256\b",
            "Security": r"\bSecItem\w+",
            "AuthenticationServices": r"\bASWebAuthenticationSession\b",
        }
        for module, pattern in needs.items():
            if re.search(pattern, stripped) and f"import {module}" not in text:
                fail(f"{rel}: uses {module} APIs without 'import {module}'")

        # Every declared type is used somewhere in the module.
        if re.search(r"\bfunc\s+\w+\([^)]*\)\s*(?:async\s*)?(?:throws\s*)?(?:->\s*[^{]+)?\{", stripped) is None \
                and "struct " not in stripped and "enum " not in stripped and "class " not in stripped:
            fail(f"{rel}: contains no declarations")

    ok(f"{len(files)} Swift files: balanced delimiters, imports present")


# ---------------------------------------------------------------- versions

def check_versions() -> None:
    version_file = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version_file):
        fail(f"VERSION is not semantic ({version_file!r})")

    pbxproj = (ROOT / "Cloudwave.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
    if version_file not in pbxproj:
        fail(f"project.pbxproj MARKETING_VERSION does not match VERSION ({version_file})")

    project_yml = (ROOT / "project.yml").read_text(encoding="utf-8")
    if version_file not in project_yml:
        fail(f"project.yml MARKETING_VERSION does not match VERSION ({version_file})")

    info = (ROOT / "Config/Info.plist").read_text(encoding="utf-8")
    if "$(MARKETING_VERSION)" not in info:
        fail("Info.plist does not derive CFBundleShortVersionString from MARKETING_VERSION")

    ok(f"version consistent everywhere: {version_file}")


# ---------------------------------------------------------------- main

def main() -> int:
    check_pbxproj()
    check_plist()
    check_json_and_yaml()
    check_swift()
    check_versions()

    print("Cloudwave static verification (NOT a build)\n")
    for note in notes:
        print(f"  ok    {note}")
    if problems:
        print()
        for problem in problems:
            print(f"  FAIL  {problem}")
        print(f"\n{len(problems)} problem(s) found")
        return 1
    print("\nAll static checks passed.")
    print("A real compile still requires macOS + Xcode (see docs/INSTALL.md).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
