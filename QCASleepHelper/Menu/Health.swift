import AppKit
import UserNotifications

extension Monitor {
    var displayStatus: String {
        if blocked { return "Bluetooth access denied" }
        if let issue { return issue }
        if !enabled { return "Recovery paused" }
        return status
    }
    var healthy: Bool {
        active && !blocked && issue == nil && !pending && snapshot.running && !snapshot.exhausted && status == "Monitoring sleep"
    }
    func setAlerts(_ value: Bool) {
        guard !preview else { return }
        if !value {
            alerts = false
            UserDefaults.standard.set(false,forKey:"failureAlerts")
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) { ok,_ in
            DispatchQueue.main.async {
                self.alerts = ok
                UserDefaults.standard.set(ok,forKey:"failureAlerts")
                self.notice = ok ? "Failure alerts enabled" : "Allow notifications in System Settings."
            }
        }
    }
    func warn(_ message: String) {
        guard !preview, !quitting else { return }
        notice = message
        record(message)
        guard alerts, Date().timeIntervalSince(lastAlert) > 300 else { return }
        lastAlert = Date()
        let content = UNMutableNotificationContent()
        content.title = "QCASleepHelper"
        content.body = message
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"qca-health",content:content,trigger:nil)) { error in
            if error != nil { DispatchQueue.main.async { self.notice = "Could not deliver the alert. Check notification settings." } }
        }
    }
    func beginMonitoring() {
        let tick = Timer.scheduledTimer(withTimeInterval:15,repeats:true) { [weak self] _ in self?.sample() }
        tick.tolerance = 3
        healthTimer = tick
        let center = NSWorkspace.shared.notificationCenter
        sleepObservers.append(center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main) { [weak self] _ in
            self?.sleeping = true
            self?.status = "Sleeping"
        })
        sleepObservers.append(center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in
            guard let self else { return }
            self.sleeping = false
            if self.status == "Sleeping" { self.status = self.pending ? "Recovering" : self.active ? "Monitoring sleep" : "Checking Bluetooth" }
            self.sample()
            self.refresh()
        })
        sample()
    }
    func sample() {
        guard !sampling, !sleeping, !quitting else { return }
        sampling = true
        DispatchQueue.global(qos:.utility).async {
            let d = Daemon.read()
            DispatchQueue.main.async {
                self.sampling = false
                guard !self.quitting, !self.sleeping else { return }
                self.snapshot.update(d)
                let problem = self.health.check(d,at:Date())
                if let problem, self.issue == nil { self.warn(problem) }
                if problem == nil && self.notice == self.issue { self.notice = "" }
                self.issue = problem
            }
        }
    }
    func armTimeout(_ task: Process) {
        timeout?.invalidate()
        timeout = Timer.scheduledTimer(withTimeInterval:20,repeats:false) { [weak self,weak task] _ in
            guard let self, let task, self.child === task, task.isRunning,
                  !self.active, !self.pending, self.enabled, !self.quitting, !self.blocked else { return }
            self.status = "Helper timed out"
            self.warn("Bluetooth initialization timed out. Retrying in one minute.")
            self.failures = 3
            task.terminate()
        }
    }
}
