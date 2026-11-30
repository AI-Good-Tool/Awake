import CoreGraphics
import Combine
import Foundation

enum BuiltInDisplayMode: String {
    case standardDim, hardwareDisconnect
}

struct DimScreen {
    let id: CGDirectDisplayID
    let key: String
    let builtIn: Bool
    let physical: Bool
    let awake: Bool
    let active: Bool
    let main: Bool
    let mirrorSource: CGDirectDisplayID

    var desktop: CGDirectDisplayID { mirrorSource == kCGNullDirectDisplay ? id : mirrorSource }
}

struct DimDisplays {
    var screens: [DimScreen]
    var panel: DimScreen? { screens.first(where: \.builtIn) }
    var externals: [DimScreen] { screens.filter { !$0.builtIn && $0.physical } }
    var hasIndependentExternal: Bool {
        externals.contains { $0.awake && $0.active && $0.desktop == $0.id }
    }

    func isPanelVisible(_ key: String) -> Bool {
        guard let panel, panel.key == key, panel.awake else { return false }
        return screens.contains { $0.id == panel.desktop && $0.active && $0.awake }
    }

    func target(preferring key: String? = nil) -> DimScreen? {
        guard let panel, panel.awake else { return nil }
        let available = externals.filter { screen in
            let drawsDesktop = screens.contains { $0.id == screen.desktop && $0.active && $0.awake }
            return screen.awake && drawsDesktop && (screen.id == screen.desktop || screen.desktop == panel.desktop)
        }
        return available.first { $0.key == key }
            ?? available.first { $0.desktop == panel.desktop }
            ?? available.first(where: \.main)
            ?? available.first
    }
}

struct DimPlacement: Codable {
    let screen: String
    let x: Int32
    let y: Int32
    let mode: Int32?
}

struct DimSession: Codable {
    let ownerPID: pid_t
    let panel: String
    let external: String
    let brightness: Float?
    let gamma: DimGamma?
    // Empty when the two displays already shared a desktop.
    let layout: [DimPlacement]
    // Older standard-dim journals have no disconnectedPanel field.
    var disconnectedPanel: BuiltInPanelIdentity? = nil
}

protocol StandardDimHardware {
    var supportsHardwareDisconnect: Bool { get }
    func displays() throws -> DimDisplays
    func capture(panel: DimScreen, external: DimScreen, displays: DimDisplays, mode: BuiltInDisplayMode) throws -> DimSession
    func apply(_ session: DimSession) throws
    func restore(_ session: DimSession, includingLayout: Bool) throws
}

struct DimError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// The app holds the file lock for the whole dim session. A supervisor can take
/// it after a crash, but cannot restore over a newer process's active session.
struct DimRecovery {
    var directory = RecoveryPaths.durableDirectoryURL
    private var record: URL { directory.appendingPathComponent("standard-dim.json") }
    var isPending: Bool { FileManager.default.fileExists(atPath: record.path) }

    func acquire() throws -> RecoveryFileLock {
        let url = directory.appendingPathComponent("standard-dim.lock")
        guard case .acquired(let lock) = RecoveryFileLock.acquire(at: url, nonBlocking: true) else {
            throw DimError("内屏恢复记录暂不可用，请稍后重试。")
        }
        return lock
    }

    func read() throws -> DimSession {
        try JSONDecoder().decode(DimSession.self, from: Data(contentsOf: record))
    }

    func save(_ session: DimSession) throws {
        try JSONEncoder().encode(session).write(to: record, options: .atomic)
    }

    func clear() throws { try FileManager.default.removeItem(at: record) }

    func restoreAfterExit(of pid: pid_t, hardware: any StandardDimHardware) {
        guard isPending else { return }
        do {
            let lock = try acquire()
            try withExtendedLifetime(lock) {
                guard isPending else { return }
                let session = try read()
                guard session.ownerPID == pid else { return }
                // WindowServer releases the dead app's temporary mirror itself.
                try hardware.restore(session, includingLayout: false)
                try clear()
            }
        } catch {
            AppLog.write("deferred built-in display recovery: \(error.localizedDescription)")
        }
    }

