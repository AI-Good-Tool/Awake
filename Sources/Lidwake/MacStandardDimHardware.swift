import CoreGraphics
import Darwin
import Foundation

/// macOS exposes mirroring through Quartz. The built-in backlight on modern
/// MacBooks is addressed by display ID through DisplayServices.
private struct PanelServices {
    typealias Info = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    static let shared = PanelServices()
    let info: Info?
    let get: Get?
    let set: Set?

    private init() {
        // The function pointers live for the process lifetime.
        let core = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY | RTLD_LOCAL)
        let backlight = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY | RTLD_LOCAL)
        info = core.flatMap { dlsym($0, "CoreDisplay_DisplayCreateInfoDictionary") }.map { unsafeBitCast($0, to: Info.self) }
        get = backlight.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Get.self) }
        set = backlight.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: Set.self) }
    }

    func brightness(_ panel: CGDirectDisplayID) throws -> Float {
        var value: Float = 0
        guard CGDisplayIsBuiltin(panel) != 0, get?(panel, &value) == 0, set != nil, (0...1).contains(value) else {
            throw DimError("这块内屏暂不支持亮度控制。")
        }
        return value
    }

    func setBrightness(_ value: Float, on panel: CGDirectDisplayID) throws {
        guard abs(try brightness(panel) - value) > 0.0001 else { return }
        guard set?(panel, value) == 0 else { throw DimError("内屏亮度调整失败，请重试。") }
    }
}

struct DimGamma: Codable, Equatable {
    let red: [Float]
    let green: [Float]
    let blue: [Float]

    static func read(_ id: CGDirectDisplayID) -> Self? {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard (2...65_536).contains(capacity) else { return nil }
        var red = [Float](repeating: 0, count: Int(capacity))
        var green = red, blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &red, &green, &blue, &count) == .success,
              (2...capacity).contains(count) else { return nil }
        return Self(red: Array(red.prefix(Int(count))), green: Array(green.prefix(Int(count))), blue: Array(blue.prefix(Int(count))))
    }

    func write(_ id: CGDirectDisplayID) throws {
        guard (2...65_536).contains(red.count), red.count == green.count, red.count == blue.count,
              CGSetDisplayTransferByTable(id, UInt32(red.count), red, green, blue) == .success else {
            throw DimError("内屏颜色未能恢复，请重试。")
        }
    }

    private static func ramp(to maximum: Float) -> Self {
        let values: [Float] = [0, maximum]
        return Self(red: values, green: values, blue: values)
    }

    private var peak: Float { max(red.max() ?? 0, green.max() ?? 0, blue.max() ?? 0) }
    private static let probe: Float = 0.82
    var isDimCurve: Bool { peak < 0.002 || abs(peak - Self.probe) < 0.003 }

    /// Some mirror drivers share a color table. Test with a visible curve before
    /// trying black. A shared table uses hardware backlight dimming alone.
    static func blacken(panel: CGDirectDisplayID, external: CGDirectDisplayID) throws {
        guard let original = read(panel), original.peak > 0.002,
              let outside = read(external), abs(outside.peak - probe) > 0.03 else { return }
        do {
            try ramp(to: probe).write(panel)
            if let externalProbe = read(external), abs(externalProbe.peak - outside.peak) < 0.01,
               let panelProbe = read(panel), abs(panelProbe.peak - probe) < 0.01 {
                try ramp(to: 0).write(panel)
                if let visible = read(external), abs(visible.peak - outside.peak) < 0.01,
                   let dark = read(panel), dark.peak < 0.002 { return }
            }
        } catch {
            // Backlight control is still available if the driver rejects gamma.
        }
        // A driver can reject all curve writes. If it didn't change the panel,
        // there is nothing to undo and the independent backlight is sufficient.
        var undoError: Error?
        if read(panel) != original {
            do { try original.write(panel) } catch { undoError = error }
        }
        if let current = read(external), abs(current.peak - outside.peak) > 0.01 {
            try outside.write(external)
        }
        if let undoError { throw undoError }
    }
}

struct MacStandardDimHardware: StandardDimHardware {
    var supportsHardwareDisconnect: Bool { MacPanelConnection.shared.available }

