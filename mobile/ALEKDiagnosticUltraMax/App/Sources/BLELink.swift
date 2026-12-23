import CoreBluetooth
import AlekCore

struct BLEDevice: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let rssi: Int
    /// სახელით ჰგავს დიაგნოსტიკურ ადაპტერს
    var likely: Bool { Self.words.contains { name.lowercased().contains($0) } }
    static let words = ["obd", "elm", "vlink", "v-link", "vgate", "icar", "veepeak", "lelink", "carista", "viecar", "konnwei", "kw90", "scan", "car", "diag", "ios-", "tonwon", "uni"]
}

enum BLEState: Equatable, Sendable { case unknown, ready, off, denied, unsupported }

/// ერთი CBCentralManager მთელ აპზე. მუშაობს საკუთარ რიგზე; მთავარ ნაკადს არ ეხება.
final class BLECentral: NSObject, CBCentralManagerDelegate, @unchecked Sendable {
    enum Event: Sendable { case state(BLEState), device(BLEDevice) }
    static let shared = BLECentral()
    static var allowed: Bool { CBCentralManager.authorization == .allowedAlways }

    let queue = DispatchQueue(label: "alek.bluetooth", qos: .userInitiated)
    private var central: CBCentralManager?
    private var found: [UUID: CBPeripheral] = [:]
    private var links: [UUID: BLELink] = [:]
    private var scan: AsyncStream<Event>.Continuation?
    private var scanID = 0
    private var waiting: [(BLEState) -> Void] = []

