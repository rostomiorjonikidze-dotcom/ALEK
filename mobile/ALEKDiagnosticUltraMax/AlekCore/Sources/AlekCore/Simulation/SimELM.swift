import Foundation

/// ადაპტერის ქცევა: ნამდვილი ELM327 v1.5/v2.x, იაფი კლონები, STN
public struct AdapterProfile: Sendable, Equatable {
    public var name: String
    public var banner: String
    public var unsupported: Set<String> = []       // ბრძანებების პრეფიქსები, რომლებზეც „?“ ბრუნდება
    public var echoStuck = false                    // ATE0-ს არ ემორჩილება
    public var spacesStuck = false                  // ATS0-ს არ ემორჩილება
    public var linefeeds = false
    public var nulls = false                        // პასუხში შემთხვევით 0x00 ბაიტებს ურევს
    public var chunk = 20                           // BLE პაკეტი
    public var latency = 0.0                        // წამი ერთ ბრძანებაზე
    public var stn = false
    public var openFilter = false                   // ნაგულისხმევი ფილტრი 7E8–7EF არ აქვს: ყველა პასუხს აჩვენებს
    public var pins: Set<Int> = [7]                 // K-Line-ის კონტაქტები: გადამყვანი კაბელით ემატება 1 (ABS) ან 3 (ბალიშები)
    public var bufferFrames = 512                   // ამაზე მეტ კადრზე „BUFFER FULL“
    public init(name: String, banner: String) { self.name = name; self.banner = banner }

    public static let genuine15 = AdapterProfile(name: "ELM327 v1.5", banner: "ELM327 v1.5")
    public static let genuine22 = AdapterProfile(name: "ELM327 v2.2", banner: "ELM327 v2.2")
    public static let stn = { var a = AdapterProfile(name: "OBDLink (STN)", banner: "ELM327 v1.4b"); a.stn = true; return a }()
    public static let clone21 = { var a = AdapterProfile(name: "კლონი v2.1", banner: "ELM327 v2.1"); a.unsupported = ["ATCRA", "ATCEA", "ATAL", "ATCP", "ATFCS", "STI"]; a.linefeeds = true; return a }()
    public static let cloneWeak = { var a = AdapterProfile(name: "სუსტი კლონი", banner: "OBDII  v1.5"); a.unsupported = ["ATCRA", "ATCEA", "ATAL", "ATAT", "ATDPN", "ATFCS", "ATCP", "ATCAF", "STI", "ATCF", "ATCM", "ATFI", "ATSI", "ATIIA", "ATWM"]; a.echoStuck = true; a.spacesStuck = true; a.nulls = true; return a }()
    public static let noHeaders = { var a = AdapterProfile(name: "კლონი სათაურების გარეშე", banner: "ELM327 v1.0"); a.unsupported = ["ATH", "ATCRA", "ATCEA", "ATAL", "ATAT", "ATFCS", "ATCP", "ATSH", "ATCF", "ATCM", "STI", "ATFI", "ATSI", "ATIIA", "ATWM"]; return a }()
    public static let slow = { var a = AdapterProfile(name: "ნელი კლონი", banner: "ELM327 v1.5"); a.latency = 0.4; a.chunk = 8; return a }()
    public static let all: [AdapterProfile] = [.genuine15, .genuine22, .stn, .clone21, .cloneWeak, .noHeaders, .slow]
}

/// რა უნდა გაფუჭდეს და როდის
public struct FaultPlan: Sendable, Equatable {
    public var dropLinkAtCommands: Set<Int> = []
    public var silentAtCommands: Set<Int> = []      // ადაპტერი არ პასუხობს
    /// პასუხი სწორია, მაგრამ აპის ლოდინის დროზე გვიან მოდის. ადაპტერი ამ დროს სხვა ბრძანებას არ იღებს და შემდეგ რიგში მდგომებს ასრულებს.
    public var lateAtCommands: Set<Int> = []
    public var hangAtCommands: Set<Int> = []        // ადაპტერი იჭედება და მხოლოდ ხელახალი დაკავშირება შველის
    public var lateBy = 0.0                         // წამი, ნამდვილი დრო
    public var resetAtCommands: Set<Int> = []       // კვების ვარდნა: ბანერი პასუხის ნაცვლად
    public var corruptRate = 0.0                    // კადრის ხაზის დაზიანების ალბათობა
    public var loseFrameRate = 0.0
    public var duplicateRate = 0.0
    public var busErrorRate = 0.0
    public var failOpens = 0                        // რამდენი ხელახალი დაკავშირება ჩავარდეს
    public init() {}
}