    func displays() throws -> DimDisplays {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { throw DimError("暂时无法读取显示器列表。") }
        guard count > 0 else { return DimDisplays(screens: []) }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { throw DimError("显示器连接正在变化。") }
        let screens = ids.prefix(Int(count)).compactMap { id -> DimScreen? in
            let info = PanelServices.shared.info?(id)?.takeRetainedValue() as? [String: Any]
            guard let key = info?["kCGDisplayUUID"] as? String else { return nil }
            let physical = info?["kCGDisplayIsVirtualDevice"] as? Bool == false
                && info?["kCGDisplayIsAirPlay"] as? Bool != true && info?["kCGDisplayIsDFR"] as? Bool != true
            var source = CGDisplayMirrorsDisplay(id)
            let primary = CGDisplayPrimaryDisplay(id)
            if source == kCGNullDirectDisplay, primary != id { source = primary }
            return DimScreen(id: id, key: key, builtIn: CGDisplayIsBuiltin(id) != 0, physical: physical,
                             awake: CGDisplayIsAsleep(id) == 0, active: CGDisplayIsActive(id) != 0,
                             main: CGDisplayIsMain(id) != 0, mirrorSource: source)
        }
        return DimDisplays(screens: screens)
    }

    func capture(panel: DimScreen, external: DimScreen, displays: DimDisplays, mode: BuiltInDisplayMode) throws -> DimSession {
        if mode == .hardwareDisconnect {
            let identity = BuiltInPanelIdentity(display: panel.id)
            guard displays.hasIndependentExternal, try MacPanelConnection.shared.resolve(identity) == panel.id else {
                throw DimError("需要一块独立显示桌面的外屏才能断开内屏。")
            }
            return DimSession(ownerPID: getpid(), panel: panel.key, external: external.key, brightness: nil,
                              gamma: nil, layout: [], disconnectedPanel: identity)
        }
        var layout: [DimPlacement] = []
        if panel.desktop != external.desktop {
            guard CGDisplayIsInMirrorSet(panel.id) == 0 else {
                throw DimError("内屏已在其他镜像组中，请先在显示器设置中选择外屏。")
            }
            layout = displays.screens.filter { $0.id == $0.desktop }.map {
                let origin = CGDisplayBounds($0.id).origin
                return DimPlacement(screen: $0.key, x: Int32(origin.x), y: Int32(origin.y),
                                    mode: CGDisplayCopyDisplayMode($0.id)?.ioDisplayModeID)
            }
        }
        return try DimSession(ownerPID: getpid(), panel: panel.key, external: external.key,
                              brightness: PanelServices.shared.brightness(panel.id), gamma: DimGamma.read(panel.id), layout: layout)
    }

    func apply(_ session: DimSession) throws {
        if let identity = session.disconnectedPanel {
            try setPanel(identity, session: session, enabled: false)
            return
        }
        var (panel, external) = try pair(for: session)
        if panel.desktop != external.desktop {
            guard !session.layout.isEmpty, CGDisplayIsInMirrorSet(panel.id) == 0 else {
                throw DimError("显示器排列已改变，请重新开启内屏调光。")
            }
            let mode = CGDisplayCopyDisplayMode(external.id)
            try configure { config in
                try check(CGConfigureDisplayMirrorOfDisplay(config, panel.id, external.id))
                if panel.main { try check(CGConfigureDisplayOrigin(config, external.id, 0, 0)) }
                if let mode { try check(CGConfigureDisplayWithDisplayMode(config, external.id, mode, nil)) }
            }
            (panel, external) = try pair(for: session)
            guard panel.desktop == external.desktop else { throw DimError("系统未能把内屏镜像到外屏。") }
        }
        try PanelServices.shared.setBrightness(0, on: panel.id)
        if session.gamma != nil { try DimGamma.blacken(panel: panel.id, external: external.id) }
    }

    func restore(_ session: DimSession, includingLayout: Bool) throws {
        if let identity = session.disconnectedPanel {
            try setPanel(identity, session: session, enabled: true)
            return
        }
        let current = try displays()
        guard let panel = current.panel, panel.key == session.panel else { throw DimError("内屏暂不可用，唤醒后会继续恢复。") }
        // Attempt every part even if another part fails, especially after unplug.
        var failure: Error?
        if includingLayout, !session.layout.isEmpty {
            do { try restoreLayout(session, panel: panel, displays: current) } catch { failure = error }
        }
        guard let builtIn = try displays().panel, builtIn.key == session.panel else { throw DimError("等待内屏重新连接。") }
        guard let brightness = session.brightness else { throw DimError("内屏恢复记录缺少原亮度。") }
        do { try PanelServices.shared.setBrightness(brightness, on: builtIn.id) } catch { failure = error }
        if let gamma = session.gamma, DimGamma.read(builtIn.id)?.isDimCurve != false {
            do { try gamma.write(builtIn.id) } catch { failure = error }
        }
        if let failure { throw failure }
    }

