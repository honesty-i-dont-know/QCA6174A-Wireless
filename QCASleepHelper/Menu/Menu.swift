import SwiftUI
import AppKit
import CoreBluetooth

let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/QCA6174Bluetooth/sleep-helper.log")
let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/QCASleepHelper")

final class Monitor: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published var radio = "Checking"

    @Published var status = "Starting"
    @Published var active = false

    @Published var blocked = false
    private var central: CBCentralManager!
    var child: Process?
    private var retry: Timer?
    var failures = 0
    var quitting = false
    private var stream = Data()
    private var log: FileHandle?
    private var checking = false
    private var observer: NSObjectProtocol?

    @Published var issue: String?
    @Published var alerts = UserDefaults.standard.bool(forKey:"failureAlerts")
    @Published var hidden = UserDefaults.standard.bool(forKey:"hideMenuIcon")
    var health = Health()
    var lastAlert = Date.distantPast
    var healthTimer: Timer?, timeout: Timer?
    var sampling = false, sleeping = false
    var sleepObservers: [NSObjectProtocol] = []
    var changeVisibility: ((Bool) -> Void)?
    func setHidden(_ value: Bool) {
        guard !preview else { return }
        hidden = value
        UserDefaults.standard.set(value,forKey:"hideMenuIcon")
        changeVisibility?(value)
    }

    override init() {
        super.init()
        history = History.load(from:logURL)
        let defaults = UserDefaults.standard
        defaults.register(defaults:["recoveryEnabled":true,"restoreDelay":1])
        enabled = defaults.bool(forKey:"recoveryEnabled")
        delay = min(30,max(1,defaults.integer(forKey:"restoreDelay")))
        if preview { status = "Read-only preview"; return }
        if NSRunningApplication.runningApplications(withBundleIdentifier:job).contains(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) {
            status = "Another copy is running"
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(at:logURL.deletingLastPathComponent(),withIntermediateDirectories:true)
        if let size = (try? fm.attributesOfItem(atPath: logURL.path)[.size]) as? NSNumber, size.intValue > 512000 {
            let old = logURL.appendingPathExtension("old")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: logURL, to: old)
        }
        if !fm.fileExists(atPath: logURL.path) {
            fm.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        log = try? FileHandle(forWritingTo: logURL)
        _ = try? log?.seekToEnd()
        record("Menu started, delay \(delay) seconds")
        observer = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stop()
        }
        refresh()
        beginMonitoring()
        status = "Checking Bluetooth access"
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func record(_ message: String) {
        try? log?.write(contentsOf: Data("\(Date())  \(message)\n".utf8))
    }

    func centralManagerDidUpdateState(_ manager: CBCentralManager) {
        blocked = manager.state == .unauthorized
        switch manager.state {
        case .poweredOn: radio = "On"
        case .poweredOff: radio = "Off"
        case .unauthorized: radio = "Access denied"
        case .unsupported: radio = "Unavailable"
        case .resetting: radio = "Resetting"
        default: radio = "Checking"
        }
        record("Bluetooth \(radio)")
        if blocked {
            status = "Allow Bluetooth access"
            active = false
            retry?.invalidate()
            if child?.isRunning == true { child?.terminate() }
        } else if manager.state == .poweredOn || manager.state == .poweredOff {
            start()
        }
    }

    @Published var snapshot = Snapshot()
    @Published var login: Bool?
    @Published var pending = false
    @Published var notice = ""
    @Published var history = History()
    @Published var enabled = true
    @Published var delay = 1
    private var timer: Timer?
    private var relaunch = false
    let preview = ProcessInfo.processInfo.arguments.contains("--inspect")

    func show() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats:true) { [weak self] _ in self?.refresh() }
    }
    func hide() { timer?.invalidate(); timer = nil }
    func refresh() {
        guard !checking else { return }
        checking = true
        DispatchQueue.global(qos:.utility).async {
            let s = Snapshot.read(), on = agentEnabled()
            DispatchQueue.main.async {
                self.snapshot = s
                self.login = on
                self.checking = false
            }
        }
    }

    func setLogin(_ value: Bool) {
        guard !preview, login != nil else { return }
        let result = output("/bin/launchctl",[value ? "enable" : "disable",domain+"/"+job])
        login = agentEnabled()
        notice = result != nil && login == value ? "Login preference saved" : "Could not update login preference"
    }

    func configure(_ on: Bool, seconds: Int) {
        guard !preview, !pending, (1...30).contains(seconds) else { return }
        enabled = on
        delay = seconds
        UserDefaults.standard.set(on, forKey:"recoveryEnabled")
        UserDefaults.standard.set(seconds, forKey:"restoreDelay")
        retry?.invalidate()
        active = false
        status = on ? "Starting helper" : "Recovery paused"
        relaunch = on
        if let child, child.isRunning { child.terminate() }
        else if on { start() }
    }

    func exportReport() {
        let report = """
        QCASleepHelper · Menu 0.3.1
        \(Date()) · \(ProcessInfo.processInfo.operatingSystemVersionString)
        Bluetooth \(radio) · \(status)
        \(snapshot.report)
        Automatic recovery \(enabled) · delay \(delay) s
        Login \(login.map { $0 ? "on" : "off" } ?? "unknown")
        Current session · \(history.current)
        Daemon warning · \(issue ?? "None")
        Historical confirmed restores \(history.count) · last \(history.when)
        Last successful wake to confirmation \(history.total) · request to confirmation \(history.elapsed)
        Recent cycles
        \(history.cycles.map(\.summary).joined(separator:"\n"))
        """
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "QCA6174-diagnostics.txt"
        NSApp.activate(ignoringOtherApps:true)
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do { try report.write(to:url,atomically:true,encoding:.utf8); self.notice = "Report saved" }
            catch { self.notice = "Could not save report" }
        }
    }

    func start() {
        guard !preview, !quitting, !blocked, child == nil else { return }
        guard enabled else { status = "Recovery paused"; return }
        relaunch = false
        history.resetCycle()
        retry?.invalidate()
        status = "Starting helper"
        stream.removeAll()
        let p = Process(), pipe = Pipe()
        p.executableURL = helper
        p.arguments = ["--run", "--delay", String(delay)]
        p.standardOutput = pipe
        p.standardError = pipe
        let reader = pipe.fileHandleForReading
        reader.readabilityHandler = { [weak self, weak p] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async {
                guard let self, let p, self.child === p else { return }
                self.consume(data)
            }
        }
        p.terminationHandler = { [weak self] task in
            reader.readabilityHandler = nil
            DispatchQueue.main.async {
                guard let self, self.child === task else { return }
                self.timeout?.invalidate()
                if self.pending && !self.quitting { self.warn("The helper stopped during recovery. Check Bluetooth.") }
                self.child = nil
                self.active = false
                self.record("Helper exited \(task.terminationStatus)")
                self.pending = false
                if self.relaunch { self.start() } else { self.scheduleRetry() }
            }
        }
        child = p
        do { try p.run(); armTimeout(p) } catch {
            reader.readabilityHandler = nil
            child = nil
            record(error.localizedDescription)
            scheduleRetry()
        }
    }

    func scheduleRetry() {
        guard enabled, !quitting, !blocked else { return }
        failures += 1
        status = "Waiting for helper"
        if failures == 3 { warn("The Bluetooth helper could not stay running. Retrying in one minute.") }
        refresh()
        retry = Timer.scheduledTimer(withTimeInterval: failures < 4 ? 5 : 60, repeats: false) { [weak self] _ in self?.start() }
    }

    func consume(_ data: Data) {
        stream.append(data)
        while let end = stream.firstIndex(of: 10) {
            let line = String(decoding: stream[..<end], as: UTF8.self)
            stream.removeSubrange(...end)
            record(line)
            let previous = history.cycles.first?.id
            history.add(line)
            if history.cycles.first?.id != previous, let data = try? JSONEncoder().encode(history) {
                UserDefaults.standard.set(data, forKey:"history030")
            }
            if line.contains("LIVE delay=") {
                status = "Monitoring sleep"
                timeout?.invalidate()
                active = true
                failures = 0
            } else if line.contains("action=request-off") { status = "Preparing for sleep"; pending = true }
            else if line.contains("pending=1") { status = "Waiting for controller"; pending = true }
            else if line.contains("settling ") { status = "Restoring after \(delay) s" }
            else if line.contains("request-on") { status = "Turning Bluetooth on" }
            else if line.contains("power-on confirmed") || line.contains("already on,") || line.contains("pending=0") {
                status = "Monitoring sleep"; pending = false; refresh()
            } else if line.contains("check Bluetooth manually") {
                status = "Recovery failed"; pending = false; warn("Bluetooth did not confirm power on. Check Bluetooth settings.")
            }
        }
    }

    func stop() {
        quitting = true
        timeout?.invalidate()
        healthTimer?.invalidate()
        for token in sleepObservers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        retry?.invalidate()
        if child?.isRunning == true { child?.terminate() }
        record("Menu stopped")
    }
}

