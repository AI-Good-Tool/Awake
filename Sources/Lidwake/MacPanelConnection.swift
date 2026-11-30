import CoreGraphics
import Darwin
import Foundation

struct BuiltInPanelIdentity: Codable, Equatable {
    let vendor: UInt32
    let model: UInt32

    init(vendor: UInt32, model: UInt32) {
        self.vendor = vendor
        self.model = model
    }

    init(display: CGDirectDisplayID) {
        self.init(vendor: CGDisplayVendorNumber(display), model: CGDisplayModelNumber(display))
    }
}

/// The public online list loses the panel as soon as it is disconnected.
/// Resolve the current ID from WindowServer for every change, including recovery in another process.
struct MacPanelConnection {
    private typealias List = @convention(c) (UInt32, UnsafeMutablePointer<CGDirectDisplayID>?, UnsafeMutablePointer<UInt32>?) -> CGError
    private typealias SetEnabled = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Bool) -> CGError

    static let shared = MacPanelConnection()
    private let list: List?
    private let setEnabled: SetEnabled?

    private init() {
        #if arch(arm64)
        let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL)
        list = sky.flatMap { dlsym($0, "SLSGetDisplayList") ?? dlsym($0, "CGSGetDisplayList") }
            .map { unsafeBitCast($0, to: List.self) }
        setEnabled = sky.flatMap { dlsym($0, "SLSConfigureDisplayEnabled") ?? dlsym($0, "CGSConfigureDisplayEnabled") }
            .map { unsafeBitCast($0, to: SetEnabled.self) }
        #else
        list = nil
        setEnabled = nil
        #endif
    }

    var available: Bool { list != nil && setEnabled != nil }

    func resolve(_ identity: BuiltInPanelIdentity) throws -> CGDirectDisplayID {
        guard let list, available, identity.vendor != 0, identity.model != 0 else {
            throw DimError("这台 Mac 暂不支持硬件断开。")
        }
        var count: UInt32 = 0
        guard list(0, nil, &count) == .success else { throw DimError("暂时无法读取内屏连接。") }
        let capacity = max(count + 1, 8)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(capacity))
        guard list(capacity, &ids, &count) == .success,
              let panel = ids.prefix(Int(count)).first(where: {
                  CGDisplayIsBuiltin($0) != 0 && BuiltInPanelIdentity(display: $0) == identity
              }) else { throw DimError("等待原来的内屏重新连接，可尝试合盖再打开。") }
        return panel
    }

    func configure(_ config: CGDisplayConfigRef, id: CGDirectDisplayID, enabled: Bool) throws {
        guard let setEnabled, CGDisplayIsBuiltin(id) != 0 else { throw DimError("无法控制这块内屏的连接。") }
        let result = setEnabled(config, id, enabled)
        guard result == .success else { throw DimError("系统未能更改内屏连接（\(result.rawValue)）。") }
    }
}