/// ELM327-ის პროგრამული მოდელი. არის სიმულაცია და ყოველთვის ასე აღინიშნება.
public final class SimELM: ByteLink, @unchecked Sendable {
    public let name: String
    public let isSimulation = true
    public let vehicle: SimVehicle
    public let profile: AdapterProfile
    public private(set) var commands = 0
    public private(set) var history: [String] = []
    public private(set) var injected = 0
    private var plan: FaultPlan
    private var rng: SeededRNG
    private let q = DispatchQueue(label: "sim.elm")
    private var out: AsyncStream<LinkEvent>.Continuation?
    private var input: [UInt8] = []
    private var opened = false

    private var echo = true, lf = false, spaces = true, headers = false, caf = true
    private var sp: OBDProtocol = .auto, active: OBDProtocol = .auto
    private var header: UInt32 = 0x7DF, headerSet = false
    private var priority: UInt32 = 0x18
    private var cra: UInt32?, cf: UInt32?, cm: UInt32?
    private var cea: UInt8?
    private var iia: UInt32 = 0x33, unit: SimECU?       // K-Line: 5-ბოდიანი მისამართი და გახსნილი ბლოკი
    private var cfc = true, pb = "", raw20: SimTP?                  // პროტოკოლი B და TP 2.0-ის გახსნილი არხი
    private var fcMode = 0, fcHeader: UInt32?, fcData: [UInt8] = []

    public init(vehicle: SimVehicle, profile: AdapterProfile = .genuine15, plan: FaultPlan = FaultPlan(), seed: UInt64 = 1) {
        self.vehicle = vehicle; self.profile = profile; self.plan = plan; rng = SeededRNG(seed); name = profile.name
    }

    private func reset() {
        echo = true; lf = profile.linefeeds; spaces = true; headers = false; caf = true
        sp = .auto; active = .auto; header = 0x7DF; headerSet = false; priority = 0x18; cra = nil; cf = nil; cm = nil; cea = nil; fcMode = 0; fcHeader = nil; fcData = []; iia = 0x33; unit = nil; cfc = true; pb = ""; raw20 = nil; held = nil; hung = false
    }

    /// ATFI / ATSI: მისამართი სათაურიდან ან ATIIA-დან; 33 — საერთო OBD მისამართი
    private func start(_ l: ECUAddress.Line) -> [String] {
        unit = nil
        guard l == .fast ? active == .kwpFast : [.kwpSlow, .iso9141].contains(active) else { return ["?"] }
        let target = l == .slow ? iia : headerSet ? header >> 8 & 0xFF : 0x33
        guard vehicle.ignition else { return ["BUS INIT: ERROR"] }
        if target == 0x33 { return [vehicle.proto == active && profile.pins.contains(7) ? "BUS INIT: OK" : "BUS INIT: ERROR"] }
        unit = vehicle.unit(target, l, pins: profile.pins)
        // OBD-ს ძრავის ბლოკი საკუთარ ფიზიკურ მისამართსაც პასუხობს
        if unit == nil, !vehicle.proto.isCAN, profile.pins.contains(7) { unit = vehicle.ecus.first { $0.address.line == nil && (l == .slow ? $0.slowID ?? $0.address.req : $0.address.req) == target && $0.style == .kwp && $0.ways.contains(l) } }
        return [unit == nil ? "BUS INIT: ...ERROR" : "BUS INIT: OK"]
    }

    public func open() async throws -> AsyncStream<LinkEvent> {
        try q.sync {
            if commands > 0, plan.failOpens > 0 { plan.failOpens -= 1; injected += 1; throw LinkError.openFailed("სიმულაცია") }
            opened = true; input = []; reset()
            let (s, c) = AsyncStream<LinkEvent>.makeStream()
            out = c
            return s
        }
    }
    public func close() async { q.sync { opened = false; out?.finish(); out = nil } }