    private func manager() -> CBCentralManager {
        if let central { return central }
        let c = CBCentralManager(delegate: self, queue: queue, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        central = c
        return c
    }

    private static func state(_ c: CBCentralManager) -> BLEState {
        switch c.state {
        case .poweredOn: return .ready
        case .poweredOff, .resetting: return .off
        case .unauthorized: return .denied
        case .unsupported: return .unsupported
        default: return .unknown
        }
    }

    /// მოწყობილობების ძებნა, სანამ ნაკადს ვინმე კითხულობს
    func events() -> AsyncStream<Event> {
        AsyncStream(bufferingPolicy: .bufferingNewest(200)) { k in
            queue.async { [self] in
                scan?.finish()
                scanID += 1
                let id = scanID
                scan = k
                k.onTermination = { [weak self] _ in
                    self?.queue.async { [weak self] in
                        guard let self, self.scanID == id else { return }
                        self.scan = nil
                        if self.central?.state == .poweredOn { self.central?.stopScan() }
                    }
                }
                let m = manager()
                k.yield(.state(Self.state(m)))
                if m.state == .poweredOn { begin(m) }
            }
        }
    }

    private func begin(_ m: CBCentralManager) {
        m.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    // MARK: ბმულისთვის (მხოლოდ `queue`-ზე)

    func whenReady(_ f: @escaping (BLEState) -> Void) {
        let m = manager(), s = Self.state(m)
        if s == .unknown { waiting.append(f) } else { f(s) }
    }

    func attach(_ l: BLELink) -> CBPeripheral? {
        let m = manager()
        guard let p = found[l.id] ?? m.retrievePeripherals(withIdentifiers: [l.id]).first else { return nil }
        found[l.id] = p; links[l.id] = l
        m.connect(p, options: nil)
        return p
    }

    func detach(_ l: BLELink) {
        guard links[l.id] === l else { return }
        links[l.id] = nil
        if let p = found[l.id], central?.state == .poweredOn { central?.cancelPeripheralConnection(p) }
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        let s = Self.state(c)
        scan?.yield(.state(s))
        if s == .ready, scan != nil { begin(c) }
        if s != .unknown { let w = waiting; waiting = []; w.forEach { $0(s) } }
        if s != .ready { links.values.forEach { $0.dropped("Bluetooth გამორთულია") } }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData a: [String: Any], rssi: NSNumber) {
        guard let n = (a[CBAdvertisementDataLocalNameKey] as? String) ?? p.name, !n.isEmpty else { return }
        found[p.identifier] = p
        scan?.yield(.device(BLEDevice(id: p.identifier, name: n, rssi: rssi.intValue)))
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { links[p.identifier]?.connected() }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { links[p.identifier]?.dropped("ადაპტერმა დაკავშირება უარყო") }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { links[p.identifier]?.dropped(nil) }
}

/// ცნობილი BLE UART სერვისები. სხვა ადაპტერზე მოწმდება ყველა შესაფერისი წყვილი.
enum UART {
    struct Port { let service: String; let tx: String; let rx: String }
    static let known: [Port] = [
        Port(service: "FFF0", tx: "FFF2", rx: "FFF1"),
        Port(service: "FFF0", tx: "FFF1", rx: "FFF2"),
        Port(service: "FFE0", tx: "FFE1", rx: "FFE1"),
        Port(service: "18F0", tx: "2AF1", rx: "2AF0"),
        Port(service: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E", tx: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E", rx: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"),
        Port(service: "49535343-FE7D-4AE5-8FA9-9FAFD205E455", tx: "49535343-8841-43F4-A8D4-ECBE34729BB3", rx: "49535343-1E4D-4BD9-BA61-23C647249616"),
        Port(service: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2", tx: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F", rx: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F")
    ]
    /// სისტემური სერვისები, რომლებსაც ტექსტური არხი არ აქვს
    static let ignored: Set<String> = ["1800", "1801", "180A", "180F", "180D", "1805", "1812"]

    /// რაც პატარაა, ის ადრე მოწმდება; nil — არ მოწმდება
    static func rank(service: String, tx: String) -> Int? {
        let s = service.uppercased(), t = tx.uppercased()
        if ignored.contains(s) { return nil }
        if let i = known.firstIndex(where: { $0.service == s && $0.tx == t }) { return i }
        return known.contains { $0.service == s } ? 50 : 100
    }
}

/// ELM327 Bluetooth LE ადაპტერი
final class BLELink: NSObject, ByteLink, CBPeripheralDelegate, @unchecked Sendable {
    let id: UUID
    let name: String
    let isSimulation = false

    private struct Port { let tx: CBCharacteristic; let rx: [CBCharacteristic]; let rank: Int }
    private let hub: BLECentral
    private var q: DispatchQueue { hub.queue }
    private var peripheral: CBPeripheral?
    private var out: AsyncStream<LinkEvent>.Continuation?
    private var opening: CheckedContinuation<Void, Error>?
    private var attempt = 0
    private var services = 0
    private var ports: [Port] = []
    private var next = 0
    private var tx: CBCharacteristic?
    private var subscribing = 0
    private var probe: [UInt8] = []

    private var outbox: [Data] = []
    private var writing: CheckedContinuation<Void, Error>?
    private var writeID = 0

    init(id: UUID, name: String, hub: BLECentral = .shared) { self.id = id; self.name = name; self.hub = hub }

    // MARK: ByteLink

    func open() async throws -> AsyncStream<LinkEvent> {
        let (stream, k) = AsyncStream.makeStream(of: LinkEvent.self)
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            q.async { self.begin(k, c) }
        }
        return stream
    }

    func write(_ bytes: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            q.async { self.enqueue(Data(bytes), c) }
        }
    }

    func close() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            q.async {
                self.reset(LinkError.closed)
                self.hub.detach(self)
                c.resume()
            }
        }
    }

    // MARK: დაკავშირება

    private func begin(_ k: AsyncStream<LinkEvent>.Continuation, _ c: CheckedContinuation<Void, Error>) {
        reset(LinkError.closed)
        attempt += 1
        let a = attempt
        out = k; opening = c
        q.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.attempt == a, self.opening != nil else { return }
            self.fail("ადაპტერმა არ უპასუხა. შეამოწმე, რომ ჩართულია და ახლოსაა")
        }
        hub.whenReady { [weak self] s in
            guard let self, self.attempt == a, self.opening != nil else { return }
            switch s {
            case .ready:
                guard let p = self.hub.attach(self) else { self.fail("ადაპტერი ვერ მოიძებნა"); return }
                self.peripheral = p
                p.delegate = self
                if p.state == .connected { self.connected() }
            case .denied: self.fail("Bluetooth-ის ნებართვა გამორთულია")
            case .unsupported: self.fail("მოწყობილობას Bluetooth LE არ აქვს")
            default: self.fail("ჩართე Bluetooth")
            }
        }
    }

    fileprivate func connected() {
        guard opening != nil, services == 0 else { return }
        peripheral?.discoverServices(nil)
    }

    fileprivate func dropped(_ why: String?) {
        if opening != nil { fail(why ?? "კავშირი გაწყდა"); return }
        let o = out
        reset(LinkError.closed)
        o?.yield(.closed(why)); o?.finish()
    }

    private func fail(_ s: String) {
        reset(LinkError.openFailed(s))
        hub.detach(self)
    }

