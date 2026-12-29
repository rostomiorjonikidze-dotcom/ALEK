import Foundation

/// დიაგნოსტიკური ბლოკის მისამართი
public struct ECUAddress: Hashable, Sendable, Codable {
    public var req: UInt32
    public var resp: UInt32?
    public var is29: Bool
    /// ISO‑TP გაფართოებული მისამართი (BMW: ბლოკის ნომერი 6F1-ზე, Toyota: 750-ის ქვებლოკი)
    public var ext: UInt8?
    /// ბაიტი, რომელიც პასუხის თავში უნდა იდგეს გაფართოებული მისამართისას
    public var respExt: UInt8?
    /// ბლოკი, რომელსაც ერთბაიტიანი მისამართი აქვს (req) და CAN-ის ჩვეულებრივი წესით არ იკითხება.
    /// fast, slow — K-Line; tp20 — VW-ის ჯგუფის TP 2.0 არხი CAN-ზე; vpw — GM-ის J1850 VPW
    public enum Line: String, Sendable, Codable { case fast, slow, tp20, vpw
        /// ძრავის ბლოკი უკვე გახსნილ OBD კავშირში: მხოლოდ სათაურია მისი საკუთარი
        case home
    }
    public var line: Line?
    /// შეცდომები VAG-ის ხუთნიშნა ნომრებითაა და არა P/C/B/U კოდით
    public var vag: Bool?
    public static func line(_ unit: UInt8, _ l: Line) -> ECUAddress { var a = ECUAddress(req: UInt32(unit), resp: UInt32(unit)); a.line = l; if l == .tp20 { a.vag = true }; return a }
    /// VAG-ის K-Line ბლოკი: 5-ბოდიანი გახსნა VAG-ის ნომრით (`ext`), მოთხოვნები — ბლოკის KWP მისამართზე
    public static func vagLine(_ number: UInt8, unit: UInt8) -> ECUAddress { var a = line(unit, .slow); a.ext = number; a.resp = nil; a.vag = true; return a }
    public init(req: UInt32, resp: UInt32? = nil, is29: Bool? = nil, ext: UInt8? = nil, respExt: UInt8? = nil) {
        self.req = req; self.resp = resp; self.is29 = is29 ?? (req > 0x7FF); self.ext = ext; self.respExt = respExt
    }
    public var label: String {
        if let l = line { return (l == .tp20 ? "TP2.0 " : l == .vpw ? "VPW " : "K-Line ") + String(format: "%02X", Int(req)) }
        let r = String(format: is29 ? "%08X" : "%03X", Int(isFunctional ? resp ?? req : req))
        return ext.map { r + String(format: "·%02X", Int($0)) } ?? r
    }
    public static let functional11 = ECUAddress(req: 0x7DF, resp: nil)
    public static let functional29 = ECUAddress(req: 0x18DB33F1, resp: nil)
    /// საერთო მოთხოვნა, რომელსაც ყველა OBD ბლოკი იღებს
    public var isFunctional: Bool { req == 0x7DF || req == 0x18DB33F1 }
    /// ბლოკი პასუხის იდენტიფიკატორის მიხედვით. არასტანდარტული იდენტიფიკატორისას მოთხოვნის მისამართი უცნობია და საერთო რჩება.
    public static func source(_ id: UInt32) -> ECUAddress { physical(forResponse: id) ?? ECUAddress(req: id > 0x7FF ? 0x18DB33F1 : 0x7DF, resp: id) }
    /// OBD-II ფიზიკური მისამართი პასუხის იდენტიფიკატორის მიხედვით
    public static func physical(forResponse id: UInt32) -> ECUAddress? {
        if (0x7E8...0x7EF).contains(id) { return ECUAddress(req: id - 8, resp: id) }
        if id & 0xFFFFFF00 == 0x18DAF100 { return ECUAddress(req: 0x18DA00F1 | (id & 0xFF) << 8, resp: id) }
        return nil
    }
}

