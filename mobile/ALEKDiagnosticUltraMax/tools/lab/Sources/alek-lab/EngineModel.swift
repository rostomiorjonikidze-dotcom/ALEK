import Foundation
import AlekCore

/// ვირტუალური ძრავა: ჩვენებები ფიზიკიდან ითვლება და არა დასკვნის ზღვრებიდან.
/// ჰაერი: სიჩქარე-სიმკვრივის განტოლება; გაჟონვა: კრიტიკული დინება ხვრელში (მუდმივი, სანამ კოლექტორში ვაკუუმია);
/// საწვავი: ბლოკი λ=1-ს იცავს, ამიტომ კორექცია ნამდვილი და გაზომილი ჰაერის და საწვავის შეფარდებიდან გამოდის.
final class EngineModel: @unchecked Sendable {
    // ძრავის მონაცემები
    let diesel: Bool, litres: Double, hasMAF: Bool, noise: Double
    var rpm = 760.0, running = true, warm = 91.0, ambient = 18.0, baro = 100.0, runtime = 1500.0
    // ხარვეზები
    var leakArea = 0.0            // მმ² ხვრელი დროსელის შემდეგ
    var mafGain = 1.0             // ხარჯმზომის ცდომილება
    var pumpLimit = 99.0          // გ/წმ, რამდენ საწვავს გაატარებს სისტემა უწნევოდ ვარდნის გარეშე
    var fuelGain = 1.0            // ყველა რეჟიმში ერთნაირად ნაკლები/მეტი საწვავი
    var drip = 0.0                // გ/წმ, ინჟექტორის გაჟონვა ან ღია ორთქლის სარქველი
    var alternator = 14.1, battery = 12.6
    var catalystDead = false, upstreamDead = false, rough = 0.0
    var railGain = 1.0, soot = 1.0, dpfOffset = 0.0, boostLeak = 1.0, egrStuck: Double?, adblue = 60.0
    var voltmeter = true          // ბლოკი თვითონ ზომავს ძაბვას (PID 42)
    var signedTrim = false        // რეალური Fiat Palio-ს ჩანაწერის მსგავსად: კორექცია ნიშნიანი ბაიტია და არა 128-ით წანაცვლებული
    var zones: [ECUAddress: String] = [:]
    var override: [UInt8: [UInt8]] = [:]     // გაწყვეტილი სენსორი და სხვა
    private var r: SeededRNG, phase = 0.0

    init(diesel: Bool, rng: inout SeededRNG) {
        self.diesel = diesel
        litres = Double.random(in: diesel ? 1.4...2.9 : 1.0...3.0, using: &rng)
        hasMAF = diesel || Int.random(in: 0..<4, using: &rng) > 0
        noise = Double.random(in: 0.3...1.6, using: &rng)
        warm = Double.random(in: 86...101, using: &rng); ambient = Double.random(in: -5...34, using: &rng); baro = Double.random(in: 84...102, using: &rng)
        alternator = Double.random(in: 13.6...14.7, using: &rng); battery = Double.random(in: 12.3...12.8, using: &rng)
        r = SeededRNG(rng.next())
    }
    private func n(_ s: Double) -> Double { Double.random(in: -1...1, using: &r) * s * noise }

    /// ჰაერი, რომელსაც ძრავა ამ ბრუნზე დატვირთვის გარეშე წვავს (გ/წმ): ხახუნის დაფარვა, ≈0.9 გ/წმ ლიტრზე უქმ სვლაზე
    private var needed: Double { 0.9 * litres * pow(rpm / 760, 1.05) }
    /// კრიტიკული დინება: ṁ = Cd·A·p·√(γ/RT·(2/(γ+1))^((γ+1)/(γ−1)))
    private var leak: Double {
        let t = ambient + 273.15
        return 0.7 * leakArea * 1e-6 * baro * 1000 * (1.4 / (287 * t) * pow(2 / 2.4, 6)).squareRoot() * 1000
    }
    private var air: Double { max(needed, leak) }
    private var manifold: Double {   // ჰაერი = p·Vd·n/2·ηv/(R·T)
        let v = litres / 1000 * rpm / 120 * 0.75
        return min(baro, air / 1000 * 287 * (ambient + 293) / v / 1000)
    }
    private var totalTrim: Double {
        let measured = max(0.05, hasMAF ? (air - leak) * mafGain : air)
        let want = air / 14.7, cap = min(1, pumpLimit / want)
        // (measured/14.7)·(1+t)·fuelGain·cap + drip = want
        return ((want - drip) / (measured / 14.7 * fuelGain * cap) - 1) * 100
    }