    private func setPanel(_ identity: BuiltInPanelIdentity, session: DimSession, enabled: Bool) throws {
        if enabled && PowerMonitor.isLidClosed() { throw DimError("打开机盖后会继续恢复内屏。") }
        let connection = MacPanelConnection.shared
        do {
            let id = try connection.resolve(identity)
            try configure(scope: .forSession) { config in
                if !enabled {
                    let latest = try displays()
                    guard latest.panel?.id == id, latest.isPanelVisible(session.panel),
                          latest.hasIndependentExternal else { throw DimError("需要一块已点亮的独立外屏。") }
                }
                try connection.configure(config, id: id, enabled: enabled)
            }
        } catch {
            // A cable change or login may already have brought the panel back.
            if enabled, try displays().isPanelVisible(session.panel) { return }
            throw error
        }
        // Some drivers report success before the public display list catches up.
        // Never clear a recovery record or start a fallback until the change is visible.
        for attempt in 0...8 {
            let updated = try displays()
            if enabled {
                if updated.isPanelVisible(session.panel) { return }
            } else if updated.panel == nil && updated.hasIndependentExternal { return }
            if attempt < 8 { Thread.sleep(forTimeInterval: 0.05) }
        }
        throw DimError(enabled ? "内屏尚未接回，醒咖会重试。可尝试合盖再打开。" : "系统未能确认内屏已断开。")
    }

    private func pair(for session: DimSession) throws -> (DimScreen, DimScreen) {
        let current = try displays()
        guard let panel = current.panel, panel.key == session.panel,
              let external = current.target(preferring: session.external), external.key == session.external else {
            throw DimError("需要一块已点亮的外接显示器。")
        }
        return (panel, external)
    }

    private func restoreLayout(_ session: DimSession, panel: DimScreen, displays: DimDisplays) throws {
        let external = displays.externals.first { $0.key == session.external }
        let shared = external.map { $0.desktop == panel.desktop } ?? false
        // Leave a new mirroring group chosen by the user alone.
        guard shared || panel.desktop == panel.id else { return }
        let roots = displays.screens.filter { $0.id == $0.desktop || $0.key == session.panel || $0.key == session.external }
        let originalSet = Set(session.layout.map(\.screen)) == Set(roots.map(\.key))
        try configure { config in
            if shared, let external {
                let follower = panel.desktop == panel.id ? external.id : panel.id
                try check(CGConfigureDisplayMirrorOfDisplay(config, follower, kCGNullDirectDisplay))
            }
            for placement in session.layout {
                guard let screen = roots.first(where: { $0.key == placement.screen }) else { continue }
                if (screen.key == session.panel || screen.key == session.external),
                   let desiredMode = placement.mode, CGDisplayCopyDisplayMode(screen.id)?.ioDisplayModeID != desiredMode,
                   let modes = CGDisplayCopyAllDisplayModes(screen.id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode],
                   let mode = modes.first(where: { $0.ioDisplayModeID == desiredMode }) {
                    try check(CGConfigureDisplayWithDisplayMode(config, screen.id, mode, nil))
                }
                if originalSet && (shared || CGDisplayBounds(screen.id).origin != CGPoint(x: Int(placement.x), y: Int(placement.y))) {
                    try check(CGConfigureDisplayOrigin(config, screen.id, placement.x, placement.y))
                }
            }
        }
    }

    private func configure(scope: CGConfigureOption = [], _ changes: (CGDisplayConfigRef) throws -> Void) throws {
        var config: CGDisplayConfigRef?
        try check(CGBeginDisplayConfiguration(&config))
        guard let config else { throw DimError("系统未能开始显示器配置。") }
        do { try changes(config) } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
        // Mirrors are app-scoped. Reconnecting from a short-lived supervisor must last for the login session.
        try check(CGCompleteDisplayConfiguration(config, scope))
    }

    private func check(_ result: CGError) throws {
        guard result == .success else { throw DimError("系统无法应用显示器排列（\(result.rawValue)）。") }
    }
}
