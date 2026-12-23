import Foundation
import Network
import AlekCore

/// ELM327 Wi‑Fi ადაპტერი (TCP). ჩვეულებრივ 192.168.0.10:35000
final class WiFiLink: ByteLink, @unchecked Sendable {
    let name = "Wi‑Fi ადაპტერი"
    let isSimulation = false
    let host: String
    let port: UInt16
    private let q = DispatchQueue(label: "alek.wifi", qos: .userInitiated)
    private var connection: NWConnection?
    private var out: AsyncStream<LinkEvent>.Continuation?
    private var opening: CheckedContinuation<Void, Error>?

    init(host: String, port: UInt16) { self.host = host; self.port = port }

    func open() async throws -> AsyncStream<LinkEvent> {
        let (stream, k) = AsyncStream.makeStream(of: LinkEvent.self)
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            q.async { self.begin(k, c) }
        }
        return stream
    }

    private func begin(_ k: AsyncStream<LinkEvent>.Continuation, _ c: CheckedContinuation<Void, Error>) {
        drop(nil, LinkError.closed)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        let p = NWParameters(tls: nil, tcp: tcp)
        p.prohibitedInterfaceTypes = [.cellular]
        let n = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 35000, using: p)
        connection = n; out = k; opening = c
        n.stateUpdateHandler = { [weak self, weak n] s in
            guard let self, let n, self.connection === n else { return }
            switch s {
            case .ready:
                if let c = self.opening { self.opening = nil; c.resume(); self.receive(n) }
            case .failed, .cancelled: self.drop("კავშირი გაწყდა", LinkError.openFailed("ადაპტერი არ პასუხობს"))
            default: break
            }
        }
        n.start(queue: q)
        q.asyncAfter(deadline: .now() + 10) { [weak self, weak n] in
            guard let self, let n, self.connection === n, self.opening != nil else { return }
            self.drop(nil, LinkError.openFailed("ადაპტერი არ პასუხობს. შეამოწმე, რომ iPhone ადაპტერის Wi‑Fi ქსელშია"))
        }
    }

    private func receive(_ n: NWConnection) {
        n.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self, weak n] d, _, end, e in
            guard let self, let n, self.connection === n else { return }
            if let d, !d.isEmpty { self.out?.yield(.data([UInt8](d))) }
            if end || e != nil { self.drop("კავშირი გაწყდა", LinkError.closed) } else { self.receive(n) }
        }
    }

    private func drop(_ why: String?, _ e: Error) {
        let n = connection
        connection = nil
        if let c = opening { opening = nil; c.resume(throwing: e) }
        if let why { out?.yield(.closed(why)) }
        out?.finish(); out = nil
        n?.cancel()
    }

    func write(_ bytes: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            q.async {
                guard let n = self.connection, self.opening == nil else { c.resume(throwing: LinkError.notOpen); return }
                n.send(content: Data(bytes), completion: .contentProcessed { e in
                    if e != nil { c.resume(throwing: LinkError.closed) } else { c.resume() }
                })
            }
        }
    }

    func close() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in q.async { self.drop(nil, LinkError.closed); c.resume() } }
    }
}