public struct AdapterInfo: Sendable, Equatable, Codable {
    public var id = ""
    public var stn: String?
    public var voltage: Double?
    public var unsupported: Set<String> = []
    public var headers = true
    public var latencyMs = 0.0
    public var version: Double? {
        guard let r = id.range(of: #"v(\d+\.\d+)"#, options: .regularExpression) else { return nil }
        return Double(id[r].dropFirst())
    }
    public init() {}
    public func supports(_ c: String) -> Bool { !unsupported.contains(c) }
    /// 0…100: რამდენად სრულად ასრულებს ადაპტერი დიაგნოსტიკისთვის საჭირო ბრძანებებს
    public var score: Int {
        var s = 100
        for (c, w) in [("ATH", 30), ("ATSH", 25), ("ATCRA", 10), ("ATFCSH", 15), ("ATCEA", 5), ("ATCP", 5), ("ATST", 5), ("ATDPN", 5)] where unsupported.contains(c) { s -= w }
        if latencyMs > 250 { s -= 10 }
        return max(0, s)
    }
    public var gradeKA: String { score >= 90 ? "სრული" : score >= 65 ? "საკმარისი" : "შეზღუდული" }
}

/// ELM327 სესია: ინიციალიზაცია, პროტოკოლის ამოცნობა, მისამართები, მრავალკადრიანი გაცვლა, განმეორება.
public actor ELMSession {
    public let channel: ELMChannel
    public internal(set) var info = AdapterInfo()
    public internal(set) var proto: OBDProtocol = .auto
    /// პროტოკოლი, რომელზეც OBD-II პასუხობს (ცალკეულ ბლოკთან მუშაობისას `proto` დროებით შეიძლება შეიცვალოს)
    public private(set) var home: OBDProtocol = .auto
    public private(set) var obdResponds = false
    /// ადაპტერი თავისით გადაიტვირთა (კვების ვარდნა) — რამდენჯერ აღვადგინეთ
    public private(set) var recoveries = 0

    var header = ""
    var filter = ""
    var flow = ""
    var priority = ""
    var cea = ""
    var st = ""
    /// ბლოკი, რომელთანაც K-Line ახლა გახსნილია; touched — ადაპტერში K-Line-ის პარამეტრები შეცვლილია და უკან უნდა დაბრუნდეს
    public internal(set) var openUnit: ECUAddress?
    var touched = false
    /// TP 2.0: გახსნილი არხი და „ნედლი“ CAN რეჟიმი
    var tp: TPChannel?, raw20 = false

    public init(channel: ELMChannel) { self.channel = channel }

    // MARK: ერთდროული მოთხოვნები

    /// მისამართის დაყენება და მოთხოვნა ერთი განუყოფელი ნაბიჯია: ორი პარალელური ამოცანა ერთმანეთს სათაურს ვერ შეუცვლის.
    @TaskLocal private static var holding = false
    private var held = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func exclusive<T: Sendable>(_ f: () async throws -> T) async throws -> T {
        if Self.holding { return try await f() }
        if held { await withCheckedContinuation { waiting.append($0) } } else { held = true }
        defer { if waiting.isEmpty { held = false } else { waiting.removeFirst().resume() } }
        return try await Self.$holding.withValue(true) { try await f() }
    }

    // MARK: ქვედა დონე

    private func resetState() { header = ""; filter = ""; flow = ""; priority = ""; cea = ""; st = ""; openUnit = nil; touched = false; tp = nil; raw20 = false }

    /// AT ბრძანება. false — ადაპტერს ბრძანება არ აქვს (კლონი)
    @discardableResult
    func at(_ cmd: String, key: String? = nil, timeout: Double = 2) async throws -> Bool {
        let k = key ?? String(cmd.prefix { !$0.isNumber })
        if info.unsupported.contains(k) { return false }
        for attempt in 0..<2 {
            let r = try await query(cmd, timeout: timeout).uppercased()
            if r.contains("OK") { return true }
            if r.contains("?") {
                if attempt == 0 { continue }          // ერთი „?“ შეიძლება ხმაური იყოს
                info.unsupported.insert(k); return false
            }
            return true
        }
        return false
    }

    /// ადაპტერის ბრძანება, რომლის გამეორებაც უსაფრთხოა: დაგვიანებული პასუხი მთელ დიაგნოსტიკას არ უნდა აჩერებდეს
    private func query(_ cmd: String, timeout: Double) async throws -> String {
        for _ in 0..<2 { do { return try await channel.send(cmd, timeout: timeout).text } catch ELMFault.timeout {} }
        return try await channel.send(cmd, timeout: timeout).text
    }
    public func raw(_ cmd: String, timeout: Double = 5) async throws -> String { try await exclusive { try await self.channel.send(cmd, timeout: timeout).text } }

    // MARK: ადაპტერის მომზადება

    @discardableResult
    public func initialize() async throws -> AdapterInfo { try await exclusive { try await self.initializeNow() } }
    private func initializeNow() async throws -> AdapterInfo {
        resetState()
        info = AdapterInfo()
        var id = ""
        for c in ["ATZ", "ATZ", "ATWS", "ATI"] {
            if let r = try await optional({ try await self.channel.send(c, timeout: 4).text }), !r.isEmpty, r != "?" { id = r; break }
        }
        guard !id.isEmpty else { throw ELMFault.timeout }
        try await at("ATE0", key: "ATE"); try await at("ATL0", key: "ATL")
        if !id.uppercased().contains("ELM") && !id.uppercased().contains("OBD"), let r = try? await channel.send("ATI", timeout: 2).text, r != "?" { id = r }
        info.id = id.split(separator: "\r").map(String.init).last { $0.uppercased().contains("ELM") || $0.uppercased().contains("OBD") || $0.uppercased().contains("V") } ?? String(id.prefix(40))
        let t0 = Date()
        try await at("ATS0", key: "ATS")
        info.latencyMs = Date().timeIntervalSince(t0) * 1000
        info.headers = try await at("ATH1", key: "ATH")
        try await at("ATAT1", key: "ATAT")
        try await at("ATAL", key: "ATAL")
        try await at("ATCAF1", key: "ATCAF")
        if let s = try? await channel.send("STI", timeout: 2).text, s.uppercased().contains("STN") { info.stn = s }
        info.voltage = try? await readVoltage()
        return info
    }

    private func optional<T>(_ f: () async throws -> T) async throws -> T? {
        do { return try await f() } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch { return nil }
    }

    public func readVoltage() async throws -> Double? { try await exclusive { try await self.voltageNow() } }
    private func voltageNow() async throws -> Double? {
        let t = try await query("ATRV", timeout: 2).uppercased().replacingOccurrences(of: "V", with: "").trimmingCharacters(in: .whitespaces)
        guard let v = Double(t), v > 0.5, v < 40 else { return nil }
        info.voltage = v
        return v
    }

    // MARK: პროტოკოლი

    public struct Detection: Sendable, Equatable { public let proto: OBDProtocol; public let obdResponds: Bool }

    /// ჯერ ბოლო ცნობილი, შემდეგ ავტომატური, ბოლოს სათითაოდ ყველა პროტოკოლი.
    public func detectProtocol(preferred: OBDProtocol? = nil) async throws -> Detection { try await exclusive { try await self.detectNow(preferred: preferred) } }
    private func detectNow(preferred: OBDProtocol? = nil) async throws -> Detection {
        try await leaveLine()
        var alive: OBDProtocol?
        func probe(_ p: OBDProtocol, timeout: Double) async throws -> Bool {
            guard try await at("ATSP\(String(p.rawValue, radix: 16, uppercase: true))", key: "ATSP") else { return false }
            resetTarget()
            let t: String
            do { t = try await channel.send("0100", timeout: timeout).text } catch ELMFault.timeout { return false }
            let r = ResponseParser.parse(t, proto: p, headers: info.headers)
            if r.messages.contains(where: { $0.payload.starts(with: [0x41, 0x00]) }) { return true }
            // ფიქსირებულ CAN პროტოკოლზე „NO DATA“ ნიშნავს: სალტე ცოცხალია, მაგრამ OBD ბლოკი არ პასუხობს
            if p.isCAN, r.fault == .noData || !r.messages.isEmpty { alive = alive ?? p }
            return false
        }
        if let p = preferred, p != .auto, try await probe(p, timeout: 6) { return try await settle(p, obd: true) }
        if try await probe(.auto, timeout: 20) {
            if let p = try await currentProtocol() { return try await settle(p, obd: true) }
        }
        for p in [OBDProtocol.can11_500, .can29_500, .can11_250, .can29_250, .kwpFast, .kwpSlow, .iso9141, .j1850vpw, .j1850pwm] where p != preferred || alive != nil {
            if try await probe(p, timeout: p.isCAN ? 5 : 9) { return try await settle(p, obd: true) }
        }
        if let a = alive { return try await settle(a, obd: false) }
        throw ELMFault.unableToConnect
    }

    private func settle(_ p: OBDProtocol, obd: Bool) async throws -> Detection {
        if proto != p || !obd { try await at("ATSP\(String(p.rawValue, radix: 16, uppercase: true))", key: "ATSP") }
        resetTarget()
        proto = p; home = p; obdResponds = obd
        return Detection(proto: p, obdResponds: obd)
    }

    func resetTarget() { header = ""; filter = ""; flow = ""; priority = ""; cea = "" }

    private func currentProtocol() async throws -> OBDProtocol? {
        if info.supports("ATDPN") {
            let t = try await query("ATDPN", timeout: 2).uppercased().trimmingCharacters(in: .whitespaces)
            if t.contains("?") { info.unsupported.insert("ATDPN") } else if let c = t.last, let n = Int(String(c), radix: 16), let p = OBDProtocol(rawValue: n), p != .auto { return p }
        }
        let t = try await query("ATDP", timeout: 2).uppercased()
        if t.contains("15765") {
            let ext = t.contains("29"), slow = t.contains("250")
            return ext ? (slow ? .can29_250 : .can29_500) : (slow ? .can11_250 : .can11_500)
        }
        if t.contains("14230") { return t.contains("FAST") ? .kwpFast : .kwpSlow }
        if t.contains("9141") { return .iso9141 }
        if t.contains("VPW") { return .j1850vpw }
        if t.contains("PWM") { return .j1850pwm }
        // ვერც ATDP: ვცნობთ კადრის ფორმით
        let r = try await channel.send("0100", timeout: 6).text
        guard let l = r.split(separator: "\r").map({ $0.filter { $0 != " " } }).first(where: { $0.uppercased().contains("4100") }) else { return nil }
        if l.count % 2 == 1 { return .can11_500 }
        return l.uppercased().hasPrefix("18DA") ? .can29_500 : .kwpFast
    }

    /// კავშირის აღდგენა იმავე პროტოკოლით
    public func reconnect() async throws { try await exclusive { try await self.reconnectNow() } }
    private func reconnectNow() async throws {
        let p = touched ? home : proto, o = obdResponds
        await channel.close()
        try await channel.open()
        try await initialize()
        if p != .auto { try await at("ATSP\(String(p.rawValue, radix: 16, uppercase: true))", key: "ATSP") }
        proto = p; obdResponds = o
        recoveries += 1
    }

    /// კვების ვარდნისას ადაპტერი თავიდან ირთვება და პარამეტრებს კარგავს
    func recoverReset() async throws {
        recoveries += 1
        let p = touched ? home : proto, o = obdResponds
        try await initialize()
        try await at("ATSP\(String(p.rawValue, radix: 16, uppercase: true))", key: "ATSP")
        proto = p; obdResponds = o
    }

    // MARK: K-Line-ის ცალკეული ბლოკები

    /// ბლოკთან კავშირის გახსნა მისი საკუთარი მისამართით. busInit — ამ მისამართზე არავინ პასუხობს.
    public func open(unit a: ECUAddress) async throws { try await exclusive { try await self.openNow(a) } }
    private func openNow(_ a: ECUAddress) async throws {
        guard let kind = a.line, openUnit != a else { return }
        if kind == .tp20 { return try await openTP(a) }
        if kind == .vpw { return try await openVPW(a) }
        if kind == .home { return try await openHome(a) }
        // სათაურების გარეშე გრძელი K-Line პასუხი ვერ გაიშიფრება
        guard info.headers else { throw ELMFault.unknownCommand }
        try await closeUnit()
        if raw20 { try await leaveRaw() }
        let u = String(format: "%02X", Int(a.req & 0xFF)), p: OBDProtocol = kind == .fast ? .kwpFast : .kwpSlow, start = kind == .fast ? "ATFI" : "ATSI"
        guard info.supports(start) else { throw ELMFault.unknownCommand }
        touched = true
        guard try await at("ATSP\(p.rawValue)", key: "ATSP") else { throw ELMFault.unknownCommand }
        proto = p; resetTarget()
        // მისამართის გარეშე ინიციალიზაცია ძრავის ბლოკს გახსნიდა და მისი პასუხი სხვას მიეწერებოდა
        guard try await at("ATSH81" + u + "F1", key: "ATSH") else { throw ELMFault.unknownCommand }
        if kind == .slow { guard try await at("ATIIA" + (a.ext.map { String(format: "%02X", Int($0)) } ?? u), key: "ATIIA") else { throw ELMFault.unknownCommand } }
        try await at("ATWM81" + u + "F13E", key: "ATWM")
        if st != "64" { try await at("ATST64", key: "ATST"); st = "64" }
        for attempt in 0..<2 {
            let t = try await channel.send(start, timeout: kind == .fast ? 6 : 12).text.uppercased()
            if t.contains("ELM327") { try await recoverReset(); throw ELMFault.busInit }
            if t.contains("OK") { header = "81" + u + "F1"; openUnit = a; return }
            guard t.contains("?") else { throw ELMFault.busInit }
            if attempt == 1 { info.unsupported.insert(start); throw ELMFault.unknownCommand }
        }
    }
    /// OBD-ს კავშირი რჩება, იცვლება მხოლოდ სათაური: ზოგი ძრავის ბლოკი თავის მისამართზე ხელახალ გახსნას არ პასუხობს.
    /// ISO 9141-ის კადრს სხვა სათაური აქვს და იქ ეს გზა არ არსებობს.
    private func openHome(_ a: ECUAddress) async throws {
        guard info.headers, home.isKWP else { throw ELMFault.busInit }
        try await leaveLine()
        let h = "81" + String(format: "%02X", Int(a.req & 0xFF)) + "F1"
        guard try await at("ATSH" + h, key: "ATSH") else { throw ELMFault.unknownCommand }
        touched = true; header = h; openUnit = a
        if st != "64" { try await at("ATST64", key: "ATST"); st = "64" }
    }
    func closeUnit() async throws {
        guard let o = openUnit else { return }
        openUnit = nil
        if o.line == .tp20 { return try await closeTP() }
        if o.line == .vpw || o.line == .home { return }
        do { _ = try await channel.send("82", timeout: 3) } catch ELMFault.linkClosed { throw ELMFault.linkClosed } catch {}     // StopCommunication
        try await at("ATPC", key: "ATPC")
    }
    /// ძირითად პროტოკოლზე დაბრუნება. ATSP საინიციალიზაციო მისამართს არ აბრუნებს, ამიტომ ის ცალკე ისმება.
    public func leaveUnits() async throws { try await exclusive { try await self.leaveLine() } }
    func leaveLine() async throws {
        guard touched else { return }
        try await closeUnit()
        if raw20 { return try await leaveRaw() }
        try await at("ATIIA33", key: "ATIIA")
        if home.isKWP { try await at("ATWMC133F13E", key: "ATWM") } else if home == .iso9141 { try await at("ATWM686AF10100", key: "ATWM") }
        try await at("ATST32", key: "ATST"); st = ""
        try await at("ATSP\(String(home.rawValue, radix: 16, uppercase: true))", key: "ATSP")
        proto = home; resetTarget(); touched = false
    }

    // MARK: მისამართი

    private func select(_ a: ECUAddress, responseMs: Int) async throws {
        if a.line != nil { return try await openNow(a) }
        try await leaveLine()
        if openUnit?.line == .vpw { openUnit = nil }
        if proto.isCAN, a.is29 != proto.is29bit {
            let p: OBDProtocol = a.is29 ? (proto == .can11_250 ? .can29_250 : .can29_500) : (proto == .can29_250 ? .can11_250 : .can11_500)
            try await at("ATSP\(p.rawValue)", key: "ATSP")
            proto = p; resetTarget()
        }
        // გაფართოებული მისამართი
        let e = a.ext.map { String(format: "%02X", Int($0)) } ?? ""
        if e != cea, proto.isCAN {
            let ok = try await at("ATCEA" + e, key: "ATCEA")
            if !ok && !e.isEmpty { throw ELMFault.unknownCommand }
            cea = e
        }
        let functional = a.req == 0x7DF || a.req == 0x18DB33F1
        if a.is29 {
            let pr = String(format: "%02X", Int(a.req >> 24))
            if pr != priority { try await at("ATCP" + pr, key: "ATCP"); priority = pr }
        }
        let h = a.is29 ? String(format: "%06X", Int(a.req & 0xFFFFFF)) : String(format: "%03X", Int(a.req))
        if h != header {
            // ATSH-ის გარეშე ადაპტერი მხოლოდ ფუნქციურ მოთხოვნას აგზავნის; მასზე ძრავის ბლოკი მაინც პასუხობს
            guard try await at("ATSH" + h, key: "ATSH") || functional || a.req == 0x7E0 || a.req == 0x18DA10F1 else { throw ELMFault.unknownCommand }
            header = h
        }
        guard proto.isCAN else { return }
        let f = a.resp.map { String(format: a.is29 ? "%08X" : "%03X", Int($0)) } ?? ""
        if f != filter {
            if f.isEmpty {
                if !(try await at("ATCRA", key: "ATCRA")) { try await at("ATAR", key: "ATAR") }
            } else if !(try await at("ATCRA" + f, key: "ATCRA")) {
                // ძველი კლონი: იგივე ფილტრი ნიღბით
                try await at("ATCF" + f, key: "ATCF"); try await at("ATCM" + (a.is29 ? "1FFFFFFF" : "7FF"), key: "ATCM")
            }
            filter = f
        }
        let fl = functional ? "auto" : (a.is29 ? String(format: "%08X", Int(a.req)) : h) + "|" + e
        if fl != flow {
            if functional { try await at("ATFCSM0", key: "ATFCSM") }
            else if try await at("ATFCSH" + String(fl.prefix { $0 != "|" }), key: "ATFCSH") {
                try await at("ATFCSD" + e + "300000", key: "ATFCSD")
                try await at("ATFCSM1", key: "ATFCSM")
            }
            flow = fl
        }
        let s = String(format: "%02X", min(255, max(8, responseMs / 4)))
        if s != st { try await at("ATST" + s, key: "ATST"); st = s }
    }

    // MARK: გაცვლა

    public static func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02X", Int($0)) }.joined() }

    /// გაგზავნა მისამართზე; აბრუნებს ყველა ბლოკის შეტყობინებას.
    public func exchange(_ payload: [UInt8], to a: ECUAddress, timeout: Double = 6, responseMs: Int = 200, retries: Int = 2, frames: Int? = nil) async throws -> ParsedReply { try await exclusive { try await self.exchangeNow(payload, to: a, timeout: timeout, responseMs: responseMs, retries: retries, frames: frames) } }
    private func exchangeNow(_ payload: [UInt8], to a: ECUAddress, timeout: Double = 6, responseMs: Int = 200, retries: Int = 2, frames: Int? = nil) async throws -> ParsedReply {
        guard payload.count <= (a.line == .tp20 ? 5 : a.ext == nil || a.line != nil ? 7 : 6) else { throw ELMFault.malformed("მოთხოვნა ძალიან გრძელია") }
        var last: ELMFault = .timeout
        for attempt in 0...retries {
            do {
                try Task.checkCancellation()
                try await select(a, responseMs: attempt == 0 ? responseMs : min(1000, responseMs * 2))
                if a.line == .tp20 {
                    do { let m = try await transferTP(payload); return ParsedReply(messages: [ECUMessage(source: a.req, payload: m)]) } catch let f as ELMFault where f != .linkClosed {
                        // არხი დაიხურა ან პასუხი დაიკარგა: მომდევნო ცდა ახალ არხს ხსნის
                        if (try? await closeUnit()) == nil { openUnit = nil; tp = nil }
                        last = f == .noData ? .noData : f
                        if attempt < retries { continue }
                        throw last
                    }
                }
                let cmd = Self.hex(payload) + (attempt == 0 ? frames.map { String($0, radix: 16, uppercase: true) } ?? "" : "")
                let text = try await channel.send(cmd, timeout: timeout).text
                if text.uppercased().contains("ELM327") {         // ადაპტერი გადაიტვირთა მუშაობისას
                    try await recoverReset()
                    last = .adapterError("RESET"); continue
                }
                var r = ResponseParser.parse(text, proto: proto, headers: info.headers, ext: a.ext != nil && a.line == nil)
                if !info.headers { r.messages = r.messages.map { ECUMessage(source: a.resp ?? engineResponse, payload: $0.payload, complete: $0.complete) } }
                else if let want = a.resp { r.messages.removeAll { $0.source != want } }
                if a.line == nil, a.ext != nil, let x = a.respExt { let ok = Set(r.frames.filter { $0.data.first == x }.map(\.id)); r.messages.removeAll { !ok.contains($0.source) } }
                if !r.messages.contains(where: \.complete) {
                    let f = r.fault ?? .noData
                    last = f
                    if let l = a.line, l != .vpw, f == .noData || f == .busInit, attempt < retries { openUnit = nil; continue }     // ბლოკმა კავშირი დახურა: თავიდან ვხსნით
                    if f.retryable { continue }
                    throw f
                }
                if r.messages.contains(where: { !$0.complete }), attempt < retries { last = r.fault ?? .malformed(""); continue }
                r.messages.removeAll { !$0.complete }
                return r
            } catch let f as ELMFault {
                last = f
                if f == .linkClosed || !f.retryable { throw f }
            }
        }
        throw last
    }

    /// ფიზიკური მოთხოვნა ერთ ბლოკზე. აბრუნებს დადებით პასუხს სრულად (SID+0x40 …); უარყოფითი პასუხი — ELMFault.negative
    public func request(_ payload: [UInt8], to a: ECUAddress, timeout: Double = 6, responseMs: Int = 200, retries: Int = 2) async throws -> [UInt8] {
        var ms = responseMs
        for round in 0..<4 {
            let r = try await exchange(payload, to: a, timeout: timeout, responseMs: ms, retries: retries)
            if let m = r.messages.first(where: { Self.matches($0.payload, payload) }) { return m.payload }
            let neg = r.messages.compactMap { m in m.payload.count >= 3 && m.payload[0] == 0x7F && m.payload[1] == payload[0] ? m.payload[2] : nil }
            guard let code = neg.last else { throw ELMFault.malformed(Self.hex(r.messages.first?.payload ?? [])) }
            if code == 0x78 || code == 0x21, round < 3 {     // „ველოდო“ / „დაკავებულია“
                ms = 1000
                try await Task.sleep(nanoseconds: UInt64(0.3 * channel.timeScale * 1e9))
                continue
            }
            throw ELMFault.negative(service: payload[0], code: code)
        }
        throw ELMFault.timeout
    }

    /// პასუხი ეკუთვნის ამ მოთხოვნას? (სერვისი და იდენტიფიკატორის ექო)
    static func matches(_ r: [UInt8], _ q: [UInt8]) -> Bool {
        guard let s = q.first, r.first == s &+ 0x40 else { return false }
        switch s {
        case 0x21, 0x01, 0x06, 0x09, 0x1A: return q.count < 2 || (r.count > 1 && r[1] == q[1])
        case 0x22: return r.count >= 3 && q.count >= 3 && r[1] == q[1] && r[2] == q[2]
        case 0x02: return q.count < 2 || (r.count > 1 && r[1] == q[1])
        case 0x19: return q.count < 2 || (r.count > 1 && r[1] == q[1])
        default: return true
        }
    }

    /// სათაურების გარეშე ვერ ვიგებთ, რომელმა ბლოკმა უპასუხა: პასუხი ძრავის ბლოკს მიეწერება
    private var engineResponse: UInt32 { !home.isCAN ? 0x10 : home.is29bit ? 0x18DAF110 : 0x7E8 }
    public var functional: ECUAddress { home.is29bit ? .functional29 : .functional11 }

    /// ფუნქციური OBD მოთხოვნა: ყველა ბლოკის დადებითი პასუხი
    public func obd(_ payload: [UInt8], timeout: Double = 8, frames: Int? = nil) async throws -> [ECUMessage] { try await exclusive { try await self.obdNow(payload, timeout: timeout, frames: frames) } }
    private func obdNow(_ payload: [UInt8], timeout: Double = 8, frames: Int? = nil) async throws -> [ECUMessage] {
        try await leaveLine()
        if openUnit?.line == .vpw { openUnit = nil }
        let r: ParsedReply
        if proto.isCAN { r = try await exchange(payload, to: functional, timeout: timeout, frames: frames) }
        else {
            if !header.isEmpty { // K-Line/J1850: ნაგულისხმევი სათაური
                try await at("ATSP\(String(proto.rawValue, radix: 16, uppercase: true))", key: "ATSP"); resetTarget()
            }
            var out: ParsedReply?
            var last: ELMFault = .noData
            for _ in 0..<3 {
                do {
                    let text = try await channel.send(Self.hex(payload), timeout: timeout).text
                    if text.uppercased().contains("ELM327") { try await recoverReset(); last = .adapterError("RESET"); continue }
                    let p = ResponseParser.parse(text, proto: proto, headers: info.headers)
                    if p.messages.contains(where: \.complete) { out = p; if !p.messages.contains(where: { !$0.complete }) { break } } else { last = p.fault ?? .noData; if !last.retryable { break } }
                } catch let f as ELMFault { last = f; if !f.retryable { throw f } }
            }
            guard var o = out else { throw last }
            if !info.headers { o.messages = o.messages.map { ECUMessage(source: engineResponse, payload: $0.payload, complete: $0.complete) } }
            o.messages.removeAll { !$0.complete }
            r = o
        }
        let ok = r.messages.filter { $0.payload.first == payload[0] &+ 0x40 }
        if ok.isEmpty {
            if let n = r.messages.first(where: { $0.payload.first == 0x7F && $0.payload.count >= 3 }) { throw ELMFault.negative(service: payload[0], code: n.payload[2]) }
            throw ELMFault.noData
        }
        return ok
    }

    /// GMLAN $A9: შეცდომები მოდის ცალკეული UUDT კადრებით (0x5xx), ამიტომ ფორმატირება დროებით გამოირთვება
    public func gmlanDTC(_ a: ECUAddress, uudt: UInt32, mask: UInt8 = 0x12) async throws -> [[UInt8]] { try await exclusive { try await self.gmlanNow(a, uudt: uudt, mask: mask) } }
    private func gmlanNow(_ a: ECUAddress, uudt: UInt32, mask: UInt8 = 0x12) async throws -> [[UInt8]] {
        try await select(ECUAddress(req: a.req, resp: uudt), responseMs: 400)
        guard try await at("ATCAF0", key: "ATCAF") else { throw ELMFault.unknownCommand }
        defer { filter = "?" }
        do {
            let t = try await channel.send(Self.hex([0x03, 0xA9, 0x81, mask]), timeout: 6).text
            try await at("ATCAF1", key: "ATCAF")
            let r = ResponseParser.parse(t, proto: proto, headers: true)
            if r.frames.isEmpty { throw r.fault ?? .noData }
            // სია მთავრდება ცარიელი ჩანაწერით; მის გარეშე ან დაზიანებული სტრიქონით სია სრული არ არის
            let own = r.frames.filter { $0.id == uudt && $0.data.first == 0x81 }
            if r.fault != nil || !own.contains(where: { $0.data.count >= 4 && $0.data[1...3].allSatisfy { $0 == 0 } }) { throw r.fault ?? .malformed("GMLAN") }
            return r.frames.filter { $0.id == uudt && $0.data.first == 0x81 && $0.data.count >= 5 }.map(\.data)
        } catch {
            if (error as? ELMFault) != .linkClosed { _ = try? await at("ATCAF1", key: "ATCAF") }
            throw error
        }
    }
}
