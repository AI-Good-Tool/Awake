import AppKit
import Carbon.HIToolbox
import Testing
@testable import Lidwake

@MainActor
struct DisplayHotKeyTests {
    private func event(_ flags: NSEvent.ModifierFlags, key: Int = kVK_ANSI_D, characters: String = "d") throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 1,
                                      windowNumber: 0, context: nil, characters: characters,
                                      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(key)))
    }

    @Test func recordsModifiersAndPhysicalKeyAndRejectsUnmodifiedTyping() throws {
        let shortcut = try DisplayShortcut(event: event([.command, .option], key: kVK_LeftArrow, characters: ""))
        #expect(shortcut.title == "⌥⌘←")
        #expect(shortcut.keyCode == UInt32(kVK_LeftArrow) && shortcut.modifiers == UInt32(optionKey | cmdKey))
        #expect(try JSONDecoder().decode(DisplayShortcut.self, from: JSONEncoder().encode(shortcut)) == shortcut)
        #expect(throws: DimError.self) { try DisplayShortcut(event: event(.shift)) }
        let function = try DisplayShortcut(event: event([.control, .option], key: kVK_F18, characters: ""))
        #expect(function.title == "⌃⌥F18")
    }

    @Test func shortcutStartsUnassignedAndClearRemovesPersistentBinding() throws {
        let id = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        #expect(DisplayHotKey(defaults: defaults).shortcut == nil)
        let value = try DisplayShortcut(event: event([.control, .option], key: kVK_Space, characters: " "))
        defaults.set(try JSONEncoder().encode(value), forKey: "settings.toggleBuiltInDisplayShortcut")
        let hotKey = DisplayHotKey(defaults: defaults)
        #expect(hotKey.shortcut == value)
        hotKey.clear()
        #expect(DisplayHotKey(defaults: defaults).shortcut == nil)
    }
}