    public func write(_ b: [UInt8]) async throws {
        try q.sync {
            guard opened else { throw LinkError.closed }
            for x in b {
                if x == 13 { let s = String(decoding: input, as: UTF8.self); input = []; q.async { self.execute(s) } } else { input.append(x) }
            }
        }
    }

    private func emit(_ s: String) {
        var d = Array(s.utf8)
        if profile.nulls, !d.isEmpty { d.insert(0, at: Int.random(in: 0..<d.count, using: &rng)) }
        let c = out
        let parts = stride(from: 0, to: d.count, by: profile.chunk).map { Array(d[$0..<min($0 + profile.chunk, d.count)]) }
        if profile.latency > 0 { q.asyncAfter(deadline: .now() + profile.latency) { parts.forEach { c?.yield(.data($0)) } } } else { parts.forEach { c?.yield(.data($0)) } }
    }

    private var hung = false, held: [String]?, last = ""      // დაკავებული ადაპტერის რიგი; ბოლო ბრძანება
    private func execute(_ line0: String) {
        guard opened, !hung else { return }
        if held != nil { held!.append(line0); return }
        // ნამდვილი ELM327 ცარიელ Enter-ზე ბოლო ბრძანებას იმეორებს
        let again = line0.allSatisfy { $0 == " " }, line = again ? last : line0
        let cmd = line.uppercased().filter { $0 != " " }
        if cmd.isEmpty { emit("\r>"); return }
        last = line
        if again { emit(answer(line, cmd)); return }           // გამეორება ახალი ბრძანება არ არის: ხარვეზების გეგმა ნამდვილ ბრძანებებს ითვლის
        commands += 1
        history.append(cmd); if history.count > 4000 { history.removeFirst(2000) }
        if plan.dropLinkAtCommands.contains(commands) { injected += 1; opened = false; out?.yield(.closed("sim")); out?.finish(); out = nil; return }
        if plan.silentAtCommands.contains(commands) { injected += 1; return }
        if plan.hangAtCommands.contains(commands) { injected += 1; hung = true; return }
        let nl = lf ? "\r\n" : "\r"
        let e = echo || profile.echoStuck ? line + nl : ""
        if plan.resetAtCommands.contains(commands), !cmd.hasPrefix("AT") { injected += 1; reset(); emit(e + nl + nl + "ELM327 v1.5" + nl + nl + ">"); return }
        let reply = answer(line, cmd)
        guard plan.lateAtCommands.contains(commands) else { emit(reply); return }
        injected += 1; held = []
        q.asyncAfter(deadline: .now() + plan.lateBy) { [weak self] in
            guard let self, let l = self.held else { return }
            self.held = nil; self.emit(reply); l.forEach { self.execute($0) }
        }
    }
    private func answer(_ line: String, _ cmd: String) -> String {
        let nl = lf ? "\r\n" : "\r", e = echo || profile.echoStuck ? line + nl : ""
        let body = cmd.hasPrefix("AT") || cmd.hasPrefix("ST") ? at(cmd) : obd(cmd)
        return e + body.map { $0 + nl }.joined() + nl + ">"
    }

