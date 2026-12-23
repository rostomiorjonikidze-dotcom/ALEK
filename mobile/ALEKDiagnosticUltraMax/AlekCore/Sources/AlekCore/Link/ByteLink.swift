import Foundation

/// ბაიტების არხი ELM327-მდე (BLE, Wi‑Fi TCP ან სიმულატორი). ძრავამ არ იცის, რომელია.
public enum LinkEvent: Sendable { case data([UInt8]); case closed(String?) }

public enum LinkError: Error, Equatable, Sendable, LocalizedError {
    case notOpen, openFailed(String), closed, writeFailed(String)
    public var errorDescription: String? {
        switch self {
        case .notOpen: return "ადაპტერი არ არის დაკავშირებული"
        case .openFailed(let s): return "დაკავშირება ვერ მოხერხდა: \(s)"
        case .closed: return "კავშირი ადაპტერთან გაწყდა"
        case .writeFailed(let s): return "მონაცემის გაგზავნა ვერ მოხერხდა: \(s)"
        }
    }
}

public protocol ByteLink: AnyObject, Sendable {
    var name: String { get }
    /// სიმულატორი ყოველთვის აბრუნებს true-ს; ინტერფეისი და ანგარიში ამას ცხადად უჩვენებს.
    var isSimulation: Bool { get }
    func open() async throws -> AsyncStream<LinkEvent>
    func write(_ bytes: [UInt8]) async throws
    func close() async
}

/// ELM327 პროტოკოლის ნომრები (ATSPn)
public enum OBDProtocol: Int, Sendable, CaseIterable, Codable {
    case auto = 0, j1850pwm, j1850vpw, iso9141, kwpSlow, kwpFast, can11_500, can29_500, can11_250, can29_250, j1939, userB, userC
    public var isCAN: Bool { rawValue >= 6 && self != .j1939 }
    public var is29bit: Bool { self == .can29_500 || self == .can29_250 }
    public var isKWP: Bool { self == .kwpSlow || self == .kwpFast }
    public var titleKA: String {
        switch self {
        case .auto: return "ავტომატური"
        case .j1850pwm: return "SAE J1850 PWM"
        case .j1850vpw: return "SAE J1850 VPW"
        case .iso9141: return "ISO 9141-2 (K-Line)"
        case .kwpSlow: return "KWP2000 (5 ბოდი)"
        case .kwpFast: return "KWP2000 (სწრაფი)"
        case .can11_500: return "CAN 11 ბიტი, 500 კბიტ/წმ"
        case .can29_500: return "CAN 29 ბიტი, 500 კბიტ/წმ"
        case .can11_250: return "CAN 11 ბიტი, 250 კბიტ/წმ"
        case .can29_250: return "CAN 29 ბიტი, 250 კბიტ/წმ"
        case .j1939: return "SAE J1939"
        case .userB: return "CAN (მომხმარებლის B)"
        case .userC: return "CAN (მომხმარებლის C)"
        }
    }
}

public enum ELMFault: Error, Equatable, Sendable, LocalizedError {
    case noData, unableToConnect, canError, busError, busBusy, busInit, bufferFull, stopped, dataError, rxError, feedback, lowVoltage, actAlert
    case unknownCommand, adapterError(String), timeout, linkClosed, malformed(String)
    case negative(service: UInt8, code: UInt8)

    /// აქვს თუ არა აზრი იმავე მოთხოვნის გამეორებას
    public var retryable: Bool {
        switch self {
        case .canError, .busError, .busBusy, .bufferFull, .stopped, .dataError, .rxError, .feedback, .timeout, .malformed: return true
        default: return false
        }
    }
    public var errorDescription: String? {
        switch self {
        case .noData: return "ბლოკმა არ უპასუხა"
        case .unableToConnect: return "ავტომობილთან კავშირი ვერ დამყარდა. ჩართე ანთება."
        case .canError: return "CAN სალტის შეცდომა"
        case .busError: return "სალტის შეცდომა"
        case .busBusy: return "სალტე დაკავებულია"
        case .busInit: return "K-Line ინიციალიზაცია ვერ შესრულდა"
        case .bufferFull: return "ადაპტერის ბუფერი გადაივსო"
        case .stopped: return "ბრძანება შეწყდა"
        case .dataError: return "დაზიანებული მონაცემი"
        case .rxError: return "მიღების შეცდომა"
        case .feedback: return "ადაპტერის გამოსასვლელის შეცდომა"
        case .lowVoltage: return "ადაპტერის კვება დაბალია"
        case .actAlert: return "ადაპტერი ძილის რეჟიმში გადადის"
        case .unknownCommand: return "ადაპტერს ეს ბრძანება არ აქვს"
        case .adapterError(let s): return "ადაპტერის შეცდომა \(s)"
        case .timeout: return "ადაპტერმა დროულად არ უპასუხა"
        case .linkClosed: return "კავშირი ადაპტერთან გაწყდა"
        case .malformed: return "პასუხი არასრულია ან დაზიანებულია"
        case .negative(_, let c): return NRC.titleKA(c)
        }
    }
}

public enum NRC {
    public static func titleKA(_ c: UInt8) -> String {
        switch c {
        case 0x10: return "ბლოკმა მოთხოვნა უარყო"
        case 0x11: return "ბლოკს ეს სერვისი არ აქვს"
        case 0x12: return "ბლოკს ეს ქვეფუნქცია არ აქვს"
        case 0x13: return "მოთხოვნის სიგრძე არასწორია"
        case 0x14: return "პასუხი ძალიან გრძელია"
        case 0x21: return "ბლოკი დაკავებულია"
        case 0x22: return "პირობები არ სრულდება (მაგ. ძრავა მუშაობს)"
        case 0x24: return "მოთხოვნების თანმიმდევრობა არასწორია"
        case 0x25: return "ქვებლოკმა არ უპასუხა"
        case 0x31: return "პარამეტრი ბლოკში არ არსებობს"
        case 0x33: return "საჭიროა უსაფრთხოების წვდომა"
        case 0x34: return "საჭიროა ავთენტიფიკაცია (SGW)"
        case 0x35: return "არასწორი გასაღები"
        case 0x72: return "პროგრამირების შეცდომა"
        case 0x78: return "ბლოკი პასუხს ამზადებს"
        case 0x7E: return "ქვეფუნქცია ამ სესიაში მიუწვდომელია"
        case 0x7F: return "სერვისი ამ სესიაში მიუწვდომელია"
        case 0x81...0x8F: return "ავტომობილის მდგომარეობა არ შეესაბამება"
        case 0x92: return "ძაბვა მაღალია"
        case 0x93: return "ძაბვა დაბალია"
        default: return String(format: "უარი ბლოკისგან (კოდი %02X)", Int(c))
        }
    }
}
