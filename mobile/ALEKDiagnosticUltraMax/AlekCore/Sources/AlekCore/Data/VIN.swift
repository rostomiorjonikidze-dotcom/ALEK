import Foundation

public struct VIN: Sendable, Equatable, Codable {
    public let text: String
    public let make: String?
    public let country: String?
    public let year: Int?
    public let checkDigitOK: Bool?

    public init?(_ s: String) {
        let t = s.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard t.count == 17, !t.contains(where: { "IOQ".contains($0) }), t.contains(where: \.isNumber) else { return nil }
        let c = Array(t)
        text = t
        let w = String(c[0..<3])
        make = Self.wmi[w] ?? Self.wmi[String(c[0..<2])]
        country = Self.country(c[0], c[1])
        let na = "12345".contains(c[0])
        checkDigitOK = na ? Self.check(c) : nil
        // მოდელის წელი მე‑10 ნიშანში სავალდებულოა მხოლოდ ჩრდ. ამერიკაში; ევროპელები ხშირად არ იყენებენ
        let codes = Array("ABCDEFGHJKLMNPRSTVWXY123456789")
        if na || Self.yearMakes.contains(make ?? ""), let i = codes.firstIndex(of: c[9]) {
            var y = 1980 + i
            let now = Calendar(identifier: .gregorian).component(.year, from: Date())
            if na ? c[6].isLetter : true, y + 30 <= now + 1 { y += 30 }
            year = y
        } else { year = nil }
    }

    static func check(_ c: [Character]) -> Bool {
        let v: [Character: Int] = ["A": 1, "B": 2, "C": 3, "D": 4, "E": 5, "F": 6, "G": 7, "H": 8, "J": 1, "K": 2, "L": 3, "M": 4, "N": 5, "P": 7, "R": 9, "S": 2, "T": 3, "U": 4, "V": 5, "W": 6, "X": 7, "Y": 8, "Z": 9]
        let w = [8, 7, 6, 5, 4, 3, 2, 10, 0, 9, 8, 7, 6, 5, 4, 3, 2]
        let s = zip(c, w).reduce(0) { $0 + (v[$1.0] ?? Int(String($1.0)) ?? 0) * $1.1 } % 11
        return c[8] == (s == 10 ? "X" : Character(String(s)))
    }

    static let yearMakes: Set<String> = ["Hyundai", "Kia", "Audi", "Volkswagen", "Škoda", "SEAT", "Cupra", "Land Rover", "Jaguar", "Volvo", "Porsche"]

    static func country(_ a: Character, _ b: Character) -> String? {
        switch a {
        case "1", "4", "5": return "აშშ"
        case "2": return "კანადა"
        case "3": return "მექსიკა"
        case "J": return "იაპონია"
        case "K": return "სამხრეთ კორეა"
        case "L": return "ჩინეთი"
        case "S": return b <= "M" ? "დიდი ბრიტანეთი" : b >= "U" ? "პოლონეთი" : "გერმანია"
        case "T": return b <= "H" ? "შვეიცარია" : b <= "P" ? "ჩეხეთი" : b <= "V" ? "უნგრეთი" : "პორტუგალია"
        case "V": return b <= "E" ? "ავსტრია" : b <= "R" ? "საფრანგეთი" : b <= "W" ? "ესპანეთი" : nil
        case "W": return "გერმანია"
        case "X": return b >= "S" || b.isNumber ? "რუსეთი" : b >= "L" && b <= "R" ? "ნიდერლანდები" : nil
        case "Y": return b <= "E" ? "ბელგია" : b <= "K" ? "ფინეთი" : b >= "S" && b <= "W" ? "შვედეთი" : nil
        case "Z": return "იტალია"
        case "N": return b >= "L" && b <= "R" ? "თურქეთი" : nil
        case "M": return b <= "E" ? "ინდოეთი" : nil
        case "9": return b <= "E" || b >= "3" ? "ბრაზილია" : nil
        case "8": return "სამხრეთ ამერიკა"
        case "A": return "სამხრეთ აფრიკა"
        default: return nil
        }
    }

