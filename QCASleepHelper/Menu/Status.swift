import Foundation

let job = Bundle.main.bundleIdentifier ?? "com.ath10k.QCASleepHelper"
let domain = "gui/\(getuid())"

func output(_ path: String, _ args: [String]) -> String? {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
}

func agentEnabled() -> Bool? {
    guard let url = Bundle.main.executableURL,
          let config = NSDictionary(contentsOf: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(job).plist")),
          config["Label"] as? String == job,
          (config["ProgramArguments"] as? [String])?.first == url.path,
          let listing = output("/bin/launchctl", ["print-disabled",domain]) else { return nil }
    let match = listing.split(separator: "\n").first { $0.contains("\"\(job)\"") }
    return match?.contains("disabled") != true
}

struct Snapshot {
    var driver = "—", firmware = "—", state = "Waiting", daemon = "Checking"
    var events = "—", timeouts = "—", resets = "—", exhausted = false
    var unified = false
    var running = false

    static func property(_ key: String, _ text: String) -> String? {
        guard let r = text.range(of: "\"\(key)\" = ") else { return nil }
        return text[r.upperBound...].prefix { !$0.isWhitespace }.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    static func read() -> Snapshot {
        var v = Snapshot()
        func registry(_ name: String) -> String {
            output("/usr/sbin/ioreg", ["-r","-c",name,"-l","-w0"]) ?? ""
        }
        let loader = registry("QCARomePatchRAM")
        v.unified = property("UnifiedPlugin",loader) == "Yes"
        v.driver = property("LoaderVersion",loader) ?? "—"
        v.state = property("State",loader)?.capitalized ?? "Unavailable"
        let usb = output("/usr/sbin/ioreg",["-p","IOUSB","-l","-w0"]) ?? ""
        v.firmware = property("QCARomePatchRAM-PatchVersionAfter",usb) ?? "—"
        var hci = registry(v.unified ? "QCA6174Bluetooth" : "QCARomeBluetoothFixup")
        if hci.isEmpty && !v.unified { hci = registry("QCARomeHCIFix") }
        v.events = property("EventsSeen",hci) ?? "—"
        v.timeouts = property("CommandTimeouts",hci) ?? "—"
        v.resets = property("USBResets",hci) ?? "—"
        v.exhausted = property("RecoveryExhausted",hci) == "Yes"
        v.update(Daemon.read())
        return v
    }
    var daemonRuns: Int?
    mutating func update(_ sample: Daemon) {
        running = sample.running
        daemon = sample.label
        daemonRuns = sample.runs
    }
    var report: String {
        """
        Driver \(driver) · unified \(unified) · firmware \(firmware)
        Loader \(state) · bluetoothd \(daemon) · launches \(daemonRuns.map(String.init) ?? "unknown")
        HCI events \(events) · command timeouts \(timeouts) · USB resets \(resets)
        Recovery exhausted \(exhausted)
        """
    }
}

struct Daemon {
    var running = false, signing = false
    var runs: Int?
    var label: String {
        guard runs != nil || running || signing else { return "Unavailable" }
        return running ? "Running" : signing ? "Signing failure" : "Not running"
    }
    static func read() -> Self { parse(output("/bin/launchctl", ["print","system/com.apple.bluetoothd"]) ?? "") }
    static func parse(_ text: String) -> Self {
        let lines = text.split(separator:"\n").map { $0.trimmingCharacters(in:.whitespaces) }
        func value(_ key: String) -> String? {
            let prefix = key + " = "
            return lines.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
        }
        return Self(running:value("state") == "running",
                    signing:value("last exit reason") == "OS_REASON_CODESIGNING",
                    runs:value("runs").flatMap(Int.init))
    }
}

struct Health {
    private var samples: [(Date,Int)] = []
    private var unavailable = 0
    mutating func check(_ d: Daemon, at now: Date) -> String? {
        samples.removeAll { now.timeIntervalSince($0.0) > 60 }
        if let n = d.runs {
            if n < (samples.last?.1 ?? 0) { samples.removeAll() }
            samples.append((now,n))
        }
        unavailable = d.running || d.runs == nil ? 0 : unavailable + 1
        if let first = samples.first, let last = samples.last, last.1-first.1 >= 2 {
            return "bluetoothd is restarting repeatedly"
        }
        if d.signing && !d.running { return "bluetoothd reported a signing failure" }
        return unavailable >= 2 ? "bluetoothd is not running" : nil
    }
}

struct Cycle: Codable, Identifiable {
    let id: Date
    let sleep: Int?, restore: Int?, power: Int?
    let result: String
    static func duration(_ ms: Int?) -> String {
        guard let ms else { return "—" }
        if ms < 60000 { return String(format:"%.2f s",Double(ms)/1000) }
        return "\(ms/60000)m \(ms/1000%60)s"
    }
    var summary: String {
        "\(id.formatted(date:.abbreviated,time:.standard)) · \(result) · sleep \(Self.duration(sleep)) · recovery \(Self.duration(restore)) · power \(Self.duration(power))"
    }
}

struct History: Codable {
    var count = 0
    var last: Date?
    var duration: Int?
    var wakeDuration: Int?
    var cycles: [Cycle] = []
    var current = "No sleep this session"
    private var began: Date?, wake: Date?, request: Date?
    private var sleepMS: Int?
    enum CodingKeys: CodingKey { case count, last, duration, wakeDuration, cycles }
    static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()
    mutating func add(_ line: String) {
        guard let r = line.range(of:" QCASleepHelper[") ?? line.range(of:" QCARomeSleepHelper["),
              let stamp = Self.parser.date(from:String(line[..<r.lowerBound].suffix(23))) else { return }
        if line.contains("LIVE delay=") { resetCycle() }
        else if line.contains("will-sleep") {
            resetCycle()
            began = stamp
            current = "Preparing for sleep"
        } else if line.contains("cancel pending=") {
            resetCycle()
            current = "Sleep cancelled"
        } else if line.contains("wake pending=") {
            sleepMS = began.flatMap { stamp >= $0 ? Int((stamp.timeIntervalSince($0)*1000).rounded()) : nil }
            began = nil
            request = nil
            wake = stamp
            current = "Recovering"
            if line.contains("pending=0") { finish(stamp,"No restore needed") }
        } else if line.contains("request-on") {
            request = stamp
        } else if line.contains("check Bluetooth manually") {
            finish(stamp,"Failed")
        } else if line.contains("already on,") {
            finish(stamp,"Already on")
        } else if line.contains("power-on confirmed"), let start = request, let w = wake,
                  stamp >= start, start >= w, stamp > (last ?? .distantPast) {
            count += 1
            last = stamp
            duration = Int((stamp.timeIntervalSince(start)*1000).rounded())
            wakeDuration = Int((stamp.timeIntervalSince(w)*1000).rounded())
            finish(stamp,"Restored")
        }
    }
    mutating func finish(_ stamp: Date, _ result: String) {
        if let w = wake, stamp >= w, stamp > (cycles.first?.id ?? .distantPast) {
            let ok = result == "Restored"
            cycles.insert(Cycle(id:stamp,sleep:sleepMS,restore:ok ? wakeDuration : nil,
                                power:ok ? duration : nil,result:result),at:0)
            cycles = Array(cycles.prefix(20))
        }
        current = result
        resetCycle()
    }
    mutating func resetCycle() { began = nil; wake = nil; request = nil; sleepMS = nil }
    var when: String { last?.formatted(date:.abbreviated,time:.standard) ?? "None recorded" }
    var elapsed: String { duration.map { "\($0) ms" } ?? "—" }
    var total: String { Cycle.duration(wakeDuration) }
    static func load(from url: URL) -> History {
        let defaults = UserDefaults.standard
        var history = defaults.data(forKey:"history030").flatMap { try? JSONDecoder().decode(Self.self,from:$0) } ?? Self()
        let cutoff = history.cycles.first?.id
        var parsed = Self()
        for file in [url.appendingPathExtension("old"),url] {
            guard let text = try? String(contentsOf:file,encoding:.utf8) else { continue }
            for line in text.split(separator:"\n") { parsed.add(String(line)) }
        }
        if cutoff == nil { history = parsed }
        else {
            let newer = parsed.cycles.filter { $0.id > cutoff! }
            history.cycles = Array((newer + history.cycles).prefix(20))
            history.count += newer.filter { $0.result == "Restored" }.count
            if let last = parsed.last, last > (history.last ?? .distantPast) {
                history.last = last; history.duration = parsed.duration; history.wakeDuration = parsed.wakeDuration
            }
        }
        struct Legacy: Decodable { let count:Int; let last:Date?; let duration:Int?; let wakeDuration:Int? }
        if let data = defaults.data(forKey:"history020"),
           let old = try? JSONDecoder().decode(Legacy.self,from:data) {
            history.count = max(history.count,old.count + history.cycles.filter { $0.result == "Restored" && $0.id > (old.last ?? .distantPast) }.count)
            if let last = old.last, last > (history.last ?? .distantPast) {
                history.last = last; history.duration = old.duration; history.wakeDuration = old.wakeDuration
            }
        }
        history.resetCycle()
        history.current = "No sleep this session"
        return history
    }
}
