import Foundation

public struct VehicleProfile: Codable, Identifiable, Sendable, Equatable, Hashable {
    public var id: UUID
    public var make: String, model: String
    public var year: Int?
    public var engine: String
    public var vin: String
    public init(id: UUID = UUID(), make: String = "", model: String = "", year: Int? = nil, engine: String = "", vin: String = "") {
        self.id = id; self.make = make; self.model = model; self.year = year; self.engine = engine; self.vin = vin
    }
    public var title: String { [make, model].filter { !$0.isEmpty }.joined(separator: " ") }
}

/// ფერი ყოველთვის მოწმდება მონაცემით: ნაცრისფერი ნიშნავს „არ ვიცით“, და არა „კარგია“
public enum Health: String, Codable, Sendable, CaseIterable, Comparable {
    case unknown, ok, warning, fault
    var rank: Int { switch self { case .unknown: return 0; case .ok: return 1; case .warning: return 2; case .fault: return 3 } }
    public static func < (a: Health, b: Health) -> Bool { a.rank < b.rank }
    public var titleKA: String {
        switch self {
        case .ok: return "შეცდომა არ არის"
        case .warning: return "გაფრთხილება"
        case .fault: return "მნიშვნელოვანი პრობლემა"
        case .unknown: return "არ შემოწმებულა"
        }
    }
}

public struct FoundDTC: Codable, Identifiable, Sendable, Equatable {
    public var raw: RawDTC
    public var info: DTCInfo
    /// რა შეინახა ბლოკმა შეცდომასთან ერთად: გარბენი, რაოდენობა, პირობები
    public var detail: [IdentItem]?
    public init(raw: RawDTC, info: DTCInfo) { self.raw = raw; self.info = info }
    public var id: String { raw.raw + raw.code }
    public var health: Health {
        // მხოლოდ ძველი ან მოსალოდნელი შეცდომა — ყვითელი; დადასტურებული/აქტიური და მნიშვნელოვანი — წითელი
        let live = !raw.states.isDisjoint(with: [.confirmed, .active, .permanent])
        return live && info.severity >= 3 ? .fault : .warning
    }
}

public struct IdentItem: Codable, Sendable, Equatable, Identifiable { public var id: String { title + value }; public let title: String; public let value: String }

public struct ModuleReport: Codable, Identifiable, Sendable, Equatable {
    public var id: String
    public var address: ECUAddress
    public var titleKA: String
    public var zone: String
    public var proto: ECUCandidate.Proto
    public var reachable: Bool
    /// შეცდომების სია ნამდვილად წაკითხულია (და არა უბრალოდ „პასუხი არ არის“)
    public var dtcRead: Bool
    public var dtcs: [FoundDTC] = []
    public var ident: [IdentItem] = []
    public var psaECU: Int?
    public var noteKA: String = ""
    public init(id: String, address: ECUAddress, titleKA: String, zone: String, proto: ECUCandidate.Proto, reachable: Bool, dtcRead: Bool) {
        self.id = id; self.address = address; self.titleKA = titleKA; self.zone = zone; self.proto = proto; self.reachable = reachable; self.dtcRead = dtcRead
    }
    /// ბლოკმა სტანდარტული OBD კოდები მოგვცა, ქარხნული სია კი არა: მასში სხვა კოდიც შეიძლება იყოს
    public var factoryUnread: Bool?
    static let missing = "none-"
    /// ბლოკის მისამართი უცნობია: ის ანგარიშში მხოლოდ იმიტომაა, რომ „არ შემოწმებულა“ გამოჩნდეს
    /// სადგომი მუხრუჭის ან ღვედის ბლოკი ABS-სა და ბალიშებს ვერ ცვლის: მხოლოდ მისი პასუხით ზონა შემოწმებული არ არის
    public var isSecondary: Bool {
        guard ["brakes", "airbag"].contains(zone) else { return false }
        return ["სადგომი", "გამაძლიერებელი", "Grip", "პედალი", "ამოცნობის", "სენსორ", "ღვედ", "ფეხით", "რადარი", "დამატებითი"].contains { titleKA.contains($0) }
    }
    public var isMissing: Bool { id.hasPrefix(Self.missing) }
    public var health: Health {
        guard reachable, dtcRead else { return .unknown }
        return dtcs.map(\.health).max() ?? .ok
    }
}

public struct FreezeFrame: Codable, Sendable, Equatable { public var code: String; public var items: [IdentItem]
    /// იგივე ჩვენებები რიცხვებად: პარამეტრის სახელი → მნიშვნელობა
    public var values: [String: Double]?
}

public struct ScanReport: Codable, Identifiable, Sendable, Equatable {
    public var id = UUID()
    public var date = Date()
    public var simulation: Bool
    public var vehicle: VehicleProfile
    public var vin: VIN?
    public var adapter: AdapterInfo
    public var proto: OBDProtocol
    public var obdResponds: Bool
    public var voltage: Double?
    public var readiness: Readiness?
    public var modules: [ModuleReport] = []
    public var freeze: FreezeFrame?
    public var calibration: [IdentItem] = []
    public var notes: [String] = []
    public var seconds: Double = 0
    public var reconnects = 0
    public var complete = false
    /// ქსელის ძებნა ბოლომდე ვერ დასრულდა
    public var partialSearch: Bool?
    /// სენსორების ჩანაწერი და ბლოკის საკუთარი ტესტები (Mode 06) დასკვნისთვის
    public var live: Snapshot?
    public var tests: [MonitorTest]?

