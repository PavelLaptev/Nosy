import AppKit
import ServiceManagement

// MARK: - Readings

struct Usage {
    var used: Double
    var total: Double
    var percent: Int { total > 0 ? Int((used / total * 100).rounded()) : 0 }
}

final class SystemReader {
    private let host = mach_host_self()
    private var lastTicks: (busy: UInt64, total: UInt64)?

    /// CPU load since the previous call, across all cores (0-100). Nil on the first call.
    func cpuPercent() -> Int? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        let total = busy + UInt64(idle)
        defer { lastTicks = (busy, total) }
        // The kernel's counters are 32-bit and can wrap; skip that sample.
        guard let last = lastTicks, total > last.total, busy >= last.busy else { return nil }
        return Int((Double(busy - last.busy) / Double(total - last.total) * 100).rounded())
    }

    /// App + wired + compressed memory, like "Memory Used" in Activity Monitor.
    func memory() -> Usage? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = Double(stats.internal_page_count) - Double(stats.purgeable_count)
            + Double(stats.wire_count) + Double(stats.compressor_page_count)
        return Usage(used: pages * Double(getpagesize()),
                     total: Double(ProcessInfo.processInfo.physicalMemory))
    }

    /// Startup disk. Purgeable space counts as free, like in Finder.
    func disk() -> Usage? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ]), let total = values.volumeTotalCapacity,
            let free = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return Usage(used: Double(total) - Double(free), total: Double(total))
    }

    /// Memory per app, with an app's helper processes added together. Uses the same figure as
    /// Activity Monitor's Memory column. macOS only shares it for the user's own processes.
    func topMemory(_ limit: Int = 5) -> [(name: String, bytes: Double)] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 100)
        let found = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var totals: [String: Double] = [:]
        for pid in pids.prefix(max(Int(found), 0)) {
            var info = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            var buffer = [CChar](repeating: 0, count: 4096)
            guard result == 0, proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let parts = String(cString: buffer).split(separator: "/")
            // The outermost .app is the one the user knows, e.g. Safari rather than its helpers.
            let app = parts.first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
            guard var name = app ?? parts.last.map(String.init) else { continue }
            if name == "com.apple.WebKit.WebContent" { name = "Web pages (Safari and others)" }
            totals[name, default: 0] += Double(info.ri_phys_footprint)
        }
        return totals.sorted { $0.value > $1.value }.prefix(limit).map { (name: $0.key, bytes: $0.value) }
    }

    func topProcesses(_ limit: Int = 5) -> [(name: String, cpu: String)] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Aceo", "pcpu=,comm=", "-r"]
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").prefix(limit).compactMap {
            let parts = $0.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            return parts.count == 2 ? (parts[1].trimmingCharacters(in: .whitespaces), String(parts[0])) : nil
        }
    }
}

func formatBytes(_ bytes: Double, _ style: ByteCountFormatter.CountStyle) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: style)
}

