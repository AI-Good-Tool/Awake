import SwiftUI

struct BuiltInDisplaySettingsSection: View {
    @ObservedObject var dim: StandardDimController
    @ObservedObject var hotKey: DisplayHotKey
    @State private var advanced = false

    var body: some View {
        Section("内置屏幕") {
            LabeledContent("关闭或恢复内屏的全局快捷键") {
                Button(hotKey.recording ? "取消录制" : (hotKey.shortcut?.title ?? "录制快捷键…")) {
                    if hotKey.recording { hotKey.cancelRecording() } else { hotKey.beginRecording() }
                }
                if hotKey.shortcut != nil {
                    Button("清除") { hotKey.clear() }
                }
            }
            if hotKey.recording {
                Text("按下包含 ⌘、⌃ 或 ⌥ 的组合键，按 Esc 取消。")
                    .foregroundStyle(.secondary)
            }
            if let error = hotKey.errorMessage { Text(error).foregroundStyle(.orange) }
            DisclosureGroup("高级选项", isExpanded: $advanced) {
                Picker("关屏方式", selection: Binding(get: { dim.mode }, set: { dim.selectMode($0) })) {
                    Text("标准调光（默认）").tag(BuiltInDisplayMode.standardDim)
                    Text("硬件断开").tag(BuiltInDisplayMode.hardwareDisconnect)
                        .disabled(!dim.supportsHardwareDisconnect)
                }
                Text(dim.supportsHardwareDisconnect
                     ? "下次关屏时生效。硬件断开会让系统移除内屏，少数情况下需要合盖再开或重启才能恢复。"
                     : "此 Mac 使用标准调光。硬件断开需要搭载 Apple 芯片且支持该功能的机型。")
                    .font(.callout).foregroundStyle(.secondary)
                if let message = dim.errorMessage { Text(message).foregroundStyle(.orange) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in hotKey.cancelRecording() }
        .onDisappear { hotKey.cancelRecording() }
    }
}
