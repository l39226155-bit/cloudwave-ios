import AVFoundation
import Foundation

/// AVPlayer cannot be given custom HTTP headers, so the asset URL uses a
/// custom scheme that AVFoundation routes through this loader. Each intercepted
/// request is re-issued against the real SoundCloud URL with the OAuth header
/// and the original byte-range request preserved.
final class StreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate {

    enum LoaderError: LocalizedError {
        case badResponse

        var errorDescription: String? {
            "Der Stream konnte nicht geladen werden."
        }
    }

    let queue = DispatchQueue(label: "io.cloudwave.stream-loader")

    private let upstream: URL
    private let authorization: String
    private let urlSession: URLSession
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]

    /// Placeholder URL handed to AVURLAsset; every request for it is proxied.
    let localURL: URL

    init(upstream: URL, authorization: String) {
        self.upstream = upstream
        self.authorization = authorization
        self.localURL = URL(string: "\(AppConfig.streamScheme)://track/\(UUID().uuidString)")!

        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 300
        self.urlSession = URLSession(configuration: configuration)

        super.init()
    }

    func invalidate() {
        queue.async { [weak self] in
            guard let self else { return }
            self.tasks.values.forEach { $0.cancel() }
            self.tasks.removeAll()
        }
    }

    // MARK: - AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        var request = URLRequest(url: upstream)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        if let range = loadingRequest.request.value(forHTTPHeaderField: "Range") {
            request.setValue(range, forHTTPHeaderField: "Range")
        }

        let key = ObjectIdentifier(loadingRequest)
        let task = urlSession.dataTask(with: request) { [weak self] data, response, error in
            defer { self?.queue.async { self?.tasks.removeValue(forKey: key) } }

            if loadingRequest.isCancelled || loadingRequest.isFinished { return }

            if let error {
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                loadingRequest.finishLoading(with: LoaderError.badResponse)
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                loadingRequest.finishLoading(with: LoaderError.badResponse)
                return
            }

            if let contentInformation = loadingRequest.contentInformationRequest {
                contentInformation.isByteRangeAccessSupported = true
                if let mimeType = http.mimeType {
                    contentInformation.contentType = mimeType
                }
                // For a 206 response `expectedContentLength` is only the size of
                // the requested slice; the total comes from Content-Range.
                if let total = Self.totalLength(from: http) {
                    contentInformation.contentLength = total
                } else if http.expectedContentLength > 0 {
                    contentInformation.contentLength = http.expectedContentLength
                }
            }

            if let data, !data.isEmpty {
                loadingRequest.dataRequest?.respond(with: data)
            }
            loadingRequest.finishLoading()
        }

        queue.async { self.tasks[key] = task }
        task.resume()
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let key = ObjectIdentifier(loadingRequest)
        queue.async { [weak self] in
            self?.tasks.removeValue(forKey: key)?.cancel()
        }
    }

    // MARK: - Helpers

    /// Parses `Content-Range: bytes 0-1023/40960` and returns 40960.
    private static func totalLength(from response: HTTPURLResponse) -> Int64? {
        guard let range = response.value(forHTTPHeaderField: "Content-Range"),
              let slash = range.lastIndex(of: "/") else {
            return nil
        }
        let total = range[range.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        guard total != "*", let value = Int64(total), value > 0 else { return nil }
        return value
    }
}
