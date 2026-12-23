import Foundation
import AlekCore

/// stdin-იდან მოთხოვნა, stdout-ზე ჩვენი დეკოდერის შედეგი — დამოუკიდებელ Python ბიბლიოთეკებთან შესადარებლად
enum DecodeServer {
    static func run(_ cat: Catalog) throws {
        setvbuf(stdout, nil, _IOFBF, 1 << 16)
        let sae = try cat.sae()
        while let l = readLine() {
            guard let o = try JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let d = ResponseParserBytes.bytes(o["hex"] as! String) else { print("null"); continue }
            var r: [String: Any] = [:]
            if o["k"] as? String == "sae" {
                for s in sae[UInt8(o["pid"] as! Int)]?.signals ?? [] {
                    switch s.decode(d) { case .number(let n)?: r[s.key] = [n, s.unitKey]; case .label(let t, let raw)?: r[s.key] = [t, raw]; case .text(let t)?: r[s.key] = [t]; case nil: r[s.key] = NSNull() }
                }
            } else {
                var s = SignalDef(id: 0, key: "x", titleKA: "", titleEN: "", bit: o["bit"] as! Int, length: o["len"] as! Int)
                s.signed = o["signed"] as! Bool; s.littleEndian = o["le"] as? Bool ?? false
                s.mul = (o["mul"] as! NSNumber).doubleValue; s.add = (o["add"] as! NSNumber).doubleValue; s.clamp = false
                if case .number(let n)? = s.decode(d) { r["v"] = n }
            }
            print(String(decoding: try JSONSerialization.data(withJSONObject: r, options: [.sortedKeys]), as: UTF8.self))
        }
        fflush(stdout)
    }
}
enum ResponseParserBytes {
    static func bytes(_ s: String) -> [UInt8]? { let c = Array(s.utf8); guard c.count % 2 == 0 else { return nil }
        return stride(from: 0, to: c.count, by: 2).compactMap { UInt8(String(decoding: c[$0..<$0 + 2], as: UTF8.self), radix: 16) } }
}
