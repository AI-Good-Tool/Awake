import AppKit
import Carbon.HIToolbox
import Combine

struct DisplayShortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let keyLabel: String

    private static let modifierKeys: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]
    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ]

    var title: String {
        Self.modifierKeys.filter { modifiers & UInt32($0.1) != 0 }.map(\.2).joined() + keyLabel
    }

    init(event: NSEvent) throws {
        keyCode = UInt32(event.keyCode)
        modifiers = Self.modifierKeys.reduce(0) { result, key in
            event.modifierFlags.contains(key.0) ? result | UInt32(key.1) : result
        }
        guard modifiers & UInt32(cmdKey | controlKey | optionKey) != 0 else {
            throw DimError("请同时按住 ⌘、⌃ 或 ⌥ 中的至少一个键。")
        }
        switch Int(event.keyCode) {
        case kVK_Space: keyLabel = "空格"
        case kVK_Return: keyLabel = "↩"
        case kVK_Tab: keyLabel = "⇥"
        case kVK_Delete: keyLabel = "⌫"
        case kVK_ForwardDelete: keyLabel = "⌦"
        case kVK_Escape: keyLabel = "⎋"
        case kVK_LeftArrow: keyLabel = "←"
        case kVK_RightArrow: keyLabel = "→"
        case kVK_UpArrow: keyLabel = "↑"
        case kVK_DownArrow: keyLabel = "↓"
        case kVK_Home: keyLabel = "↖"
        case kVK_End: keyLabel = "↘"
        case kVK_PageUp: keyLabel = "⇞"
        case kVK_PageDown: keyLabel = "⇟"
        default:
            if let index = Self.functionKeys.firstIndex(of: Int(event.keyCode)) {
                keyLabel = "F\(index + 1)"
                return
            }
            let unmodified = event.characters(byApplyingModifiers: []) ?? ""
            let characters = unmodified.isEmpty ? (event.charactersIgnoringModifiers ?? "") : unmodified
            guard let scalar = characters.unicodeScalars.first else { throw DimError("请选择一个普通键或功能键。") }
            if (0xF704...0xF726).contains(scalar.value) {
                keyLabel = "F\(scalar.value - 0xF704 + 1)"
            } else {
                guard !CharacterSet.controlCharacters.contains(scalar), scalar.properties.generalCategory != .privateUse else {
                    throw DimError("请选择一个普通键或功能键。")
                }
                keyLabel = characters.uppercased()
            }
        }
    }

    @MainActor var isSystemShortcut: Bool {
        var shortcuts: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&shortcuts) == noErr,
              let rows = shortcuts?.takeRetainedValue() as? [[String: Any]] else { return false }
        return rows.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true
                && $0[kHISymbolicHotKeyCode] as? UInt32 == keyCode
                && $0[kHISymbolicHotKeyModifiers] as? UInt32 == modifiers
        }
    }
}

@MainActor
final class DisplayHotKey: ObservableObject {
    private static let preference = "settings.toggleBuiltInDisplayShortcut"
    private static let signature: OSType = 0x41774469 // AwDi
    private let defaults: UserDefaults
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var registrationID: UInt32 = 0
    private var held = false
    private var action: (() -> Void)?
    private var monitor: Any?
    private var candidate: DisplayShortcut?
    @Published private(set) var shortcut: DisplayShortcut?
    @Published private(set) var recording = false
    @Published private(set) var errorMessage: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcut = defaults.data(forKey: Self.preference).flatMap { try? JSONDecoder().decode(DisplayShortcut.self, from: $0) }
    }

    func start(action: @escaping () -> Void) {
        self.action = action
        registerSavedShortcut()
    }

    func stop() {
        endCapture()
        unregister()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        action = nil
    }

    func beginRecording() {
        guard !recording else { return }
        unregister()
        errorMessage = nil
        recording = true
        // Only capture events delivered to our own key window while the recorder is open.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, event.window?.isKeyWindow == true else { return event }
            self.record(event)
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        if event.type == .keyDown {
            guard !event.isARepeat else { return }
            if Int(event.keyCode) == kVK_Escape && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                cancelRecording()
                return
            }
            candidate = nil
            do { candidate = try DisplayShortcut(event: event); errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        } else if let candidate, candidate.keyCode == event.keyCode {
            // Register after release so recording a shortcut never toggles the screen.
            do { try setShortcut(candidate) } catch { errorMessage = error.localizedDescription }
            self.candidate = nil
        }
    }

    func cancelRecording() {
        guard recording else { return }
        endCapture()
        errorMessage = nil
        registerSavedShortcut()
    }

    func clear() {
        endCapture()
        unregister()
        shortcut = nil
        errorMessage = nil
        defaults.removeObject(forKey: Self.preference)
    }

    func setShortcut(_ value: DisplayShortcut) throws {
        let data = try JSONEncoder().encode(value)
        try register(value)
        shortcut = value
        defaults.set(data, forKey: Self.preference)
        endCapture()
        errorMessage = nil
    }

    private func endCapture() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        candidate = nil
        recording = false
    }

    private func registerSavedShortcut() {
        guard let shortcut else { return }
        do { try register(shortcut) } catch { errorMessage = error.localizedDescription }
    }

    private func unregister() {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        held = false
    }

    private func register(_ value: DisplayShortcut) throws {
        if registration != nil, shortcut == value { return }
        guard !value.isSystemShortcut else { throw DimError("这个组合键已被 macOS 使用，请换一个。") }
        if handler == nil {
            var types = [UInt32(kEventHotKeyPressed), UInt32(kEventHotKeyReleased)].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: $0)
            }
            let result = InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                guard GetEventParameter(event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<DisplayHotKey>.fromOpaque(context).takeUnretainedValue()
                return MainActor.assumeIsolated {
                    manager.handle(id, pressed: GetEventKind(event) == UInt32(kEventHotKeyPressed))
                }
            }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { throw DimError("无法启用全局快捷键。") }
        }
        let id = registrationID &+ 1
        var newRegistration: EventHotKeyRef?
        let result = RegisterEventHotKey(value.keyCode, value.modifiers, EventHotKeyID(signature: Self.signature, id: id),
                                         GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &newRegistration)
        guard result == noErr, let newRegistration else { throw DimError("这个快捷键不可用，请换一个组合键。") }
        unregister()
        registrationID = id
        registration = newRegistration
    }

    private func handle(_ id: EventHotKeyID, pressed: Bool) -> OSStatus {
        guard registration != nil, id.signature == Self.signature, id.id == registrationID else { return OSStatus(eventNotHandledErr) }
        let trigger = pressed && !held && !recording
        held = pressed
        if trigger { action?() }
        return noErr
    }
}