    /// The lid may still be closed when the app quits. In that case the existing
    /// supervisor can finish the backlight restore as soon as the panel reappears.
    func finishPendingAfterExit(of pid: pid_t, hardware: any StandardDimHardware) {
        guard isPending, (try? read().ownerPID) == pid else { return }
        if getppid() == pid { _ = ProcessExitWaiter.wait(processID: pid) }
        var attempts = 0
        while isPending, !SingleInstanceGuard.isPrimaryInstanceActive(), let session = try? read(), session.ownerPID == pid {
            let panel = try? hardware.displays().panel
            // A software-disconnected panel is absent from the public display list.
            if session.disconnectedPanel != nil || (panel?.key == session.panel && panel?.awake == true) {
                restoreAfterExit(of: pid, hardware: hardware)
                attempts += 1
                if !isPending || (attempts >= 3 && session.disconnectedPanel == nil) { return }
            }
            Thread.sleep(forTimeInterval: attempts < 3 ? 2 : 15)
        }
    }
}

@MainActor
final class StandardDimController: ObservableObject {
    private let hardware: any StandardDimHardware
    private let recovery: DimRecovery
    private let defaults: UserDefaults
    private static let automaticKey = "settings.autoDimBuiltInDisplay"
    private static let modeKey = "settings.builtInDisplayMode"
    private var lock: RecoveryFileLock?
    private var session: DimSession?
    private var needsRestore = false
    private var manualRequest = false
    private var suppressUntilUnplug = false
    private var pendingRefresh: Task<Void, Never>?
    private var refreshAfterWake = false
    private var running = false

    @Published private(set) var automatic: Bool
    @Published private(set) var mode: BuiltInDisplayMode
    @Published private(set) var errorMessage: String?
    var supportsHardwareDisconnect: Bool { hardware.supportsHardwareDisconnect }
    var canRestore: Bool { session != nil || recovery.isPending }
    var canToggle: Bool { canRestore || (try? hardware.displays().target()) != nil }

    init(hardware: any StandardDimHardware = MacStandardDimHardware(),
         recovery: DimRecovery = DimRecovery(), defaults: UserDefaults = .standard) {
        self.hardware = hardware
        self.recovery = recovery
        self.defaults = defaults
        automatic = defaults.bool(forKey: Self.automaticKey)
        mode = defaults.string(forKey: Self.modeKey).flatMap(BuiltInDisplayMode.init) ?? .standardDim
    }

    func selectMode(_ mode: BuiltInDisplayMode) {
        self.mode = mode
        defaults.set(mode.rawValue, forKey: Self.modeKey)
        // The current session must always be restored using its original method.
        // A preference change takes effect on the next close.
    }

    func start(afterCrash: Bool) {
        running = true
        suppressUntilUnplug = afterCrash || recovery.isPending
        reconcile()
    }

    func toggle() {
        if canRestore {
            manualRequest = false
            suppressUntilUnplug = true
            needsRestore = true
        } else {
            guard (try? hardware.displays().target()) != nil else {
                errorMessage = "需要一块已点亮的外接显示器。"
                return
            }
            manualRequest = true
            suppressUntilUnplug = false
        }
        errorMessage = nil
        reconcile()
    }

    func toggleAutomatic() {
        automatic.toggle()
        defaults.set(automatic, forKey: Self.automaticKey)
        suppressUntilUnplug = false
        errorMessage = nil
        reconcile()
    }