    /// მწარმოებლის კოდი (ISO 3780) → მარკა მონაცემთა ბაზის დასახელებით
    static let wmi: [String: String] = [
        "ZAR": "Alfa Romeo", "ZAS": "Alfa Romeo", "ZFA": "Fiat", "ZFC": "Fiat", "ZLA": "Lancia", "ZAA": "Fiat", "ZFF": "Ferrari", "ZHW": "Lamborghini", "ZPB": "Lamborghini", "ZAM": "Maserati", "ZN6": "Maserati", "ZAC": "Jeep", "ZDC": "Honda", "NM4": "Fiat",
        "WME": "smart", "HES": "smart", "VF3": "Peugeot", "VR3": "Peugeot", "VF7": "Citroën", "VR7": "Citroën", "VR1": "DS", "W0L": "Opel", "W0V": "Opel", "VXK": "Opel", "VXE": "Opel", "KL3": "Opel", "W0S": "Opel", "VX1": "Opel", "Z8T": "Peugeot", "VSX": "Opel",
        "VF1": "Renault", "VF2": "Renault", "VF6": "Renault", "VFA": "Alpine", "VNV": "Renault", "UU1": "Dacia", "UU3": "ARO", "X7L": "Renault", "NM1": "Renault", "8A1": "Renault", "93Y": "Renault",
        "WBA": "BMW", "WBS": "BMW", "WBY": "BMW", "WBX": "BMW", "WB1": "BMW", "4US": "BMW", "5UX": "BMW", "5YM": "BMW", "3MW": "BMW", "3MF": "BMW", "WMW": "MINI", "SCA": "Rolls-Royce",
        "WDB": "Mercedes-Benz", "WDD": "Mercedes-Benz", "WDC": "Mercedes-Benz", "WDF": "Mercedes-Benz", "W1K": "Mercedes-Benz", "W1N": "Mercedes-Benz", "W1V": "Mercedes-Benz", "W1T": "Mercedes-Benz", "4JG": "Mercedes-Benz", "55S": "Mercedes-Benz", "VSA": "Mercedes-Benz", "WD3": "Mercedes-Benz", "WD4": "Mercedes-Benz", "WMX": "Mercedes-Benz",
        "WVW": "Volkswagen", "WV1": "Volkswagen", "WV2": "Volkswagen", "WV3": "Volkswagen", "WVG": "Volkswagen", "1VW": "Volkswagen", "3VW": "Volkswagen", "3VV": "Volkswagen", "1V2": "Volkswagen", "9BW": "Volkswagen", "XW8": "Volkswagen", "LFV": "Volkswagen", "LSV": "Volkswagen",
        "WAU": "Audi", "WUA": "Audi", "WA1": "Audi", "TRU": "Audi", "TMB": "Škoda", "VSS": "SEAT", "WP0": "Porsche", "WP1": "Porsche",
        "WF0": "Ford", "1FA": "Ford", "1FM": "Ford", "1FT": "Ford", "1FD": "Ford", "2FM": "Ford", "3FA": "Ford", "NM0": "Ford", "X9F": "Ford", "2FA": "Ford", "3FM": "Ford", "3FT": "Ford", "MAJ": "Ford", "5LM": "Lincoln", "1LN": "Lincoln", "3LN": "Lincoln", "2LM": "Lincoln", "4M2": "Mercury",
        "SAL": "Land Rover", "SAD": "Jaguar", "SAJ": "Jaguar", "SCC": "Lotus", "SCF": "Aston Martin", "SCB": "Bentley", "SBM": "McLaren", "SAR": "Rover", "SDB": "Peugeot", "SHH": "Honda", "SHS": "Honda", "SB1": "Toyota", "SJN": "Nissan", "SJK": "Infiniti",
        "YV1": "Volvo", "YV4": "Volvo", "LVY": "Volvo", "7JR": "Volvo", "LYV": "Volvo", "YS3": "Saab", "LPS": "Polestar", "YSM": "Polestar",
        "JT": "Toyota", "JTH": "Lexus", "JTJ": "Lexus", "2T2": "Lexus", "58A": "Lexus", "VNK": "Toyota", "NMT": "Toyota", "XW7": "Toyota", "4T": "Toyota", "5TD": "Toyota", "5TF": "Toyota", "5TB": "Toyota", "2T1": "Toyota", "2T3": "Toyota", "3TM": "Toyota", "5YF": "Toyota", "7MU": "Toyota",
        "JHM": "Honda", "JHL": "Honda", "1HG": "Honda", "2HG": "Honda", "2HK": "Honda", "5J6": "Honda", "5FN": "Honda", "19X": "Honda", "7FA": "Honda", "3CZ": "Honda", "JH4": "Acura", "19U": "Acura", "5J8": "Acura", "19V": "Acura",
        "JN": "Nissan", "JN1": "Nissan", "JN8": "Nissan", "1N4": "Nissan", "1N6": "Nissan", "3N1": "Nissan", "5N1": "Nissan", "VSK": "Nissan", "KNM": "Nissan", "JNK": "Infiniti", "5N3": "Infiniti",
        "JM": "Mazda", "JM1": "Mazda", "JM3": "Mazda", "JMZ": "Mazda", "3MZ": "Mazda", "7MM": "Mazda", "JF": "Subaru", "JF1": "Subaru", "JF2": "Subaru", "4S3": "Subaru", "4S4": "Subaru", "JA": "Isuzu", "JMB": "Mitsubishi", "JMY": "Mitsubishi", "JA3": "Mitsubishi", "JA4": "Mitsubishi", "MMB": "Mitsubishi", "MMC": "Mitsubishi", "4A3": "Mitsubishi", "4A4": "Mitsubishi", "XMC": "Mitsubishi", "ML3": "Mitsubishi", "Z8U": "Mitsubishi",
        "JS": "Suzuki", "JSA": "Suzuki", "TSM": "Suzuki", "MA3": "Suzuki", "JDA": "Daihatsu", "JAA": "Isuzu", "JAC": "Isuzu",
        "KMH": "Hyundai", "KM8": "Hyundai", "5NP": "Hyundai", "5NM": "Hyundai", "TMA": "Hyundai", "NLH": "Hyundai", "MAL": "Hyundai", "Z94": "Hyundai", "KNA": "Kia", "KND": "Kia", "KNE": "Kia", "5XX": "Kia", "5XY": "Kia", "U5Y": "Kia", "U6Y": "Kia", "3KP": "Kia", "KMT": "Genesis", "KMU": "Genesis", "KPT": "SsangYong", "KPA": "SsangYong", "KPB": "SsangYong",
        "KL1": "Chevrolet", "KL7": "Chevrolet", "KLA": "Daewoo", "KLY": "Chevrolet", "1G1": "Chevrolet", "1GC": "Chevrolet", "1GN": "Chevrolet", "2G1": "Chevrolet", "3G1": "Chevrolet", "3GN": "Chevrolet", "3GC": "Chevrolet", "2GN": "Chevrolet", "1G6": "Cadillac", "1GY": "Cadillac", "3GY": "Cadillac", "1G4": "Buick", "KL4": "Buick", "LRB": "Buick", "2G4": "Buick", "5GA": "Buick", "1GK": "GMC", "1GT": "GMC", "2GK": "GMC", "3GT": "GMC", "3GK": "GMC", "1G2": "Pontiac", "1G8": "Saturn", "6G1": "Holden",
        "1C3": "Chrysler", "2C3": "Chrysler", "2C4": "Chrysler", "1A4": "Chrysler", "1C4": "Jeep", "1J4": "Jeep", "1J8": "Jeep", "3C4": "Dodge", "1B3": "Dodge", "2B3": "Dodge", "2D4": "Dodge", "1D7": "Dodge", "1C6": "RAM", "3C6": "RAM", "3C7": "RAM",
        "5YJ": "Tesla", "7SA": "Tesla", "LRW": "Tesla", "XP7": "Tesla", "7FC": "Rivian", "XTA": "Lada", "X96": "GAZ", "XTT": "UAZ", "LGX": "BYD", "LC0": "BYD", "LGW": "Great Wall", "LVV": "Chery", "LSJ": "MG", "L6T": "Geely", "LB3": "Geely", "VR": "Peugeot", "ZA9": "Pagani", "WMA": "MAN", "XLR": "DAF", "YS2": "Scania", "TK9": "SOR", "ZCF": "Iveco"
    ]
}
