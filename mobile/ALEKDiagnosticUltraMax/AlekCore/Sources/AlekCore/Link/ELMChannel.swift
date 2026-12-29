import Foundation

/// ერთი ბრძანება — ერთი პასუხი „>“ ნიშნამდე. სრულად ასინქრონული: მთავარ ნაკადს არ ეხება.
public actor ELMChannel {
    public struct Reply: Sendable { public let text: String; public let elapsed: Double }
    public struct LogLine: Sendable, Equatable { public let time: Date; public let out: Bool; public let text: String }
    /// ადაპტერთან მიმოწერა ფაილისთვის: „>“ ჩვენი ბრძანებაა, „<“ პასუხი
    public static func text(_ l: [LogLine], simulation: Bool) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return (simulation ? "სიმულაცია\n" : "") + l.map { f.string(from: $0.time) + ($0.out ? " > " : " < ") + $0.text.replacingOccurrences(of: "\r", with: "\\r") }.joined(separator: "\n")
    }

    private let link: ByteLink
    private var buffer: [UInt8] = []
    private var waiter: CheckedContinuation<String, Error>?
    private var ticket = 0
    private var owed = 0, stuck = 0, synced = true, asked = false       // რამდენ სტრიქონს აკლია „>“; პასუხები ბრძანებებს ემთხვევა თუ არა
    private var pump: Task<Void, Never>?
    private var closed = true
    /// კავშირის ნომერი: ძველი კავშირის დაგვიანებული „დახურვა“ ახალს არ უნდა შეეხოს
    private var generation = 0
    private var busy = false
    private var queue: [CheckedContinuation<Void, Never>] = []
    private var onClose: (@Sendable () -> Void)?
    /// ტესტებში დრო შემოკლებულია; რეალურ ადაპტერზე 1.0
    public let timeScale: Double
    public private(set) var log: [LogLine] = []
    public private(set) var bytesIn = 0
    public private(set) var bytesOut = 0
    public private(set) var commandCount = 0
    public static let logLimit = 4000
    static let maxReply = 262_144

    public init(link: ByteLink, timeScale: Double = 1) { self.link = link; self.timeScale = timeScale }

    public func setOnClose(_ f: @escaping @Sendable () -> Void) { onClose = f }
    public var isOpen: Bool { !closed }

    public func open() async throws {
        pump?.cancel()
        buffer.removeAll(); waiter = nil
        let stream = try await link.open()
        closed = false; owed = 0; stuck = 0; synced = true; asked = false
        generation += 1
        let g = generation
        pump = Task { [weak self] in
            for await e in stream {
                guard let self else { return }
                switch e {
                case .data(let d): await self.receive(d, g)
                case .closed: await self.linkClosed(g); return
                }
            }
            await self?.linkClosed(g)
        }
    }

    public func close() async {
        pump?.cancel(); pump = nil
        await link.close()
        linkClosed(generation, notify: false)
    }

    private func linkClosed(_ g: Int, notify: Bool = true) {
        guard !closed, g == generation else { return }
        closed = true
        note(false, "— კავშირი გაწყდა —")
        if let w = waiter { waiter = nil; w.resume(throwing: ELMFault.linkClosed) }
        if notify { onClose?() }
    }

    private func receive(_ d: [UInt8], _ g: Int) {
        guard g == generation else { return }
        bytesIn += d.count
        for b in d where b != 0 {            // ELM327-ის ცნობილი NUL ბაიტები იგნორირდება
            if b == 0x3E {                    // „>“
                let s = String(decoding: buffer, as: UTF8.self)
                buffer.removeAll(keepingCapacity: true); owed = max(0, owed - 1)
                if let w = waiter { waiter = nil; w.resume(returning: s) }
            } else {
                buffer.append(b)
                if buffer.count > Self.maxReply { buffer.removeFirst(buffer.count / 2) }   // დაცვა უსასრულო ნაკადისგან
            }
        }
    }

    private func expire(_ t: Int) {
        guard t == ticket, let w = waiter else { return }
        waiter = nil
        w.resume(throwing: ELMFault.timeout)
    }

    private func lock() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { queue.append($0) }
    }
    private func unlock() {
        if queue.isEmpty { busy = false } else { queue.removeFirst().resume() }
    }

    private func note(_ out: Bool, _ s: String) {
        log.append(LogLine(time: Date(), out: out, text: s))
        if log.count > Self.logLimit { log.removeFirst(Self.logLimit / 4) }
    }
    public func clearLog() { log.removeAll() }

    /// აგზავნის ბრძანებას და აბრუნებს პასუხს ექოს გარეშე.
    public func send(_ command: String, timeout: Double) async throws -> Reply {
        await lock()
        defer { unlock() }
        guard !closed else { throw ELMFault.linkClosed }
        if !synced { await resync(); guard !closed else { throw ELMFault.linkClosed }; guard synced else { throw ELMFault.timeout } }
        commandCount += 1
        let start = Date()
        note(true, command)
        do {
            let raw = try await exchange(Array(command.utf8) + [13], timeout: timeout)
            let t = Self.strip(raw, echo: command)
            note(false, t)
            // ადაპტერი ყოველთვის რაღაცას წერს. ცარიელი პასუხი ნიშნავს, რომ წინა ბრძანების ნარჩენი წავიკითხეთ
            if t.isEmpty, command.contains(where: { $0 != " " }) { throw ELMFault.timeout }
            return Reply(text: t, elapsed: Date().timeIntervalSince(start))
        } catch ELMFault.timeout {
            note(false, "— პასუხი დროზე არ მოვიდა —")
            await resync()
            throw closed ? ELMFault.linkClosed : ELMFault.timeout
        }
    }

    /// დაგვიანებული პასუხი შემდეგი ბრძანების პასუხად არ უნდა ჩაითვალოს. ყოველ გაგზავნილ სტრიქონს ერთი „>“ მოჰყვება: ველოდებით, სანამ ყველა ვალი დაიხურება.
    /// შეწყვეტილი ბრძანების „>“ შეიძლება საერთოდ არ მოვიდეს, ამიტომ ადაპტერს სახელსაც ვეკითხებით: სახელი მოვიდა, ე.ი. ძველი პასუხები დამთავრდა.
    private func resync() async {
        guard !closed else { return }
        var r: String?
        if synced { synced = false; r = try? await exchange([13], timeout: 1.5); if r != nil, owed == 0 { synced = true; return } }
        if !asked, !closed { asked = true; r = try? await exchange(Array("ATI".utf8) + [13], timeout: 1.5) }
        for _ in 0..<4 where !closed {
            if let t = r?.uppercased() {
                if t.contains("ELM") || t.contains("OBD") { while owed > 0, !closed, (try? await exchange([], timeout: 0.3)) != nil {}; owed = 0 }
                if owed == 0 { synced = true; asked = false; stuck = 0; return }
            }
            r = try? await exchange([], timeout: 1)
        }
        asked = false; stuck += 1
        // ადაპტერი ჩართულია, მაგრამ გაჭედილია: კავშირს ვხურავთ და ჩვეულებრივი აღდგენა თავიდან დააკავშირებს
        if stuck >= 3, !closed { let g = generation; await link.close(); linkClosed(g) }
    }

    private func exchange(_ bytes: [UInt8], timeout: Double) async throws -> String {
        buffer.removeAll(keepingCapacity: true)
        ticket += 1
        let t = ticket
        bytesOut += bytes.count; if bytes.last == 13 { owed += 1 }
        let ns = UInt64(max(0.005, timeout * timeScale) * 1e9)
        let timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: ns)
            if !Task.isCancelled { await self?.expire(t) }
        }
        defer { timer.cancel() }
        let link = self.link
        return try await withCheckedThrowingContinuation { c in
            waiter = c
            Task { [weak self] in
                guard !bytes.isEmpty else { return }          // მხოლოდ ლოდინი
                do { try await link.write(bytes) } catch { await self?.failWrite(t) }
            }
        }
    }

    private func failWrite(_ t: Int) {
        guard t == ticket, let w = waiter else { return }
        waiter = nil
        w.resume(throwing: ELMFault.linkClosed)
    }

    static func strip(_ raw: String, echo: String) -> String {
        var s = raw.replacingOccurrences(of: "\r\n", with: "\r").replacingOccurrences(of: "\n", with: "\r")
        while let f = s.first, f == "\r" || f == " " { s.removeFirst() }
        let key = echo.replacingOccurrences(of: " ", with: "").uppercased()
        if let i = s.firstIndex(of: "\r") {
            if s[..<i].replacingOccurrences(of: " ", with: "").uppercased() == key { s = String(s[s.index(after: i)...]) }
        } else if s.replacingOccurrences(of: " ", with: "").uppercased() == key { s = "" }
        return s.split(separator: "\r", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\r")
    }
}