    // A single plug, wake or mirror transaction can post several notifications.
    func displaysChanged(afterWake: Bool = false) {
        guard running else { return }
        refreshAfterWake = refreshAfterWake || afterWake
        pendingRefresh?.cancel()
        pendingRefresh = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard let self else { return }
            let refresh = refreshAfterWake
            refreshAfterWake = false
            reconcile(refreshImage: refresh)
        }
    }

    func reconcile(refreshImage: Bool = false) {
        guard running, automatic || manualRequest || canRestore || suppressUntilUnplug else { return }
        do {
            if session == nil, recovery.isPending {
                lock = try recovery.acquire()
                session = try recovery.read()
                needsRestore = true
            }
            if needsRestore { try restore() }
            let displays = try hardware.displays()
            let wanted = manualRequest || (automatic && !suppressUntilUnplug)
            if session?.disconnectedPanel != nil {
                if !wanted || !displays.hasIndependentExternal {
                    if displays.externals.isEmpty {
                        manualRequest = false
                        suppressUntilUnplug = false
                    }
                    // This also runs when the last cable is pulled and zero screens are online.
                    try restore()
                    return
                }
                guard displays.panel?.awake == true else { return }
                // macOS can reconnect the panel on wake. Start with its current configuration.
                try restore()
            }
            guard displays.screens.contains(where: { $0.awake && $0.active }) else { return }
            if displays.externals.isEmpty {
                if displays.panel?.awake == true {
                    manualRequest = false
                    suppressUntilUnplug = false
                    errorMessage = nil
                }
                try restore()
                return
            }
            guard wanted else { try restore(); return }
            guard let external = displays.target(preferring: session?.external), let panel = displays.panel else {
                // The built-in panel can temporarily disappear when the lid closes.
                // Its saved brightness remains valid when the same panel wakes.
                if let session, displays.panel?.awake == true,
                   !displays.externals.contains(where: { $0.key == session.external && $0.awake }) {
                    try restore()
                }
                return
            }
            if let session, session.panel == panel.key, session.external == external.key {
                if refreshImage || panel.desktop != external.desktop {
                    try apply(session)
                }
                return
            }
            if session != nil {
                try restore()
                // Restoring can change which displays are active or mirrored.
                reconcile()
                return
            }
            try beginSession(panel: panel, external: external, displays: displays)
        } catch {
            if session == nil { lock = nil }
            if !needsRestore {
                manualRequest = false
                suppressUntilUnplug = true
            }
            let message = error.localizedDescription
            if errorMessage != message { AppLog.write("built-in display: \(message)") }
            errorMessage = message
        }
    }

    private func beginSession(panel: DimScreen, external: DimScreen, displays: DimDisplays) throws {
        if mode == .hardwareDisconnect && supportsHardwareDisconnect && displays.hasIndependentExternal {
            do {
                try begin(.hardwareDisconnect, panel: panel, external: external, displays: displays)
                errorMessage = nil
                return
            } catch {
                // An uncertain disconnect must be undone before trying to dim anything.
                guard session == nil, !recovery.isPending else { throw error }
                let refreshed = try hardware.displays()
                guard let panel = refreshed.panel, let external = refreshed.target() else { throw error }
                try begin(.standardDim, panel: panel, external: external, displays: refreshed)
                errorMessage = "硬件断开未能完成，本次已使用标准调光。"
                return
            }
        }
        try begin(.standardDim, panel: panel, external: external, displays: displays)
        errorMessage = mode == .hardwareDisconnect ? "当前显示配置不支持硬件断开，本次已使用标准调光。" : nil
    }

    private func begin(_ mode: BuiltInDisplayMode, panel: DimScreen, external: DimScreen, displays: DimDisplays) throws {
        let snapshot = try hardware.capture(panel: panel, external: external, displays: displays, mode: mode)
        lock = try recovery.acquire()
        do { try recovery.save(snapshot) } catch { lock = nil; throw error }
        session = snapshot
        try apply(snapshot)
    }

    private func apply(_ session: DimSession) throws {
        do {
            try hardware.apply(session)
        } catch {
            do { try restore() } catch {
                manualRequest = false
                suppressUntilUnplug = true
                throw error
            }
            throw error
        }
    }

    private func restore() throws {
        guard let session else { needsRestore = false; return }
        needsRestore = true
        try hardware.restore(session, includingLayout: session.ownerPID == getpid())
        try recovery.clear()
        self.session = nil
        lock = nil
        needsRestore = false
        errorMessage = nil
    }

    func shutdown() {
        running = false
        pendingRefresh?.cancel()
        defer { lock = nil }
        do { try restore() } catch { AppLog.write("restore built-in display on exit: \(error.localizedDescription)") }
    }
}