    private func at(_ c: String) -> [String] {
        if profile.unsupported.contains(where: { c.hasPrefix($0) }) { return ["?"] }
        if c.hasPrefix("ST") { return profile.stn ? (c == "STI" ? ["STN1110 v4.0.1"] : ["OK"]) : ["?"] }
        let a = String(c.dropFirst(2))
        func hex(_ n: Int) -> UInt32? { UInt32(a.dropFirst(n), radix: 16) }
        switch true {
        case a == "Z", a == "WS": reset(); return [profile.banner]
        case a == "I": return [profile.banner]
        case a == "D": reset(); return ["OK"]
        case a == "RV": return [String(format: "%.1fV", vehicle.voltage)]
        case a.hasPrefix("E0"), a.hasPrefix("E1"): echo = a == "E1"; return ["OK"]
        case a.hasPrefix("L0"), a.hasPrefix("L1"): lf = a == "L1"; return ["OK"]
        case a.hasPrefix("S0"), a.hasPrefix("S1"): spaces = a == "S1" || profile.spacesStuck; return ["OK"]
        case a.hasPrefix("H0"), a.hasPrefix("H1"): headers = a == "H1"; return ["OK"]
        case a == "DPN": return [(sp == .auto ? "A" : "") + String(active.rawValue, radix: 16, uppercase: true)]
        case a == "DP": return [(sp == .auto ? "AUTO, " : "") + Self.dp(active)]
        case a.hasPrefix("SP"), a.hasPrefix("TP"):
            guard let n = Int(a.dropFirst(2).filter { $0 != "A" || a.count == 3 }, radix: 16), let p = OBDProtocol(rawValue: n) else { return ["?"] }
            sp = p; active = p; unit = nil; headerSet = false; header = 0x7DF; cra = nil; cf = nil; cm = nil; return ["OK"]
        case a.hasPrefix("PB"): guard a.count == 6, hex(2) != nil else { return ["?"] }; pb = String(a.dropFirst(2)); return ["OK"]
        case a.hasPrefix("SH"): guard let h = hex(2) else { return ["?"] }; header = h; headerSet = true; return ["OK"]
        case a == "CRA": cra = nil; cf = nil; cm = nil; return ["OK"]
        case a.hasPrefix("CRA"): guard let h = hex(3) else { return ["?"] }; cra = h; cf = nil; cm = nil; return ["OK"]
        case a == "AR": cra = nil; cf = nil; cm = nil; return ["OK"]
        case a == "CFC0", a == "CFC1": cfc = a == "CFC1"; return ["OK"]
        case a.hasPrefix("CF"): cf = hex(2); cra = nil; return ["OK"]
        case a.hasPrefix("CM"): cm = hex(2); return ["OK"]
        case a.hasPrefix("CP"): guard let h = hex(2) else { return ["?"] }; priority = h; return ["OK"]
        case a == "CEA": cea = nil; return ["OK"]
        case a.hasPrefix("CEA"): guard let h = hex(3) else { return ["?"] }; cea = UInt8(h); return ["OK"]
        case a.hasPrefix("CAF"): caf = a == "CAF1"; return ["OK"]
        case a.hasPrefix("FCSH"): fcHeader = hex(4); return ["OK"]
        case a.hasPrefix("FCSD"): fcData = ResponseParser.bytes(a.dropFirst(4)) ?? []; return fcData.isEmpty ? ["?"] : ["OK"]
        case a.hasPrefix("FCSM"): guard let m = hex(4), m <= 2 else { return ["?"] }; if m > 0 && (fcHeader == nil || fcData.isEmpty) { return ["?"] }; fcMode = Int(m); return ["OK"]
        case a == "FI": return start(.fast)
        case a == "SI": return start(.slow)
        case a.hasPrefix("IIA"): guard let h = hex(3), h <= 0xFF else { return ["?"] }; iia = h; return ["OK"]
        case a == "PC": unit = nil; return ["OK"]
        case a.hasPrefix("WM"): return a.count >= 4 ? ["OK"] : ["?"]
        case a.hasPrefix("ST"), a.hasPrefix("AT"), a == "AL", a == "NL", a.hasPrefix("M"): return ["OK"]
        default: return ["?"]
        }
    }

    static func dp(_ p: OBDProtocol) -> String {
        switch p {
        case .can11_500: return "ISO 15765-4 (CAN 11/500)"; case .can29_500: return "ISO 15765-4 (CAN 29/500)"; case .can11_250: return "ISO 15765-4 (CAN 11/250)"; case .can29_250: return "ISO 15765-4 (CAN 29/250)"
        case .kwpFast: return "ISO 14230-4 (KWP FAST)"; case .kwpSlow: return "ISO 14230-4 (KWP 5BAUD)"; case .iso9141: return "ISO 9141-2"; case .j1850vpw: return "SAE J1850 VPW"; case .j1850pwm: return "SAE J1850 PWM"
        default: return "AUTO"
        }
    }

    // MARK: ავტომობილის მხარე

