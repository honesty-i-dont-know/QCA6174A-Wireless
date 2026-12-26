import SwiftUI
import AppKit

// A Q-shaped radio ring with a Bluetooth rune, drawn as a template at menu-bar scale.
let radioMark: NSImage = {
    let image = NSImage(size: NSSize(width:21,height:20), flipped:false) { _ in
        NSColor.black.setStroke()
        let p = NSBezierPath()
        p.lineWidth = 1.55
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.appendOval(in:NSRect(x:1.5,y:1.75,width:16.5,height:16.5))
        p.move(to:NSPoint(x:15.5,y:4.1))
        p.line(to:NSPoint(x:19,y:1.3))
        p.move(to:NSPoint(x:6.6,y:7))
        for pt in [(12.7,12.6),(9.5,15.4),(9.5,4.6),(12.7,7.4),(6.6,13.0)] {
            p.line(to:NSPoint(x:pt.0,y:pt.1))
        }
        p.stroke()
        return true
    }
    image.isTemplate = true
    return image
}()

struct Panel: View {
    @ObservedObject var model: Monitor
    @State private var tab = 0
    private var s: Snapshot { model.snapshot }
    private var h: History { model.history }
    private var accent: Color { model.issue != nil || model.blocked || s.exhausted ? .orange : .blue }
    private func metric(_ label: String, _ value: String, warning: Bool = false) -> some View {
        VStack(spacing:3) {
            Text(value).font(.system(size:21,weight:.semibold,design:.rounded))
                .monospacedDigit().foregroundStyle(warning ? Color.orange : Color.primary)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity)
    }

