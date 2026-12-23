import Foundation

/// სენსორების მოკლე ჩანაწერი, დალაგებული ძრავის რეჟიმებად. გასაღები სტანდარტული პარამეტრის სახელია (ECT, LONGFT1, …).
public struct Snapshot: Codable, Sendable, Equatable {
    public struct Stat: Codable, Sendable, Equatable {
        public var n = 0, mean = 0.0, min = Double.infinity, max = -Double.infinity, last = 0.0
        public init() {}
        public init(_ v: Double...) { for x in v { add(x) } }
        mutating func add(_ v: Double) { n += 1; mean += (v - mean) / Double(n); min = Swift.min(min, v); max = Swift.max(max, v); last = v }
        public var span: Double { n > 1 ? max - min : 0 }
    }
    /// off: ანთება ჩართულია, ძრავა დგას; idle: უქმი სვლა; high: დგომაზე აწეული ბრუნი; drive: მოძრაობა დატვირთვით
    public enum Phase: String, Codable, Sendable, CaseIterable { case off, idle, high, drive, other }

    public private(set) var phases: [String: [String: Stat]] = [:]
    /// ბოლო ცნობილი ბრუნი, სიჩქარე და დატვირთვა: ნელა წასაკითხი პარამეტრი მათ რეჟიმს მიეკუთვნება
    private var rpm: Double?, speed: Double?, load: Double?

    public init() {}

    public static func phase(rpm: Double?, speed: Double?, load: Double?) -> Phase? {
        guard let rpm else { return nil }
        if rpm < 200 { return .off }
        if (speed ?? 0) < 3 { return rpm < 1200 ? (rpm >= 450 ? .idle : .other) : (1500...4500).contains(rpm) ? .high : .other }
        return rpm > 1200 && (speed ?? 0) > 20 && (load ?? 0) > 25 ? .drive : .other
    }

    /// ერთი წრის ჩვენებები
    public mutating func add(_ v: [String: Double]) {
        if let x = v["RPM"] { rpm = x }
        if let x = v["VSS"] { speed = x }
        if let x = v["LOAD_PCT"] { load = x }
        guard let p = Self.phase(rpm: rpm, speed: speed, load: load) else { return }
        for (k, x) in v where x.isFinite { phases[p.rawValue, default: [:]][k, default: Stat()].add(x) }
    }
    public mutating func add(_ r: [Reading]) {
        var v: [String: Double] = [:]
        for x in r { if let n = x.raw ?? x.number, let k = x.id.split(separator: ".").last { v[String(k)] = n } }
        // ბლოკი თვითონ ამბობს, რომ ეს ველი ცარიელია: მისი ნული ჩვენება არ არის
        for (k, x) in v where k.hasSuffix("_SUP") { v[k] = nil; if x == 0 { v[String(k.dropLast(4))] = nil } }
        add(v)
    }

    public subscript(_ k: String, _ p: Phase) -> Stat? { phases[p.rawValue]?[k] }
    /// პირველი რეჟიმი, რომელშიც ჩვენება არსებობს
    public func any(_ k: String, _ order: [Phase] = [.idle, .high, .drive, .other, .off]) -> Stat? { for p in order { if let s = self[k, p] { return s } }; return nil }
    public func has(_ p: Phase, _ n: Int = 1) -> Bool { (phases[p.rawValue]?["RPM"]?.n ?? 0) >= n }
    public var isEmpty: Bool { phases.isEmpty }
    public func count(_ p: Phase) -> Int { phases[p.rawValue]?["RPM"]?.n ?? 0 }
    public var rpmNow: Double? { rpm }
    /// სრული სურათი: უქმი სვლა და აწეული ბრუნი
    public func guided(_ n: Int = 3) -> Bool { has(.idle, n) && has(.high, n) }

    /// დიაგნოზისთვის საჭირო პარამეტრები: სწრაფი — ყოველ წრეზე, ნელი — ერთხელ
    static let fast: Set<UInt8> = [0x04, 0x06, 0x07, 0x08, 0x09, 0x0B, 0x0C, 0x0D, 0x10, 0x11, 0x14, 0x15, 0x18, 0x19, 0x23, 0x24, 0x34, 0x42, 0x44, 0x59, 0x6D, 0x70, 0x7A]
    static let slow: Set<UInt8> = [0x03, 0x05, 0x0A, 0x0F, 0x1F, 0x21, 0x22, 0x2C, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x33, 0x3C, 0x45, 0x46, 0x47, 0x49, 0x4A, 0x4C, 0x4D, 0x4E, 0x51, 0x5C, 0x69, 0x71, 0x78, 0x7C, 0x85]
}
