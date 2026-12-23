import Foundation
import AlekCore

/// დამატებითი ბაზების შემოწმება გარედან: მანქანა + მოთხოვნა + ნედლი პასუხი → აპის მნიშვნელობები
enum ExtraServer {
    static func run(_ cat: Catalog) throws {
        setvbuf(stdout, nil, _IOFBF, 1 << 16)
        let all = try cat.allExtraVehicles()
        var cache: [String: [String: LiveCommand]] = [:]
        while let l = readLine() {
            guard let o = try JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let v = all.first(where: { $0.source == o["src"] as? String && $0.model == o["model"] as? String && $0.make == o["make"] as? String && ($0.id == o["id"] as? Int || o["id"] == nil) }) else { print("null"); continue }
            let k = v.tag + String(v.id)
            if cache[k] == nil { cache[k] = Dictionary(try cat.extraCommands(v).map { (String($0.address.req, radix: 16, uppercase: true) + "/" + ELMSession.hex($0.payload), $0) }, uniquingKeysWith: { a, _ in a }) }
            guard let c = cache[k]![(o["req"] as! String) + "/" + (o["q"] as! String)], let d = ResponseParserBytes.bytes(o["hex"] as! String) else { print("{}"); continue }
            var r: [String: Any] = ["_n": c.signals.count]
            for (s, x) in c.decode([c.payload[0] + 0x40] + c.payload.dropFirst() + d) {
                switch x { case .number(let n): r[s.key] = [n]; case .label(let t, let raw): r[s.key] = [raw, t]; case .text(let t): r[s.key] = [t] }
            }
            print(String(decoding: try JSONSerialization.data(withJSONObject: r, options: [.sortedKeys]), as: UTF8.self))
        }
        fflush(stdout)
    }
}