    private func sameBus(_ p: OBDProtocol) -> Bool {
        let v = vehicle.proto
        if p == v { return ![.iso9141, .kwpSlow, .kwpFast].contains(v) || profile.pins.contains(7) }
        // იმავე სიჩქარის სალტეზე 11 და 29-ბიტიანი კადრები თანაარსებობს
        let f: (OBDProtocol) -> Int = { [.can11_500, .can29_500].contains($0) ? 500 : [.can11_250, .can29_250].contains($0) ? 250 : 0 }
        return f(p) != 0 && f(p) == f(v)
    }

    private func obd(_ c0: String) -> [String] {
        var c = c0
        var limit = Int.max
        if c.count % 2 == 1, let n = Int(String(c.last!), radix: 16) { limit = max(n, 1); c.removeLast() }   // ბოლო ციფრი — მოსალოდნელი კადრების რაოდენობა
        guard let payload = ResponseParser.bytes(Substring(c)), !payload.isEmpty else { return ["?"] }
        var pre: [String] = []
        if sp == .auto && active == .auto {
            guard vehicle.ignition else { return ["SEARCHING...", "UNABLE TO CONNECT"] }
            // ავტოძებნა პულობს მხოლოდ იმ პროტოკოლს, რომელზეც OBD პასუხობს
            guard vehicle.ecus.contains(where: \.obd), sameBus(vehicle.proto) else { return ["SEARCHING...", "UNABLE TO CONNECT"] }
            active = vehicle.proto; pre = ["SEARCHING..."]
        }
        if active == .userB {
            // C0 01: 11 ბიტი, ცვლადი სიგრძე, ფორმატირების გარეშე, 500 კბიტ/წმ
            guard vehicle.ignition, pb == "C001", vehicle.proto == .can11_500 else { return pre + ["CAN ERROR"] }
            guard payload.count <= 8 else { return ["?"] }
            let f = tp20(payload)
            if cfc, f.contains(where: { $0.1.first.map { $0 >> 4 == 1 } ?? false }) { raw20 = nil }      // ადაპტერმა Flow Control გააგზავნა: ბლოკი არხს ხურავს
            let l = f.filter { pass($0.0, false) }.map { show($0.0, false, $0.1) }
            return pre + (l.isEmpty ? ["NO DATA"] : damage(l))
        }
        if active == .j1850vpw, headerSet, header >> 16 == 0x6C {
            guard vehicle.ignition, sameBus(active) else { return pre + ["NO DATA"] }
            let l = vpw(payload, UInt32(header >> 8 & 0xFF))
            return pre + (l.isEmpty ? ["NO DATA"] : damage(l))
        }
        if !active.isCAN, headerSet, header > 0xFFFF { return pre + unitReply(payload) }
        // საერთო OBD ბლოკი 5-ბოდიან ინიციალიზაციას მხოლოდ 33 მისამართზე პასუხობს
        if [.kwpSlow, .iso9141].contains(active), iia != 0x33 { return pre + ["BUS INIT: ERROR"] }
        guard vehicle.ignition, sameBus(active) else { return pre + [active.isCAN ? "CAN ERROR" : [.iso9141, .kwpSlow, .kwpFast].contains(active) ? "BUS INIT: ERROR" : "NO DATA"] }
        if Double.random(in: 0..<1, using: &rng) < plan.busErrorRate { injected += 1; return pre + [["CAN ERROR", "BUS ERROR", "<RX ERROR", "STOPPED", "BUFFER FULL"].randomElement(using: &rng)!] }
        let lines = active.isCAN ? can(payload) : legacy(payload)
        if lines.isEmpty { return pre + ["NO DATA"] }
        if lines.count > profile.bufferFrames { return pre + Array(lines.prefix(profile.bufferFrames)) + ["BUFFER FULL"] }
        return pre + damage(Array(lines.prefix(limit)))
    }