    /// ყველა მოლოდინის დასრულება. გამოძახების შემდეგ არცერთი continuation აღარ რჩება.
    private func reset(_ e: Error) {
        if let c = opening { opening = nil; c.resume(throwing: e) }
        if let w = writing { writing = nil; w.resume(throwing: e) }
        out?.finish(); out = nil
        outbox = []; ports = []; next = 0; services = 0; subscribing = 0; tx = nil; probe = []
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard opening != nil else { return }
        let s = (p.services ?? []).filter { !UART.ignored.contains($0.uuid.uuidString.uppercased()) }
        guard error == nil, !s.isEmpty else { fail("ეს მოწყობილობა დიაგნოსტიკური ადაპტერი არ არის"); return }
        services = s.count
        s.forEach { p.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard opening != nil else { return }
        let c = s.characteristics ?? []
        let rx = c.filter { !$0.properties.isDisjoint(with: [.notify, .indicate]) }
        if !rx.isEmpty {
            for t in c where !t.properties.isDisjoint(with: [.write, .writeWithoutResponse]) {
                if let r = UART.rank(service: s.uuid.uuidString, tx: t.uuid.uuidString) { ports.append(Port(tx: t, rx: rx, rank: r)) }
            }
        }
        services -= 1
        if services == 0 { ports.sort { $0.rank < $1.rank }; services = -1; tryPort() }
    }

    /// შემდეგი არხი: ირთვება შეტყობინებები, იგზავნება ATI და ველოდებით პასუხს
    private func tryPort() {
        guard opening != nil else { return }
        guard next < ports.count, let p = peripheral else { fail("ეს მოწყობილობა დიაგნოსტიკური ადაპტერი არ არის"); return }
        let x = ports[next]
        next += 1; tx = x.tx; probe = []
        let off = x.rx.filter { !$0.isNotifying }
        subscribing = off.count
        if off.isEmpty { ask() } else { off.forEach { p.setNotifyValue(true, for: $0) } }
        let n = next, a = attempt
        q.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.attempt == a, self.next == n, self.opening != nil else { return }
            if self.probe.isEmpty { self.tryPort() } else { self.opened() }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard opening != nil, subscribing > 0 else { return }
        subscribing -= 1
        if subscribing == 0 { ask() }
    }

    private func ask() {
        guard let p = peripheral, let t = tx else { return }
        p.writeValue(Data("ATI\r".utf8), for: t, type: Self.kind(t))
    }

    private func opened() {
        guard let c = opening else { return }
        opening = nil; probe = []
        c.resume()
    }

    // MARK: მონაცემები

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard error == nil, let d = c.value, !d.isEmpty else { return }
        if opening != nil {
            probe += d
            if probe.contains(0x3E) { opened() }
        } else { out?.yield(.data([UInt8](d))) }
    }

    private static func kind(_ c: CBCharacteristic) -> CBCharacteristicWriteType { c.properties.contains(.write) ? .withResponse : .withoutResponse }

    private func enqueue(_ d: Data, _ c: CheckedContinuation<Void, Error>) {
        guard opening == nil, out != nil, let t = tx, let p = peripheral, p.state == .connected else { c.resume(throwing: LinkError.notOpen); return }
        if let w = writing { writing = nil; w.resume(throwing: LinkError.writeFailed("შეწყდა")) }
        let n = max(20, p.maximumWriteValueLength(for: Self.kind(t)))
        outbox = stride(from: 0, to: d.count, by: n).map { d.subdata(in: $0..<min($0 + n, d.count)) }
        writing = c
        writeID += 1
        let id = writeID
        q.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.writeID == id, let w = self.writing else { return }
            self.writing = nil; self.outbox = []
            w.resume(throwing: LinkError.writeFailed("ადაპტერი არ პასუხობს"))
        }
        push()
    }

    private func push() {
        guard let p = peripheral, let t = tx, writing != nil else { return }
        if Self.kind(t) == .withResponse {
            if let d = outbox.first { p.writeValue(d, for: t, type: .withResponse) } else { written() }
            return
        }
        while let d = outbox.first {
            guard p.canSendWriteWithoutResponse else { return }     // გაგრძელდება peripheralIsReady-ში
            p.writeValue(d, for: t, type: .withoutResponse)
            outbox.removeFirst()
        }
        written()
    }

    private func written() { if let w = writing { writing = nil; w.resume() } }

    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) { push() }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        guard writing != nil else { return }
        if let e = error { writing?.resume(throwing: LinkError.writeFailed(e.localizedDescription)); writing = nil; outbox = []; return }
        if !outbox.isEmpty { outbox.removeFirst() }
        push()
    }
}