    func value(_ p: UInt8) -> [UInt8]? {
        if let o = override[p] { return o }
        func b(_ x: Double) -> [UInt8] { [UInt8(max(0, min(255, x.rounded())))] }
        func w(_ x: Double) -> [UInt8] { let v = Int(max(0, min(65535, x.rounded()))); return [UInt8(v >> 8), UInt8(v & 255)] }
        phase += 0.37
        let high = rpm > 1500
        switch p {
        case 0x03: return diesel ? nil : [running ? 2 : 1, 0]
        case 0x04: return b((running ? (high ? 24 : 21) + n(1.5) : 0) * 2.55)
        case 0x05: return b(warm + 40)
        case 0x06, 0x07:
            guard !diesel else { return nil }
            guard running else { return [signedTrim ? 0 : 128] }
            let t = totalTrim, long = max(-25, min(25, t * 0.85)), short = max(-25, min(25, t - long))
            let x = (p == 7 ? long : short + n(2)) * 1.28
            return signedTrim ? [UInt8(bitPattern: Int8(max(-127, min(127, x.rounded()))))] : b(x + 128)
        case 0x0B: return b(running ? (diesel ? baro + (high ? 18 * boostLeak : 1) : manifold) + n(0.6) : baro)
        case 0x0C: return w(running ? (rpm + n(9) + rough * sin(phase * 5)) * 4 : 0)
        case 0x0D: return [0]
        case 0x0E: return diesel ? nil : b((running ? 12 + n(2) : 0) * 2 + 128)
        case 0x0F: return b(ambient + (running ? 12 : 4) + 40)
        case 0x10: return hasMAF ? w(running ? max(0, (diesel ? litres * rpm / 120 * 1.15 * 0.75 : air - leak) * mafGain + n(0.05)) * 100 : 0) : nil
        case 0x11: return b((diesel ? 80 : high ? 19 : 15) * 2.55)
        case 0x13: return diesel ? nil : [3]
        case 0x14: return diesel ? nil : [UInt8(running ? (upstreamDead ? 90 : 90 + 72 * sin(phase * 3.1)) : 88), 0x80]
        case 0x15: return diesel ? nil : [UInt8(running ? (catalystDead ? 90 + 70 * sin(phase * 2.7) : 136 + n(2)) : 88), 0xFF]
        case 0x1C: return [6]
        case 0x1F: return w(running ? runtime : 0)
        case 0x2F: return [150]
        case 0x33: return b(baro)
        case 0x42: return !voltmeter ? nil : w((running ? alternator + n(0.05) : battery) * 1000)
        case 0x46: return b(ambient + 40)
        case 0x51: return [diesel ? 4 : 1]
        case 0x69:
            guard diesel else { return nil }
            let cmd = high ? 15.0 : 30.0, act = egrStuck ?? cmd + n(1)
            return [0x07, UInt8(cmd * 2.55), UInt8(max(0, act * 2.55)), UInt8(max(0, min(255, (act / cmd - 1) * 128 + 128))), 0, 0, 0]
        case 0x6D:
            guard diesel else { return nil }
            let cmd = (running ? (high ? 62000.0 : 28500) : 0) / 10, act = cmd * railGain * (1 + n(0.01))
            return [0x07] + w(cmd) + w(act) + [90, 0, 0, 0, 0, 0]
        case 0x70:
            guard diesel else { return nil }
            let cmd = baro + (running && high ? 32 : 0), act = baro + (cmd - baro) * boostLeak
            return [0x07] + w(cmd * 32) + w(act * 32) + [0, 0, 0, 0, 1]
        case 0x7A:
            guard diesel else { return nil }
            let q = litres * rpm / 1500          // მოცულობითი დინება: წნევათა სხვაობა მის კვადრატთან ახლოს იზრდება
            return [0x01] + w(((running ? 0.55 * soot * pow(q, 1.3) : 0) + dpfOffset + 0.02) * 100) + [0, 0, 0, 0]
        case 0x85: return diesel ? [0x04, 0, 0, 0, 0, UInt8(adblue * 2.55), 0, 0, 0, 0] : nil
        default: return nil
        }
    }
    static let pids: [UInt8] = [0x03, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x13, 0x14, 0x15, 0x1C, 0x1F, 0x2F, 0x33, 0x42, 0x46, 0x51, 0x69, 0x6D, 0x70, 0x7A, 0x85]
    /// ბლოკის PID-ების სია (bitmap) სტატიკური მნიშვნელობებიდან იგება
    func table() -> [UInt8: [UInt8]] { Self.pids.reduce(into: [0x01: [0, diesel ? 0x0F : 0x07, diesel ? 0xEB : 0x65, 0]]) { if let v = value($1) { $0[$1] = v } } }
}
