import Foundation
import Network
import FrontBellCore

/// Tells whether the iPad has refused local network access.
///
/// `BellFinder` turns every connection problem into its own bell error, so it
/// cannot say why finding bells failed. A refused local network connection
/// fails at once with `EPERM` (or the DNS policy-denied code). This makes one
/// short connection to the router's address on the current Wi-Fi subnet and
/// watches for that refusal. Any other answer means access is not refused.
enum LocalNetworkCheck {
    static func isDenied(subnets: [LocalSubnet] = SystemLocalNetwork().subnets()) async -> Bool {
        guard let host = probeHost(in: subnets) else { return false }
        let probe = Probe(host: host)
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask { await probe.run() }
            group.addTask {
                try? await Task.sleep(for: .seconds(1.5))
                return false
            }
            let answer = await group.next() ?? false
            group.cancelAll()
            return answer
        }
    }

    /// The router on the first private Wi-Fi subnet, never a real bell's address.
    static func probeHost(in subnets: [LocalSubnet]) -> String? {
        for subnet in subnets {
            let parts = subnet.address.split(separator: ".")
            guard parts.count == 4, parts.allSatisfy({ Int($0) != nil }) else { continue }
            let prefix = parts.prefix(3).joined(separator: ".")
            let ownLast = Int(parts[3]) ?? 0
            return ownLast == 1 ? "\(prefix).2" : "\(prefix).1"
        }
        return nil
    }

    fileprivate static func isDenied(_ error: NWError) -> Bool {
        switch error {
        case .posix(let code):
            return code == .EPERM || code == .EACCES
        case .dns(let code):
            // kDNSServiceErr_PolicyDenied
            return code == -65555
        default:
            return false
        }
    }

    private final class Probe: @unchecked Sendable {
        private let host: String
        private let lock = NSLock()
        private let queue = DispatchQueue(label: "open-front-bell.local-network-check")
        private var continuation: CheckedContinuation<Bool, Never>?
        private var connection: NWConnection?
        private var finished = false

        init(host: String) {
            self.host = host
        }

        func run() async -> Bool {
            await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    lock.lock()
                    if finished {
                        lock.unlock()
                        continuation.resume(returning: false)
                        return
                    }
                    self.continuation = continuation
                    let connection = NWConnection(host: NWEndpoint.Host(host), port: 80, using: .tcp)
                    self.connection = connection
                    lock.unlock()
                    connection.stateUpdateHandler = { [weak self] state in
                        switch state {
                        case .ready:
                            self?.finish(false)
                        case .failed(let error), .waiting(let error):
                            if LocalNetworkCheck.isDenied(error) {
                                self?.finish(true)
                            } else if case .failed = state {
                                self?.finish(false)
                            }
                        default:
                            break
                        }
                    }
                    connection.start(queue: queue)
                }
            } onCancel: {
                self.finish(false)
            }
        }

        private func finish(_ answer: Bool) {
            lock.lock()
            guard !finished else {
                lock.unlock()
                return
            }
            finished = true
            let continuation = self.continuation
            self.continuation = nil
            let connection = self.connection
            self.connection = nil
            lock.unlock()
            connection?.cancel()
            continuation?.resume(returning: answer)
        }
    }
}
