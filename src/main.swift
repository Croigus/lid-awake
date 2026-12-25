import Cocoa
import ServiceManagement

// MARK: - Shell helpers

@discardableResult
func run(_ path: String, _ args: [String]) -> (status: Int32, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = Pipe()
    do { try p.run() } catch { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
}

// MARK: - Power state

enum Power {
    /// True when macOS will NOT sleep on lid close.
    static func sleepDisabled() -> Bool {
        let out = run("/usr/bin/pmset", ["-g"]).out
        for line in out.split(separator: "\n") {
            let l = line.lowercased().trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("sleepdisabled") { return l.hasSuffix("1") }
        }
        return false
    }

    /// (percent, isDischarging). percent is nil when there's no battery.
    static func battery() -> (percent: Int?, discharging: Bool) {
        let out = run("/usr/bin/pmset", ["-g", "batt"]).out
        guard let range = out.range(of: #"(\d+)%"#, options: .regularExpression) else {
            return (nil, false)
        }
        let pct = Int(out[range].dropLast())
        return (pct, out.contains("discharging"))
    }

    /// Applies the setting. Uses passwordless sudo when available, otherwise
    /// falls back to the standard macOS admin authentication dialog.
    static func setSleepDisabled(_ on: Bool) -> Bool {
        let val = on ? "1" : "0"
        if run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", val]).status == 0 {
            return true
        }
        let script = "do shell script \"/usr/bin/pmset -a disablesleep \(val)\" with administrator privileges"
        return run("/usr/bin/osascript", ["-e", script]).status == 0
    }

    /// Whether we can change the setting without showing an auth dialog.
    /// `sudo -n -l <cmd>` asks "am I allowed to run exactly this?" without
    /// running it and without prompting. False unless a passwordless sudo rule
    /// for this exact pmset command has been installed.
    static var canToggleSilently: Bool {
        run("/usr/bin/sudo",
            ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "0"]).status == 0
    }
}

// MARK: - Preferences

enum Prefs {
    private static let d = UserDefaults.standard
    static var autoSleepEnabled: Bool {
        get { d.object(forKey: "autoSleep") as? Bool ?? true }
        set { d.set(newValue, forKey: "autoSleep") }
    }
    static let autoSleepThreshold = 15
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var busy = false

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    // MARK: UI

    private func refresh() {
        let on = Power.sleepDisabled()
        guard let button = statusItem.button else { return }
        let name = on ? "cup.and.saucer.fill" : "cup.and.saucer"
        if let img = NSImage(systemSymbolName: name, accessibilityDescription: "LidAwake") {
            img.isTemplate = true
            button.image = img
            button.title = ""
        } else {
            button.image = nil
            button.title = on ? "AWAKE" : "sleep"
        }
        button.appearsDisabled = !on
        let bat = Power.battery()
        var tip = on
            ? "Lid stays awake — closing the lid will NOT sleep this Mac."
            : "Normal — closing the lid sleeps this Mac."
        if let p = bat.percent { tip += "\nBattery \(p)%\(bat.discharging ? " (discharging)" : "")" }
        tip += "\nClick to toggle · right-click for options"
        button.toolTip = tip
    }

    private func tick() {
        // Safety net: if the battery is nearly gone, let the Mac sleep so it
        // suspends cleanly instead of dying outright. Only acts when it can do
        // so without interrupting the user with an auth dialog.
        if Prefs.autoSleepEnabled, Power.sleepDisabled() {
            let bat = Power.battery()
            if let p = bat.percent, bat.discharging, p <= Prefs.autoSleepThreshold,
               Power.canToggleSilently {
                _ = Power.setSleepDisabled(false)
            }
        }
        refresh()
    }

    // MARK: Actions

    @objc private func clicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        let isRight = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
        if isRight {
            showMenu()
        } else {
            toggle()
        }
    }

    @objc private func toggle() {
        guard !busy else { return }
        busy = true
        let target = !Power.sleepDisabled()
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Power.setSleepDisabled(target)
            DispatchQueue.main.async {
                self.busy = false
                self.refresh()
                if !ok { NSSound.beep() }
            }
        }
    }

    private func showMenu() {
        let on = Power.sleepDisabled()
        let menu = NSMenu()

        let header = NSMenuItem(
            title: on ? "Lid closed → stays awake" : "Lid closed → sleeps (normal)",
            action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let bat = Power.battery()
        if let p = bat.percent {
            let b = NSMenuItem(
                title: "Battery \(p)%\(bat.discharging ? " · discharging" : " · charging")",
                action: nil, keyEquivalent: "")
            b.isEnabled = false
            menu.addItem(b)
        }

        menu.addItem(.separator())
        menu.addItem(withTitle: on ? "Turn off (sleep normally)" : "Turn on (stay awake)",
                     action: #selector(toggle), keyEquivalent: "").target = self

        menu.addItem(.separator())
        // The low-battery safety net can only fire if it can toggle without an
        // auth dialog — nobody can answer a password prompt with the lid shut.
        // Without that, show the item as unavailable rather than pretending.
        let silent = Power.canToggleSilently
        let auto = NSMenuItem(
            title: silent
                ? "Auto-sleep below \(Prefs.autoSleepThreshold)% battery"
                : "Auto-sleep below \(Prefs.autoSleepThreshold)% battery (needs passwordless sudo)",
            action: silent ? #selector(toggleAutoSleep) : nil, keyEquivalent: "")
        auto.state = (silent && Prefs.autoSleepEnabled) ? .on : .off
        auto.isEnabled = silent
        auto.target = self
        menu.addItem(auto)

        let login = NSMenuItem(title: "Open at login", action: #selector(toggleLogin),
                               keyEquivalent: "")
        login.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        login.target = self
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit LidAwake", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q")

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func toggleAutoSleep() { Prefs.autoSleepEnabled.toggle() }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSSound.beep()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