    var header: some View {
        HStack(spacing:11) {
            Image(nsImage:radioMark).resizable().scaledToFit().frame(width:25,height:25)
                .foregroundStyle(accent).padding(10)
                .glassEffect(.regular.tint(accent.opacity(0.18)),in:.circle)
            VStack(alignment:.leading,spacing:3) {
                Text("QCASleepHelper").font(.headline)
                HStack(spacing:5) {
                    Circle().fill(model.healthy ? Color.green : Color.orange).frame(width:7,height:7)
                    Text(model.displayStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(model.radio).font(.callout.weight(.medium)).foregroundStyle(accent)
        }
    }

    var health: some View {
        VStack(spacing:9) {
            HStack {
                Label(s.state, systemImage:"cpu")
                Spacer()
                Text(s.unified ? "Unified \(s.driver)" : "Loader \(s.driver)")
                Text("·").foregroundStyle(.tertiary)
                Text("FW \(s.firmware)")
            }.font(.callout)
            Divider()
            HStack(spacing:0) {
                metric("HCI events",s.events)
                metric("Timeouts",s.timeouts)
                metric("USB resets",s.resets,warning:(Int(s.resets) ?? 0)>0)
            }.padding(.vertical,3)
            Divider()
            HStack {
                Text("bluetoothd · "+(s.daemonRuns.map { "\($0) launches" } ?? "—")).foregroundStyle(.secondary)
                Spacer()
                Label(s.daemon,systemImage:s.running ? "checkmark.circle.fill" : "exclamationmark.triangle")
                    .foregroundStyle(s.running ? Color.green : Color.orange)
            }.font(.callout)
            if s.exhausted { Text("Watchdog recovery exhausted").foregroundStyle(.orange) }
        }.padding(14).glassEffect(.regular,in:.rect(cornerRadius:20))
    }

    var recovery: some View {
        VStack(alignment:.leading,spacing:9) {
            Toggle("Automatic sleep recovery",isOn:Binding(get:{ model.enabled },set:{ model.configure($0,seconds:model.delay) }))
                .disabled(model.pending)
            Stepper(value:Binding(get:{model.delay},set:{model.configure(model.enabled,seconds:$0)}), in:1...30) {
                HStack { Text("Wake delay"); Spacer(); Text("\(model.delay) s").monospacedDigit() }
            }.disabled(model.pending || !model.enabled)
            Divider()
            LabeledContent("This session",value:h.current)
            LabeledContent("Last success",value:h.when)
        }.font(.callout).padding(14).glassEffect(.regular,in:.rect(cornerRadius:20))
    }

    var historyView: some View {
        VStack(alignment:.leading,spacing:10) {
            LabeledContent("Confirmed restores",value:String(h.count)).font(.headline)
            Text("Latest successful restore · "+h.when).font(.caption).foregroundStyle(.secondary)
            HStack {
                metric("Wake to confirmation",h.total)
                metric("Power-on time",h.elapsed)
            }
            Divider()
            if h.cycles.isEmpty { Text("No recent cycles recorded.").foregroundStyle(.secondary) }
            ScrollView {
                LazyVStack(spacing:10) {
                    ForEach(h.cycles) { cycle in
                        VStack(alignment:.leading,spacing:5) {
                            HStack {
                                Text(cycle.id.formatted(date:.abbreviated,time:.standard))
                                Spacer()
                                Text(cycle.result).foregroundStyle(cycle.result == "Failed" ? Color.orange : Color.secondary)
                            }.font(.callout.weight(.medium))
                            Text("Sleep "+Cycle.duration(cycle.sleep)+" · Recovery "+Cycle.duration(cycle.restore))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Divider()
                    }
                }
            }.frame(height:230)
        }.padding(14).glassEffect(.regular,in:.rect(cornerRadius:20))
    }

    var preferences: some View {
        VStack(alignment:.leading,spacing:14) {
            Toggle("Notify me about failures",isOn:Binding(get:{model.alerts},set:model.setAlerts))
            Toggle("Show menu bar icon",isOn:Binding(get:{!model.hidden},set:{model.setHidden(!$0)}))
            Text("Open QCASleepHelper again in Finder to bring back the icon. Recovery continues while hidden.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Toggle("Start at login",isOn:Binding(get:{model.login == true}, set:model.setLogin))
                .disabled(model.login == nil)
                .help("Uses the installed user LaunchAgent. Changes apply at next login.")
            if model.login == nil {
                Text("Login control requires the installed app and LaunchAgent.").font(.caption).foregroundStyle(.secondary)
            }
            if model.blocked {
                Button("Bluetooth Privacy Settings…") {
                    NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
                }
            }
        }.padding(14).glassEffect(.regular,in:.rect(cornerRadius:20))
    }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            header
            Picker("Section",selection:$tab) {
                Text("Status").tag(0)
                Text("History").tag(1)
                Text("Settings").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            switch tab {
            case 1: historyView
            case 2: preferences
            default: health; recovery
            }
            if !model.notice.isEmpty { Text(model.notice).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button("Export…",systemImage:"square.and.arrow.up") { model.exportReport() }.buttonStyle(.glassProminent)
                Button("Logs") { NSWorkspace.shared.open(logURL) }.buttonStyle(.glass)
                Spacer()
                Text("0.3.1").font(.caption).foregroundStyle(.secondary)
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.glass).disabled(model.pending)
            }
        }.toggleStyle(.switch).controlSize(.small).padding(17).frame(width:388)
            .onAppear { model.show() }.onDisappear { model.hide() }
    }
}

@main
@MainActor final class MenuApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let panel = NSPopover()
    private var item: NSStatusItem?
    private var monitor: Monitor!
    static func main() {
        let app = NSApplication.shared
        let delegate = MenuApp()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor = Monitor()
        panel.behavior = .transient
        panel.delegate = self
        let controller = NSHostingController(rootView:Panel(model:monitor))
        controller.sizingOptions = [.preferredContentSize]
        panel.contentViewController = controller
        monitor.changeVisibility = { [weak self] hidden in self?.display(!hidden) }
        display(!monitor.hidden || monitor.preview)
    }
    func display(_ visible: Bool) {
        if !visible {
            panel.performClose(nil)
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
        } else if item == nil {
            item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
            item?.button?.image = radioMark
            item?.button?.toolTip = "QCASleepHelper"
            item?.button?.target = self
            item?.button?.action = #selector(togglePanel)
        }
    }
    @objc func togglePanel() {
        if panel.isShown { panel.performClose(nil) }
        else if let button = item?.button {
            panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
            focusPanel()
        }
    }
    // Wait for AppKit to attach the content window and finish tracking the
    // status item. Never activate a dismissed popover or steal a sheet's focus.
    private func focusPanel() {
        guard panel.isShown, let window = panel.contentViewController?.view.window,
              window.attachedSheet == nil else { return }
        if !NSApp.isActive { NSApp.activate() }
        if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
    }
    func popoverDidShow(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.focusPanel() }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        if panel.isShown, NSApp.keyWindow == nil {
            panel.contentViewController?.view.window?.makeKey()
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard monitor != nil else { return false }
        monitor.setHidden(false)
        if !panel.isShown { togglePanel() }
        return false
    }
}
