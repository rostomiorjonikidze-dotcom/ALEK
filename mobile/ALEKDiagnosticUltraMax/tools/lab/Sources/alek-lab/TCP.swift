import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif
import AlekCore

/// Wi-Fi ELM327-ის მსგავსი TCP კავშირი ლაბორატორიისთვის: ძრავა გარე (Python) ემულატორებს ელაპარაკება
final class TCPLink: ByteLink, @unchecked Sendable {
    let name: String, isSimulation = true
    private let port: UInt16
    private var fd: Int32 = -1
    init(port: UInt16) { self.port = port; name = "TCP \(port)" }

    func open() async throws -> AsyncStream<LinkEvent> {
        #if canImport(Glibc)
        let s = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let s = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard r == 0 else { throw LinkError.openFailed("\(errno)") }
        fd = s
        let (st, c) = AsyncStream<LinkEvent>.makeStream()
        Thread.detachNewThread {
            var b = [UInt8](repeating: 0, count: 4096)
            while true { let n = recv(s, &b, 4096, 0); if n <= 0 { break }; c.yield(.data(Array(b[0..<n]))) }
            c.yield(.closed("tcp")); c.finish()
        }
        return st
    }
    func write(_ b: [UInt8]) async throws { let n = send(fd, b, b.count, 0); if n != b.count { throw LinkError.closed } }
    func close() async { if fd >= 0 { shutdown(fd, Int32(2)); Foundation.close(fd); fd = -1 } }
}

enum TCPRun {
    /// tcp --port N --make M --model X --year Y [--live] : შედეგი JSON-ად
    static func run(_ cat: Catalog) async throws {
        let e = DiagnosticEngine(link: TCPLink(port: UInt16(opt("port")!)!), catalog: cat, timeScale: Double(opt("scale") ?? "0.3")!)
        if opt("quick") != nil {   // იგივე თანმიმდევრობა, რასაც აპი აკეთებს: დაკავშირება → VIN → სენსორები, დიაგნოსტიკის გარეშე
            _ = try await e.connect(); try await e.detect()
            let v = try await e.readVIN()?.text ?? "", c = try await e.saeCommands(), k = DiagnosticEngine.key(c), r = try await e.poll(k)
            for l in await e.channel.log { FileHandle.standardError.write(Data(((l.out ? "> " : "< ") + l.text.replacingOccurrences(of: "\r", with: " / ") + "\n").utf8)) }
            print("VIN \(v), ბრძანება \(c.count), მთავარი \(k.count), წაკითხული \(r.count)"); await e.disconnect(); return
        }
        let rep = try await e.fullScan(vehicle: VehicleProfile(make: opt("make") ?? "", model: opt("model") ?? "", year: opt("year").flatMap { Int($0) })) { _ in }
        var o: [String: Any] = ["vin": rep.vin?.text ?? "", "proto": rep.proto.rawValue, "obd": rep.obdResponds, "voltage": rep.voltage ?? 0]
        o["modules"] = rep.modules.filter(\.reachable).map { m -> [String: Any] in ["req": m.address.label, "resp": m.address.resp.map { String($0, radix: 16) } ?? "", "dtcRead": m.dtcRead, "health": m.health.rawValue, "dtcs": m.dtcs.map(\.raw.full).sorted(), "titles": m.dtcs.map(\.info.titleKA), "ident": m.ident.map { "\($0.title)=\($0.value)" }] }
        o["calibration"] = rep.calibration.map(\.value)
        if let r = rep.readiness { o["readiness"] = r.monitors.filter(\.available).map { "\($0.titleKA)=\($0.complete)" } }
        var live: [String: Any] = [:]
        for r in try await e.poll(try await e.saeCommands()) { live[r.id] = ["ka": r.titleKA, "v": r.number.map { $0 as Any } ?? r.text, "u": r.unit] }
        o["live"] = live
        if opt("log") != nil { for l in await e.channel.log { FileHandle.standardError.write(Data(((l.out ? "> " : "< ") + l.text.replacingOccurrences(of: "\r", with: " / ") + "\n").utf8)) } }
        await e.disconnect()
        print(String(decoding: try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self))
    }
}