    public init(simulation: Bool, vehicle: VehicleProfile, adapter: AdapterInfo, proto: OBDProtocol, obdResponds: Bool) {
        self.simulation = simulation; self.vehicle = vehicle; self.adapter = adapter; self.proto = proto; self.obdResponds = obdResponds
    }
    public var dtcCount: Int { modules.reduce(0) { $0 + $1.dtcs.count } }
    public var reachable: [ModuleReport] { modules.filter(\.reachable) }
    public var health: Health { modules.filter(\.reachable).map(\.health).max() ?? .unknown }
    /// უსაფრთხოების ბლოკები, რომელთა მდგომარეობა უცნობია
    public var unchecked: [ModuleReport] {
        ["brakes", "airbag"].compactMap { z in
            let l = modules.filter { $0.zone == z && !$0.isSecondary }
            return l.isEmpty || l.contains { $0.health != .unknown } ? nil : l[0]
        }
    }
    public var uncheckedKA: String? {
        let n = unchecked.map { $0.zone == "brakes" ? "ABS" : "ბალიშები" }
        return n.isEmpty ? nil : n.joined(separator: " და ") + " არ შემოწმებულა"
    }
    /// მწვანე მხოლოდ მაშინ, როცა უსაფრთხოების ბლოკებიც შემოწმებულია
    public var overall: Health { health == .ok && !unchecked.isEmpty ? .unknown : health }
    /// ზონა მწვანეა მხოლოდ მაშინ, როცა მისი მთავარი ბლოკიც შემოწმებულია
    public func health(zone: String) -> Health {
        let h = modules.filter { $0.zone == zone }.map(\.health).max() ?? .unknown
        return h == .ok && unchecked.contains { $0.zone == zone } ? .unknown : h
    }
}

public enum Zone {
    public static let all: [(id: String, titleKA: String, icon: String)] = [
        ("engine", "ძრავა", "engine.combustion.fill"), ("transmission", "გადაცემათა კოლოფი", "gearshape.2.fill"), ("brakes", "მუხრუჭები", "exclamationmark.brakesignal"),
        ("steering", "საჭე", "steeringwheel"), ("airbag", "უსაფრთხოების ბალიშები", "figure.seated.side.airbag.on"), ("body", "კუზოვი", "car.side.fill"),
        ("cluster", "პანელი", "gauge.with.dots.needle.bottom.50percent"), ("climate", "კლიმატი", "snowflake"), ("battery", "ელექტრო/ჰიბრიდი", "bolt.batteryblock.fill"),
        ("lights", "განათება", "headlight.high.beam.fill"), ("adas", "დახმარების სისტემები", "sensor.tag.radiowaves.forward.fill"), ("media", "მულტიმედია", "radio.fill"),
        ("suspension", "საკიდარი", "car.top.radiowaves.rear.right.fill"), ("doors", "კარები და საკეტები", "key.fill"), ("tires", "საბურავები", "exclamationmark.tirepressure"), ("other", "სხვა ბლოკები", "cpu.fill")
    ]
    public static func title(_ id: String) -> String { all.first { $0.id == id }?.titleKA ?? "სხვა ბლოკები" }
    public static func icon(_ id: String) -> String { all.first { $0.id == id }?.icon ?? "cpu.fill" }
}

public struct ScanProgress: Sendable, Equatable {
    public enum Phase: Int, Sendable, CaseIterable { case adapter, network, vin, engine, modules, analysis, done
        public var titleKA: String {
            switch self {
            case .adapter: return "ადაპტერის შემოწმება"
            case .network: return "ავტომობილის ქსელის ამოცნობა"
            case .vin: return "VIN კოდის წაკითხვა"
            case .engine: return "ძრავის შემოწმება"
            case .modules: return "ბლოკების შემოწმება"
            case .analysis: return "შედეგის ანალიზი"
            case .done: return "დასრულდა"
            }
        }
    }
    public var phase: Phase
    public var fraction: Double
    public var detail: String
    public var found: Int
    public var dtcs: Int
    public init(phase: Phase, fraction: Double, detail: String = "", found: Int = 0, dtcs: Int = 0) {
        self.phase = phase; self.fraction = fraction; self.detail = detail; self.found = found; self.dtcs = dtcs
    }
}

public struct Reading: Sendable, Identifiable, Equatable {
    public var id: String
    public var titleKA: String
    public var titleEN: String
    public var groupKA: String
    public var text: String
    public var number: Double?
    public var unit: String
    public var metric: String?
    public var time: Date
    /// ტექსტური მდგომარეობის ნომერი ბლოკის პასუხში
    public var raw: Double?
    public init(id: String, titleKA: String, titleEN: String, groupKA: String, text: String, number: Double?, unit: String, metric: String?, time: Date, raw: Double? = nil) {
        self.raw = raw
        self.id = id; self.titleKA = titleKA; self.titleEN = titleEN; self.groupKA = groupKA; self.text = text; self.number = number; self.unit = unit; self.metric = metric; self.time = time
    }
}
