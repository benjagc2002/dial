import AppKit
import EventKit
import Foundation
import IOKit.ps

/// Something that produces one face's data on a schedule.
protocol FaceProvider: AnyObject, Sendable {
    var id: String { get }
    /// Seconds until the next sample is due (may depend on state, e.g. a running timer).
    func interval() -> TimeInterval
    func sample() async -> FaceData
    /// The user released ⌥ on this face with a new value.
    func commit(adjust value: Double) async
    /// Something in the face's own card was touched. Returns the face to show right away, if the provider knows it.
    func act(_ action: String, value: String?) async -> FaceData?
}

extension FaceProvider {
    func commit(adjust value: Double) async {}
    func act(_ action: String, value: String?) async -> FaceData? { nil }
}

private func entry(_ id: String) -> FaceCatalog.Entry { FaceCatalog.entry(id)! }

// MARK: - Focus timer

final class FocusProvider: FaceProvider, @unchecked Sendable {
    let id = "focus"
    private let lock = NSLock()
    private var end: Date?
    private var total: TimeInterval = 0
    private var finished = false
    private var minutes: Double
    private let settings: DialSettings

    init(settings: DialSettings = DialSettings()) {
        self.settings = settings
        minutes = settings.focusMinutes
    }

    func interval() -> TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return end != nil ? 1 : 5
    }

    func start(minutes m: Double) {
        lock.lock()
        minutes = m
        total = m * 60
        end = Date().addingTimeInterval(total)
        finished = false
        lock.unlock()
        settings.focusMinutes = m
    }

    func stop() {
        lock.lock(); end = nil; finished = false; lock.unlock()
    }

    var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return end != nil && !finished }
    var lastMinutes: Double { lock.lock(); defer { lock.unlock() }; return minutes }

    func commit(adjust value: Double) async { start(minutes: value) }

    func sample() async -> FaceData {
        let e = entry(id)
        let now = Date()
        let (endDate, isDone, tot, mins, justFinished) = lock.withLock { () -> (Date?, Bool, TimeInterval, Double, Bool) in
            var just = false
            if let end, now >= end, !finished { finished = true; just = true }
            return (end, finished, total, minutes, just)
        }
        if justFinished { NSSound(named: "Glass")?.play() }

        let adjust = BuiltinMath.focusAdjust(minutes: mins)
        var face = FaceData(id: id, name: e.name, icon: e.icon, colorHex: e.colorHex, value: "", adjust: adjust)
        face.adjustHint = "release ⌥ to start"
        if let endDate, !isDone {
            let left = BuiltinMath.remaining(until: endDate, now: now)
            face.value = Fmt.clock(left)
            face.ring = tot > 0 ? left / tot : nil
            face.caption = "Focus · \(Int(tot / 60)) min"
            face.action = .dial("focus/stop"); face.actionLabel = "Stop timer"
            face.headline = "Focus session"
            face.subheadline = "\(Fmt.countdown(left)) left"
            face.detail = [DetailRow(label: "Started with", value: Fmt.minutes(Int(tot / 60))),
                           DetailRow(label: "Ends at", value: Self.time(endDate))]
        } else if isDone {
            face.value = "Done"
            face.ring = 1
            face.alert = true
            face.caption = "Focus · finished"
            face.action = .dial("focus/stop"); face.actionLabel = "Dismiss"
            face.headline = "Time’s up"
            face.subheadline = "\(Int(tot / 60)) min of focus"
        } else {
            face.value = Fmt.clock(mins * 60)
            face.ring = 0
            face.caption = "Focus · ⌥ to set"
            face.action = .dial("focus/start"); face.actionLabel = "Start \(Int(mins)) min"
            face.headline = "Focus timer"
            face.subheadline = "Pick a length, or hold ⌥ and scroll"
        }
        return face
    }

    private static func time(_ d: Date) -> String {
        d.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Meeting (EventKit)

final class MeetingProvider: FaceProvider, @unchecked Sendable {
    let id = "meeting"
    private let store = EKEventStore()
    func interval() -> TimeInterval { 30 }

    func sample() async -> FaceData {
        let e = entry(id)
        var face = FaceData.unavailable(id: id, name: e.name, icon: e.icon, colorHex: e.colorHex)
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined:
            // Asked once, the first time the face is used.
            _ = try? await store.requestFullAccessToEvents()
            guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return denied(face) }
        case .fullAccess:
            break
        default:
            return denied(face)
        }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(86_400), calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
        guard let next = events.first else {
            face.value = "Free"
            face.caption = "No more events today"
            face.error = nil
            face.action = FaceAction.parse("cmd:open -a Calendar"); face.actionLabel = "Open Calendar"
            return face
        }
        let until = next.startDate.timeIntervalSince(now)
        let join = BuiltinMath.joinURL(in: [next.location, next.url?.absoluteString, next.notes])
        face.value = until <= 0 ? "now" : Fmt.countdownShort(until)
        face.ring = until <= 0 ? 1 : BuiltinMath.meetingRing(secondsUntil: until)
        face.caption = "Meeting"
        face.alert = until <= 300
        face.error = nil
        face.headline = next.title ?? "Event"
        let service = join.flatMap(BuiltinMath.serviceName(forJoinURL:))
        face.subheadline = [until <= 0 ? "now" : "in \(Fmt.countdown(until))", service].compactMap { $0 }.joined(separator: " · ")
        if events.count > 1 {
            let after = events[1]
            face.detail.append(DetailRow(label: "After", value: "\(Self.time(after.startDate)) \(after.title ?? "")"))
        }
        face.detail.append(DetailRow(label: "Free", value: "from \(Self.time(next.endDate))"))
        if let join { face.action = .url(join); face.actionLabel = "Join" }
        else { face.action = FaceAction.parse("cmd:open -a Calendar"); face.actionLabel = "Open Calendar" }
        return face
    }

    private func denied(_ base: FaceData) -> FaceData {
        var f = base
        f.error = "Calendar access is off. Allow it in System Settings › Privacy & Security › Calendars."
        f.action = FaceAction.parse("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        f.actionLabel = "Open Settings"
        return f
    }

    private static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
}