// MARK: - Menu bar

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Metric: String, CaseIterable {
        case cpu = "CPU", memory = "Memory", disk = "Disk"
        var symbol: String {
            switch self {
            case .cpu: return "cpu"
            case .memory: return "memorychip"
            case .disk: return "internaldrive"
            }
        }
        var short: String {
            switch self {
            case .cpu: return "CPU"
            case .memory: return "MEM"
            case .disk: return "SSD"
            }
        }
        var warnAt: Int { self == .cpu ? 85 : 90 }
        var isShown: Bool {
            get { UserDefaults.standard.object(forKey: "show\(rawValue)") as? Bool ?? true }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "show\(rawValue)") }
        }
    }

    private enum Layout: String, CaseIterable {
        case icons = "Icons and Numbers", labels = "Text Labels", stacked = "Stacked", bars = "Bars"
        static var current: Layout {
            get { UserDefaults.standard.string(forKey: "layout").flatMap(Layout.init) ?? .icons }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: "layout") }
        }
    }

    private let reader = SystemReader()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var detailItems: [Metric: NSMenuItem] = [:]
    private var cpu: Int?
    private var memory: Usage?
    private var disk: Usage?
    private var lastDiskCheck = Date.distantPast
    private var shownState = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        importOldSettings()
        menu.delegate = self
        statusItem.menu = menu
        refresh()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common) // .common keeps it updating while the menu is open
    }

    /// The app used to be called TrayStats; keep the choices made there.
    private func importOldSettings() {
        guard let old = UserDefaults(suiteName: "local.traystats") else { return }
        for key in ["layout"] + Metric.allCases.map({ "show\($0.rawValue)" })
        where UserDefaults.standard.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { UserDefaults.standard.set(value, forKey: key) }
        }
    }

    private func refresh() {
        cpu = reader.cpuPercent() ?? cpu
        memory = reader.memory()
        // Asking macOS for free space is by far the slowest reading, and it changes slowly.
        if Date().timeIntervalSince(lastDiskCheck) >= 59 { refreshDisk() }
        updateTitle()
        for (metric, item) in detailItems { item.title = detail(metric) }
    }

    private func refreshDisk() {
        disk = reader.disk()
        lastDiskCheck = Date()
    }

    private func percent(_ metric: Metric) -> Int? {
        switch metric {
        case .cpu: return cpu
        case .memory: return memory?.percent
        case .disk: return disk?.percent
        }
    }

    private func detail(_ metric: Metric) -> String {
        let value = percent(metric).map { "\($0)%" } ?? "–"
        switch metric {
        case .cpu:
            return "CPU: \(value)"
        case .memory:
            guard let m = memory else { return "Memory: –" }
            return "Memory: \(value)  (\(formatBytes(m.used, .memory)) of \(formatBytes(m.total, .memory)))"
        case .disk:
            guard let d = disk else { return "Disk: –" }
            return "Disk: \(value)  (\(formatBytes(d.total - d.used, .file)) free of \(formatBytes(d.total, .file)))"
        }
    }

    private func valueText(_ metric: Metric) -> String { percent(metric).map { "\($0)%" } ?? "–" }

    private func isHigh(_ metric: Metric) -> Bool { (percent(metric) ?? 0) >= metric.warnAt }

    private func color(_ metric: Metric) -> NSColor { isHigh(metric) ? .systemRed : .labelColor }

    private func textTitle(_ metrics: [Metric], icons: Bool) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
        let lift: CGFloat = 0.5 // lines the digits up with the clock
        let title = NSMutableAttributedString()
        for metric in metrics {
            if title.length > 0 { title.append(NSAttributedString(string: "  ")) }
            let start = title.length
            if icons, let image = NSImage(systemSymbolName: metric.symbol, accessibilityDescription: metric.rawValue)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) {
                image.isTemplate = true
                let attachment = NSTextAttachment()
                attachment.image = image
                attachment.bounds = NSRect(x: 0, y: (font.capHeight - image.size.height) / 2,
                                           width: image.size.width, height: image.size.height)
                title.append(NSAttributedString(attachment: attachment))
            } else { title.append(NSAttributedString(string: metric.short)) }
            title.append(NSAttributedString(string: " " + valueText(metric)))
            title.addAttributes([.foregroundColor: color(metric), .font: font, .baselineOffset: lift],
                                range: NSRange(location: start, length: title.length - start))
        }
        return title
    }

    /// Small label above the number.
    private func stackedImage(_ metrics: [Metric]) -> NSImage {
        // Template images need solid black; macOS replaces it with the menu bar's color.
        let color = metrics.contains(where: isHigh) ? self.color : { _ in NSColor.black }
        let cells = metrics.map { metric in
            (label: NSAttributedString(string: metric.short, attributes: [
                .font: NSFont.systemFont(ofSize: 8, weight: .semibold), .foregroundColor: color(metric)]),
             value: NSAttributedString(string: valueText(metric), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: color(metric)]))
        }
        let width: CGFloat = 28, gap: CGFloat = 4 // fixed width, so the item doesn't jump around
        return image(metrics, width: CGFloat(cells.count) * (width + gap) - gap) {
            for (index, cell) in cells.enumerated() {
                let middle = CGFloat(index) * (width + gap) + width / 2
                cell.label.draw(at: NSPoint(x: middle - cell.label.size().width / 2, y: 12))
                cell.value.draw(at: NSPoint(x: middle - cell.value.size().width / 2, y: 0))
            }
        }
    }

    /// Icon with a small vertical gauge.
    private func barsImage(_ metrics: [Metric]) -> NSImage {
        // Template images need solid black; macOS replaces it with the menu bar's color.
        let color = metrics.contains(where: isHigh) ? self.color : { _ in NSColor.black }
        let cells = metrics.map { metric in
            (icon: NSImage(systemSymbolName: metric.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular)
                    .applying(.init(paletteColors: [color(metric)]))),
             color: color(metric), fraction: CGFloat(min(percent(metric) ?? 0, 100)) / 100)
        }
        let barWidth: CGFloat = 6, gap: CGFloat = 8
        let width = cells.reduce(-gap) { $0 + ($1.icon?.size.width ?? 0) + 3 + barWidth + gap }
        return image(metrics, width: width) {
            var x: CGFloat = 0
            for cell in cells {
                if let icon = cell.icon {
                    icon.draw(in: NSRect(x: x, y: (22 - icon.size.height) / 2, width: icon.size.width, height: icon.size.height))
                    x += icon.size.width
                }
                x += 3
                let track = NSBezierPath(roundedRect: NSRect(x: x, y: 4, width: barWidth, height: 14), xRadius: 2, yRadius: 2)
                cell.color.withAlphaComponent(0.3).setFill()
                track.fill()
                NSGraphicsContext.saveGraphicsState()
                track.addClip()
                cell.color.setFill()
                NSRect(x: x, y: 4, width: barWidth, height: 14 * cell.fraction).fill()
                NSGraphicsContext.restoreGraphicsState()
                x += barWidth + gap
            }
        }
    }

    private func image(_ metrics: [Metric], width: CGFloat, draw: @escaping () -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: max(width, 1), height: 22), flipped: false) { _ in draw(); return true }
        // macOS tints template images to suit the menu bar, but that would hide the red.
        image.isTemplate = !metrics.contains(where: isHigh)
        return image
    }

    private func updateTitle() {
        // Redraw only when something visible changed.
        let layout = Layout.current
        let shown = Metric.allCases.filter(\.isShown)
        let state = layout.rawValue + shown.map { ",\($0.rawValue) \(percent($0) ?? -1)" }.joined()
        guard state != shownState else { return }
        shownState = state

        switch layout {
        case .icons, .labels:
            statusItem.button?.image = nil
            statusItem.button?.attributedTitle = textTitle(shown, icons: layout == .icons)
        case .stacked, .bars:
            statusItem.button?.attributedTitle = NSAttributedString()
            statusItem.button?.image = layout == .stacked ? stackedImage(shown) : barsImage(shown)
        }
        statusItem.button?.setAccessibilityLabel(
            Metric.allCases.filter(\.isShown).map { "\($0.rawValue) \(percent($0) ?? 0)%" }.joined(separator: ", "))
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshDisk()
        updateTitle()
        menu.removeAllItems()
        detailItems.removeAll()
        for metric in Metric.allCases {
            let item = add(detail(metric), #selector(openActivityMonitor))
            item.image = NSImage(systemSymbolName: metric.symbol, accessibilityDescription: nil)
            detailItems[metric] = item
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Top CPU (100% = one core)"))
        for process in reader.topProcesses() {
            add("\(process.cpu)%  \(process.name)", #selector(openActivityMonitor))
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Top Memory (your apps)"))
        for app in reader.topMemory() {
            add("\(formatBytes(app.bytes, .memory))  \(app.name)", #selector(openActivityMonitor))
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Show in menu bar"))
        for metric in Metric.allCases {
            let item = add("\(metric.rawValue)", #selector(toggleMetric(_:)))
            item.representedObject = metric.rawValue
            item.state = metric.isShown ? .on : .off
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Layout"))
        for layout in Layout.allCases {
            let item = add(layout.rawValue, #selector(chooseLayout(_:)))
            item.representedObject = layout.rawValue
            item.state = layout == .current ? .on : .off
        }

        menu.addItem(.separator())
        add("Open Activity Monitor", #selector(openActivityMonitor))
        add("Launch at Login", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(withTitle: "Quit Nosy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    func menuDidClose(_ menu: NSMenu) {
        detailItems.removeAll() // nothing to update while the menu is closed
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleMetric(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let metric = Metric(rawValue: raw) else { return }
        // Keep at least one visible, otherwise there is nothing left to click.
        if metric.isShown && Metric.allCases.filter(\.isShown).count == 1 { return NSSound.beep() }
        metric.isShown.toggle()
        updateTitle()
    }

    @objc private func chooseLayout(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let layout = Layout(rawValue: raw) else { return }
        Layout.current = layout
        updateTitle()
    }

    @objc private func openActivityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }
}

// MARK: - Entry point

if CommandLine.arguments.contains("--print") { // one-shot readings, for checking the numbers
    let reader = SystemReader()
    _ = reader.cpuPercent()
    Thread.sleep(forTimeInterval: 1)
    print("cpu", reader.cpuPercent() ?? -1)
    if let m = reader.memory() { print("memory", m.percent, formatBytes(m.used, .memory), formatBytes(m.total, .memory)) }
    if let d = reader.disk() { print("disk", d.percent, formatBytes(d.total - d.used, .file), "free of", formatBytes(d.total, .file)) }
    for p in reader.topProcesses() { print(p.cpu, p.name) }
    for a in reader.topMemory() { print(formatBytes(a.bytes, .memory), a.name) }
} else {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory) // no Dock icon
    NSApplication.shared.run()
}