    private func damage(_ l: [String]) -> [String] {
        guard plan.corruptRate + plan.loseFrameRate + plan.duplicateRate > 0 else { return l }
        var o: [String] = []
        for x in l {
            if Double.random(in: 0..<1, using: &rng) < plan.loseFrameRate { injected += 1; continue }
            if Double.random(in: 0..<1, using: &rng) < plan.corruptRate {
                injected += 1
                switch Int.random(in: 0..<3, using: &rng) {
                case 0: o.append(String(x.dropLast(Int.random(in: 1...3, using: &rng))))          // დაკარგული სიმბოლოები
                case 1: o.append(x + " <DATA ERROR")
                default: var y = Array(x); y[Int.random(in: 0..<y.count, using: &rng)] = "#"; o.append(String(y))
                }
                continue
            }
            o.append(x)
            if Double.random(in: 0..<1, using: &rng) < plan.duplicateRate { injected += 1; o.append(x) }
        }
        return o.isEmpty ? ["NO DATA"] : o
    }

    private func pass(_ id: UInt32, _ is29: Bool) -> Bool {
        if let c = cra { return id == c }
        if let f = cf { return id & (cm ?? 0x1FFFFFFF) == f & (cm ?? 0x1FFFFFFF) }
        return is29 ? id & 0x1FFFFF00 == 0x18DAF100 : (0x7E8...0x7EF).contains(id) || headerSet && header != 0x7DF || profile.openFilter
    }

    private func show(_ id: UInt32, _ is29: Bool, _ d: [UInt8]) -> String {
        let i = String(format: is29 ? "%08X" : "%03X", Int(id))
        let sep = spaces ? " " : ""
        if !headers { return d.map { String(format: "%02X", Int($0)) }.joined(separator: sep) }
        let ii = spaces && is29 ? stride(from: 0, to: 8, by: 2).map { String(Array(i)[$0..<$0 + 2]) }.joined(separator: " ") : i
        return ii + sep + d.map { String(format: "%02X", Int($0)) }.joined(separator: sep)
    }

    private func can(_ p0: [UInt8]) -> [String] {
        let is29 = active.is29bit
        let req: UInt32 = is29 ? (headerSet ? priority << 24 | header & 0xFFFFFF : 0x18DB33F1) : header
        var p = p0
        if !caf { // დაუმუშავებელი: PCI თავად უნდა მოდიოდეს
            guard let n = p.first, n >= 1, n <= 7, p.count > Int(n) else { return [] }
            p = Array(p[1...Int(n)])
        }
        var out: [String] = []
        if let e = vehicle.ecus.first(where: { $0.address.req == req && $0.style == .gmlan }), p.first == 0xA9 {
            let u = (0x7E0...0x7E7).contains(req) ? req - 0x1F8 : req + 0x300
            guard pass(u, false) else { return [] }
            return e.gmlanFrames(p).map { show(u, false, $0) }
        }
        let functional = req == 0x7DF || req == 0x18DB33F1
        var streams: [[String]] = []
        for (e, rs) in vehicle.reply(req: req, ext: cea, payload: p) {
            let id = e.address.resp ?? req + 8
            guard pass(id, is29) else { continue }
            let x = e.address.ext == nil ? [] : [e.address.respExt ?? 0xF1]
            let room = 7 - x.count
            var s: [String] = []
            for r in rs {
                if r.count <= room {
                    var d = x + [UInt8(r.count)] + r; while d.count < 8 { d.append(0xAA) }
                    s.append(headers || !caf ? show(id, is29, d) : show(id, is29, r))
                    continue
                }
                // პირველი კადრის შემდეგ ბლოკი Flow Control-ს ელოდება
                let auto = fcMode == 0 && (is29 ? id & 0x1FFFFF00 == 0x18DAF100 : (0x7E8...0x7EF).contains(id)) && x.isEmpty
                let manual = fcMode > 0 && fcHeader == e.address.req && (x.isEmpty || fcData.first == e.address.ext) && fcData.dropFirst(x.count).first == 0x30
                let first = Array(r.prefix(room - 1)), rest = Array(r.dropFirst(room - 1))
                if headers || !caf { s.append(show(id, is29, x + [0x10 | UInt8(r.count >> 8), UInt8(r.count & 255)] + first)) } else { s.append(String(format: "%03X", r.count)); s.append("0:" + (spaces ? " " : "") + show(id, is29, first)) }
                guard auto || manual || functional && !is29 && (0x7E8...0x7EF).contains(id) else { continue }
                var n: UInt8 = 1
                for i in stride(from: 0, to: rest.count, by: room) {
                    var d = Array(rest[i..<min(i + room, rest.count)]); while d.count < room { d.append(0xAA) }
                    s.append(headers || !caf ? show(id, is29, x + [0x20 | n & 15] + d) : String(format: "%X:", Int(n & 15)) + (spaces ? " " : "") + show(id, is29, d))
                    n &+= 1
                }
            }
            streams.append(s)
        }
        // რამდენიმე ბლოკის კადრები ერთმანეთშია არეული — როგორც რეალურ სალტეზე
        if headers { var i = 0; while streams.contains(where: { $0.count > i }) { for s in streams where s.count > i { out.append(s[i]) }; i += 1 } } else { out = streams.flatMap { $0 } }
        return out
    }

