import Foundation

/// How a local request ended when no HTTP answer came back.
public enum TapoTransportError: Error, Equatable, Sendable {
    /// The connection could not be made, so none of the request was sent.
    case unreachable
    /// The connection was made and lost, or timed out; the request may have
    /// been sent.
    case noAnswer
}

/// The one place local HTTP to a bell happens. Tests use a fake transport.
public protocol TapoTransport: Sendable {
    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply
}

/// Plain HTTP to a local IPv4 address only. No redirects, no shared cookies,
/// no hostnames. A request that would leave the building's network is
/// refused before any byte is sent.
public struct URLSessionTapoTransport: TapoTransport {
    public static let maxReplyBytes = 256 * 1024

    public init() {}

    public func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        guard TapoAddress.allows(request.url) else { throw TapoTransportError.unreachable }

        let interval = max(0.01, timeout)
        var urlRequest = URLRequest(url: request.url, timeoutInterval: interval)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = interval
        configuration.timeoutIntervalForResource = interval
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        let delegate = TapoTransportDelegate(maxBytes: Self.maxReplyBytes)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.start(request: urlRequest, session: session, continuation: continuation)
            }
        } onCancel: {
            delegate.cancel()
        }
    }
}

private final class TapoTransportDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let maxBytes: Int
    private let lock = NSLock()
    private var continuation: CheckedContinuation<HTTPReply, Error>?
    private var task: URLSessionDataTask?
    private var cancelled = false
    private var response: HTTPURLResponse?
    private var data = Data()
    private var stopped = false

    init(maxBytes: Int) {
        self.maxBytes = maxBytes
    }

    func start(
        request: URLRequest, session: URLSession,
        continuation: CheckedContinuation<HTTPReply, Error>
    ) {
        lock.lock()
        if cancelled {
            lock.unlock()
            continuation.resume(throwing: TapoTransportError.noAnswer)
            return
        }
        self.continuation = continuation
        let task = session.dataTask(with: request)
        self.task = task
        lock.unlock()
        task.resume()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse {
            lock.lock()
            self.response = http
            lock.unlock()
            if http.expectedContentLength > Int64(maxBytes) {
                lock.lock()
                stopped = true
                lock.unlock()
                completionHandler(.cancel)
                finish(.failure(TapoTransportError.noAnswer))
                return
            }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        if self.data.count + data.count > maxBytes {
            stopped = true
            lock.unlock()
            dataTask.cancel()
            finish(.failure(TapoTransportError.noAnswer))
            return
        }
        self.data.append(data)
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(Self.map(error)))
            return
        }
        lock.lock()
        let response = self.response
        let body = self.data
        lock.unlock()
        guard let http = response else {
            finish(.failure(TapoTransportError.noAnswer))
            return
        }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            guard let name = name as? String else { continue }
            headers[name.lowercased()] = String(describing: value)
        }
        finish(.success(HTTPReply(status: http.statusCode, headers: headers, body: body)))
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    private static func map(_ error: Error) -> TapoTransportError {
        let code: Int
        if let urlError = error as? URLError {
            code = urlError.code.rawValue
        } else {
            let nsError = error as NSError
            guard nsError.domain == NSURLErrorDomain else { return .noAnswer }
            code = nsError.code
        }
        switch URLError.Code(rawValue: code) {
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
             .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff,
             .badURL, .unsupportedURL:
            return .unreachable
        default:
            return .noAnswer
        }
    }

    private func finish(_ result: Result<HTTPReply, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}
