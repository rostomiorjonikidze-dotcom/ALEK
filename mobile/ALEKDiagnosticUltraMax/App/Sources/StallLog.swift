#if DEBUG && targetEnvironment(simulator)
import Foundation
import Darwin

/// მხოლოდ სატესტო აწყობაში: როდის და რატომ ვერ პასუხობდა მთავარი ნაკადი.
/// own დიდია — კომპიუტერი იყო გადატვირთული; cpu ≈ გაჩერებას — ნაკადი თვითონ ითვლიდა; ორივე მცირეა — რაღაცას ელოდა.
final class StallLog: @unchecked Sendable {
    static let shared = StallLog()
    private let lock = NSLock()
    private var answered = 0.0, sent = 0.0, waiting = false, file: UnsafeMutablePointer<FILE>?
    private let begin = CFAbsoluteTimeGetCurrent()

    func start() {
        let main = pthread_mach_thread_np(pthread_self())
        file = fopen(NSTemporaryDirectory() + "alek-stalls.txt", "a")
        write("გაშვება \(ProcessInfo.processInfo.arguments.dropFirst().joined(separator: " ")) ბირთვი \(ProcessInfo.processInfo.activeProcessorCount)")
        Thread.detachNewThread { [self] in watch(main) }
    }
    func mark(_ s: String) { write("ნიშნული: " + s) }

    private func write(_ s: String) {
        let t = String(format: "%.2f", CFAbsoluteTimeGetCurrent() - begin)
        lock.lock(); if let file { fputs("STALL \(t) \(s)\n", file); fflush(file) }; lock.unlock()
    }

    private func watch(_ main: thread_act_t) {
        var cpu0 = 0.0, own = 0.0, shown = 0.0
        while true {
            lock.lock(); let w = waiting, s = sent, a = answered; lock.unlock()
            let now = CFAbsoluteTimeGetCurrent()
            if !w {
                if a - s > 0.5 { write(String(format: "გაჩერდა %.2f წმ, cpu %.2f, own %.2f", a - s, cpu(main) - cpu0, own)) }
                cpu0 = cpu(main); own = 0; shown = 0
                lock.lock(); waiting = true; sent = now; lock.unlock()
                DispatchQueue.main.async { [self] in let t = CFAbsoluteTimeGetCurrent(); lock.lock(); answered = t; waiting = false; lock.unlock() }
            } else if now - s > 0.8, now - shown > 2 {
                shown = now
                write(String(format: "ჯერ დგას %.2f წმ, cpu %.2f, own %.2f: ", now - s, cpu(main) - cpu0, own) + stack(main))
            }
            usleep(50_000)
            own += max(0, CFAbsoluteTimeGetCurrent() - now - 0.06)
        }
    }

    private func cpu(_ t: thread_act_t) -> Double {
        var i = thread_basic_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<thread_basic_info_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { thread_info(t, thread_flavor_t(THREAD_BASIC_INFO), $0, &n) } }
        guard r == KERN_SUCCESS else { return 0 }
        return Double(i.user_time.seconds + i.system_time.seconds) + Double(i.user_time.microseconds + i.system_time.microseconds) / 1e6
    }

    /// მთავარი ნაკადის გამოძახებები (Intel-ის სიმულატორი)
    private func stack(_ t: thread_act_t) -> String {
        #if arch(x86_64)
        var s = x86_thread_state64_t(), n = mach_msg_type_number_t(MemoryLayout<x86_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        var pcs = [UInt](repeating: 0, count: 60), k = 0
        guard thread_suspend(t) == KERN_SUCCESS else { return "" }
        let r = withUnsafeMutablePointer(to: &s) { $0.withMemoryRebound(to: natural_t.self, capacity: Int(n)) { thread_get_state(t, thread_state_flavor_t(x86_THREAD_STATE64), $0, &n) } }
        if r == KERN_SUCCESS {
            pcs[0] = UInt(s.__rip); k = 1
            var fp = UInt(s.__rbp)
            while k < 60, fp > 4096 {
                var pair: (UInt, UInt) = (0, 0), got: vm_size_t = 0
                let e = withUnsafeMutablePointer(to: &pair) { vm_read_overwrite(mach_task_self_, vm_address_t(fp), 16, vm_address_t(UInt(bitPattern: $0)), &got) }
                guard e == KERN_SUCCESS, pair.0 > fp else { break }
                pcs[k] = pair.1; k += 1; fp = pair.0
            }
        }
        thread_resume(t)
        return pcs.prefix(k).map { pc in
            var d = Dl_info()
            guard dladdr(UnsafeRawPointer(bitPattern: pc), &d) != 0, let f = d.dli_sname else { return "?" }
            return String(cString: f) + "@" + (d.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "" } ?? "")
        }.joined(separator: " < ")
        #else
        return ""
        #endif
    }
}
#endif