    /// ფიზიკური მოთხოვნა გახსნილ K-Line ბლოკზე
    private func unitReply(_ p: [UInt8]) -> [String] {
        guard let e = unit else {
            // საკუთარი ინიციალიზაციის გარეშე: ადაპტერი OBD-ს კავშირს იყენებს, მხოლოდ სათაურია ფიზიკური
            guard active == vehicle.proto, sameBus(active) else { return ["BUS INIT: ...ERROR"] }
            guard active != .iso9141, let e = vehicle.ecus.first(where: { $0.address.line == nil && $0.address.req == header >> 8 & 0xFF && $0.style == .kwp && $0.obd && $0.ways.contains(.home) }) else { return ["NO DATA"] }
            let l = e.handle(p, functional: false, can: false).map { kwpLine(e, $0) }
            return l.isEmpty ? ["NO DATA"] : damage(l)
        }
        if p == [0x82] { unit = nil; return damage([kwpLine(e, [0xC2])]) }
        let l = e.handle(p, functional: false, can: false).map { kwpLine(e, $0) }
        return l.isEmpty ? ["NO DATA"] : damage(l)
    }
    private func kwpLine(_ e: SimECU, _ r: [UInt8]) -> String {
        let src = UInt8(truncatingIfNeeded: e.address.req)
        // მოთხოვნა სხვა KWP მისამართზე წავიდა: ბლოკი დუმს
        guard header >> 8 & 0xFF == e.address.req else { return "NO DATA" }
        var f: [UInt8] = r.count < 64 ? [0x80 | UInt8(r.count), 0xF1, src] + r : [0x80, 0xF1, src, UInt8(r.count)] + r
        f.append(f.reduce(0, &+))
        return (headers ? f : r).map { String(format: "%02X", Int($0)) }.joined(separator: spaces ? " " : "")
    }

    /// GM Class 2: ფიზიკური მოთხოვნა 6C xx F1; ყოველი შეცდომა ცალკე შეტყობინებაა, ბოლოს 59 00 00 FF
    private func vpw(_ p: [UInt8], _ to: UInt32) -> [String] {
        guard let e = vehicle.ecus.first(where: { $0.address.line == .vpw && $0.address.req == to }) else { return [] }
        var r: [[UInt8]]
        switch p {
        case [0x19, 0xD2, 0xFF, 0x00]: e.note(p); r = (e.stored + e.pending).map { [0x59] + $0.bytes + [$0.status] } + [[0x59, 0x00, 0x00, 0xFF]]
        case [0x14]: _ = e.handle([0x04], functional: false, can: false); r = [[0x54]]
        default: e.note(p); r = [[0x7F] + p + [0x11]]
        }
        return r.map { x in
            var f: [UInt8] = [0x6C, 0xF1, UInt8(to)] + x
            f.append(ResponseParser.crc8(f[...]))
            return (headers ? f : x).map { String(format: "%02X", Int($0)) }.joined(separator: spaces ? " " : "")
        }
    }