// MARK: - Battery

final class BatteryProvider: FaceProvider, @unchecked Sendable {
    let id = "battery"
    func interval() -> TimeInterval { 30 }

    func sample() async -> FaceData {
        let e = entry(id)
        var face = FaceData.unavailable(id: id, name: e.name, icon: e.icon, colorHex: e.colorHex)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return face }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let percent = Int((Double(cur) / Double(max) * 100).rounded())
            let charging = (d[kIOPSIsChargingKey] as? Bool) == true
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let low = BuiltinMath.batteryIsLow(percent: percent, charging: charging || onAC)
            let remaining = (d[kIOPSTimeToEmptyKey] as? Int).flatMap { BuiltinMath.batteryTime(minutes: $0) }
            let toFull = (d[kIOPSTimeToFullChargeKey] as? Int).flatMap { BuiltinMath.batteryTime(minutes: $0) }

            face.value = "\(percent)%"
            face.ring = Double(percent) / 100
            face.alert = low
            face.colorHex = low ? FaceColors.alert : e.colorHex
            face.icon = charging ? "battery.100percent.bolt" : Self.symbol(percent)
            face.caption = charging ? "Charging" : (onAC ? "On power" : (remaining.map { "Battery · \($0)" } ?? "Battery"))
            face.detail = [DetailRow(label: "Source", value: onAC ? "Power adapter" : "Battery")]
            if charging, let toFull { face.detail.append(DetailRow(label: "Full in", value: toFull)) }
            if !onAC, let remaining { face.detail.append(DetailRow(label: "Time left", value: remaining)) }
            face.action = FaceAction.parse("x-apple.systempreferences:com.apple.Battery-Settings.extension")
            face.actionLabel = "Battery settings"
            face.subheadline = low ? "Running low" : nil
            return face
        }
        face.caption = "No battery"
        return face
    }

    private static func symbol(_ p: Int) -> String {
        switch p {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

// MARK: - CPU

final class CPUProvider: FaceProvider, @unchecked Sendable {
    let id = "cpu"
    private let lock = NSLock()
    private var previous: (busy: UInt64, total: UInt64)?
    func interval() -> TimeInterval { 3 }

    private static func ticks() -> (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return (UInt64(load.cpu_ticks.0), UInt64(load.cpu_ticks.1), UInt64(load.cpu_ticks.2), UInt64(load.cpu_ticks.3))
    }

    func sample() async -> FaceData {
        let e = entry(id)
        var face = FaceData.unavailable(id: id, name: e.name, icon: e.icon, colorHex: e.colorHex)
        guard let t0 = Self.ticks() else { return face }
        let a = (busy: t0.user + t0.system + t0.nice, total: t0.user + t0.system + t0.nice + t0.idle)
        var base = lock.withLock { previous }
        if base == nil {   // first sample: measure over a short window
            try? await Task.sleep(nanoseconds: 300_000_000)
            base = a
            guard let t1 = Self.ticks() else { return face }
            let b = (busy: t1.user + t1.system + t1.nice, total: t1.user + t1.system + t1.nice + t1.idle)
            return finish(face, from: base!, to: b)
        }
        return finish(face, from: base!, to: a)
    }

    private func finish(_ face: FaceData, from a: (busy: UInt64, total: UInt64), to b: (busy: UInt64, total: UInt64)) -> FaceData {
        lock.lock(); previous = b; lock.unlock()
        let load = BuiltinMath.cpuLoad(busyDelta: b.busy &- a.busy, totalDelta: b.total &- a.total)
        var f = face
        f.value = Fmt.percent(load * 100)
        f.ring = load
        f.caption = "CPU load"
        f.alert = load > 0.9
        f.detail = [DetailRow(label: "Cores", value: "\(ProcessInfo.processInfo.activeProcessorCount)")]
        f.action = FaceAction.parse("cmd:open -a 'Activity Monitor'"); f.actionLabel = "Activity Monitor"
        return f
    }
}

// MARK: - Memory

final class MemoryProvider: FaceProvider, @unchecked Sendable {
    let id = "memory"
    func interval() -> TimeInterval { 10 }

    func sample() async -> FaceData {
        let e = entry(id)
        var face = FaceData.unavailable(id: id, name: e.name, icon: e.icon, colorHex: e.colorHex)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return face }
        let page = UInt64(sysconf(_SC_PAGESIZE))
        let total = ProcessInfo.processInfo.physicalMemory
        let used = (UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        let pressure = BuiltinMath.memoryPressure(active: UInt64(stats.active_count) * page, wired: UInt64(stats.wire_count) * page,
                                                  compressed: UInt64(stats.compressor_page_count) * page, total: total)
        face.value = Fmt.percent(pressure * 100)
        face.ring = pressure
        face.caption = "Memory in use"
        face.alert = pressure > 0.9
        face.detail = [DetailRow(label: "In use", value: Fmt.bytes(Int64(used))),
                       DetailRow(label: "Compressed", value: Fmt.bytes(Int64(UInt64(stats.compressor_page_count) * page))),
                       DetailRow(label: "Installed", value: Fmt.bytes(Int64(total)))]
        face.action = FaceAction.parse("cmd:open -a 'Activity Monitor'"); face.actionLabel = "Activity Monitor"
        return face
    }
}

// MARK: - Disk

final class DiskProvider: FaceProvider, @unchecked Sendable {
    let id = "disk"
    func interval() -> TimeInterval { 60 }

    func sample() async -> FaceData {
        let e = entry(id)
        var face = FaceData.unavailable(id: id, name: e.name, icon: e.icon, colorHex: e.colorHex)
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity, total > 0
        else { return face }
        let low = BuiltinMath.diskIsLow(free: free, total: Int64(total))
        face.value = Fmt.bytes(free)
        face.ring = Double(Int64(total) - free) / Double(total)
        face.caption = "Free on this Mac"
        face.alert = low
        face.colorHex = low ? FaceColors.alert : e.colorHex
        face.detail = [DetailRow(label: "Used", value: Fmt.bytes(Int64(total) - free)),
                       DetailRow(label: "Total", value: Fmt.bytes(Int64(total)))]
        face.action = FaceAction.parse("x-apple.systempreferences:com.apple.settings.Storage"); face.actionLabel = "Storage settings"
        face.subheadline = low ? "Less than 10 % free" : nil
        return face
    }
}