    /// VW TP 2.0: არხის გახსნა 200-ზე, პარამეტრები, პაკეტები რიგითი ნომრით და დასტურით. ბლოკი დაუდასტურებელ პაკეტს იმეორებს.
    private struct SimTP { let e: SimECU; let rx: UInt32, tx: UInt32; var want: UInt8 = 0, seq: UInt8 = 0, ready = false; var queue: [[UInt8]] = [], last: [[UInt8]] = [] }
    private func tp20(_ d: [UInt8]) -> [(UInt32, [UInt8])] {
        if header == 0x200 {
            guard d.count == 7, Array(d[1...]) == [0xC0, 0x00, 0x10, 0x00, 0x03, 0x01], let e = vehicle.ecus.first(where: { $0.address.line == .tp20 && $0.address.req == UInt32(d[0]) }) else { return [] }
            let tx = 0x740 + UInt32(d[0] & 0x3F)
            raw20 = SimTP(e: e, rx: 0x300, tx: tx)
            return [(0x200 + UInt32(d[0]), [0x00, 0xD0, 0x00, 0x03, UInt8(tx & 0xFF), UInt8(tx >> 8), 0x01])]
        }
        guard var c = raw20, header == c.tx, let op = d.first else { return [] }
        defer { if raw20 != nil { raw20 = c } }
        func out(_ f: [[UInt8]]) -> [(UInt32, [UInt8])] { f.map { (c.rx, $0) } }
        /// შემდეგი პაკეტი: ტელეფონს ვაძლევთ მაქსიმუმ block კადრს, მერე დასტურს ველოდებით
        func burst() -> [(UInt32, [UInt8])] {
            guard !c.queue.isEmpty else { return [] }
            var f: [[UInt8]] = []
            while !c.queue.isEmpty, f.count < 15 {
                var x = c.queue.removeFirst()
                let end = c.queue.isEmpty || x[0] & 0x10 != 0
                let wait = end || f.count == 14
                x[0] = (end ? wait ? 0x10 : 0x30 : wait ? 0x00 : 0x20) | c.seq & 15
                c.seq &+= 1; f.append(x)
                if wait { break }
            }
            c.last = f
            return out(f)
        }
        switch op >> 4 {
        case 0xA:
            if op == 0xA0 { guard d.count == 6 else { return [] }; c.ready = true; return out([[0xA1, 0x0F, 0x8A, 0xFF, 0x4A, 0xFF]]) }
            if op == 0xA3 { return out([[0xA1, 0x0F, 0x8A, 0xFF, 0x4A, 0xFF]] + c.last) }
            if op == 0xA8 { raw20 = nil; return out([[0xA8]]) }
            return []
        case 0xB:
            guard op & 15 == c.seq & 15 else { return out(c.last) }
            c.last = []
            return burst()
        case 0x1:
            guard c.ready, d.count >= 4, op & 15 == c.want & 15, d.count == 3 + Int(d[2]) else { return [] }
            c.want &+= 1
            for r in c.e.handle(Array(d[3...]), functional: false, can: false) {
                let b: [UInt8] = [UInt8(r.count >> 8), UInt8(r.count & 255)] + r
                let parts = stride(from: 0, to: b.count, by: 7).map { Array(b[$0..<min($0 + 7, b.count)]) }
                for (i, x) in parts.enumerated() { c.queue.append([i == parts.count - 1 ? 0x10 : 0x00] + x) }
            }
            return out([[0xB0 | c.want & 15]]) + burst()
        default: return []
        }
    }

    private func legacy(_ p: [UInt8]) -> [String] {
        var out: [String] = []
        for (e, rs) in vehicle.reply(req: 0, ext: nil, payload: p) {
            for r in rs {
                let src = UInt8(truncatingIfNeeded: e.address.req)
                var f: [UInt8]
                switch active {
                case .kwpFast, .kwpSlow: f = [0x80 | UInt8(r.count), 0xF1, src] + r
                case .j1850pwm: f = [0x41, 0x6B, src] + r
                default: f = [0x48, 0x6B, src] + r
                }
                f.append(active == .j1850pwm || active == .j1850vpw ? ResponseParser.crc8(f[...]) : f.reduce(0, &+))
                let d = headers ? f : r
                out.append(d.map { String(format: "%02X", Int($0)) }.joined(separator: spaces ? " " : ""))
            }
        }
        return out
    }
}
