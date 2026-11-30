import CoreGraphics
import Foundation
import Testing
@testable import Lidwake

@MainActor
struct StandardDimTests {
    private nonisolated static func screen(_ id: UInt32, physical: Bool = true, awake: Bool = true,
                                           mirror: UInt32 = 0, main: Bool = false) -> DimScreen {
        DimScreen(id: id, key: String(id), builtIn: id == 1, physical: physical,
                  awake: awake, active: awake && mirror == 0, main: main, mirrorSource: mirror)
    }

    private final class Hardware: StandardDimHardware {
        var supportsHardwareDisconnect = false
        var connected = [screen(1)]
        var applied: [String] = []
        var restores = 0
        var brightness: Float = 0.7
        var failApply = false
        var failDisconnect = false
        var failRestore = false
        var disconnects = 0

        func displays() -> DimDisplays { DimDisplays(screens: connected) }

        func capture(panel: DimScreen, external: DimScreen, displays: DimDisplays, mode: BuiltInDisplayMode) -> DimSession {
            if mode == .hardwareDisconnect {
                return DimSession(ownerPID: getpid(), panel: panel.key, external: external.key, brightness: nil,
                                  gamma: nil, layout: [], disconnectedPanel: BuiltInPanelIdentity(vendor: 1, model: 1))
            }
            return DimSession(ownerPID: getpid(), panel: panel.key, external: external.key,
                       brightness: brightness, gamma: nil, layout: [])
        }

        func apply(_ session: DimSession) throws {
            if session.disconnectedPanel != nil {
                disconnects += 1
                connected.removeAll(where: \.builtIn)
                if failDisconnect { throw DimError("断开失败") }
                return
            }
            applied.append(session.external)
            brightness = 0
            if failApply { throw DimError("调光失败") }
            if let index = connected.firstIndex(where: \.builtIn), let external = UInt32(session.external) {
                connected[index] = screen(1, mirror: external)
            }
        }

        func restore(_ session: DimSession, includingLayout: Bool) throws {
            restores += 1
            if failRestore { throw DimError("等待内屏") }
            if session.disconnectedPanel != nil {
                if !connected.contains(where: \.builtIn) { connected.insert(screen(1), at: 0) }
                return
            }
            if let previous = session.brightness { brightness = previous }
            if let index = connected.firstIndex(where: \.builtIn) { connected[index] = screen(1) }
        }
    }

    private func withController(_ body: (StandardDimController, Hardware, DimRecovery, UserDefaults) throws -> Void) throws {
        let id = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: id))
        let journal = DimRecovery(directory: FileManager.default.temporaryDirectory.appendingPathComponent(id))
        let hardware = Hardware()
        let controller = StandardDimController(hardware: hardware, recovery: journal, defaults: defaults)
        defer {
            controller.shutdown()
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: journal.directory)
        }
        controller.start(afterCrash: false)
        try body(controller, hardware, journal, defaults)
    }

    @Test func manualDimRequiresAnAwakePhysicalExternalAndRestoresOnUnplug() throws {
        try withController { controller, hardware, journal, _ in
            hardware.connected += [Self.screen(3, physical: false), Self.screen(4, awake: false)]
            #expect(!controller.automatic && !controller.canToggle)
            controller.toggle()
            #expect(hardware.applied.isEmpty)
            hardware.connected.append(Self.screen(2))
            #expect(controller.canToggle)
            controller.toggle()
            #expect(hardware.applied == ["2"])
            let saved = try journal.read()
            #expect(saved.brightness == 0.7)
            hardware.connected = [Self.screen(1), Self.screen(3, physical: false)]
            controller.reconcile()
            #expect(hardware.brightness == 0.7 && !journal.isPending)
            hardware.connected.append(Self.screen(2))
            controller.reconcile()
            #expect(hardware.applied.count == 1)
        }
    }

    @Test func automaticFollowsConnectionsAndHonorsManualRestoreUntilUndocked() throws {
        try withController { controller, hardware, journal, defaults in
            controller.toggleAutomatic()
            #expect(StandardDimController(hardware: hardware, recovery: journal, defaults: defaults).automatic)
            hardware.connected.append(Self.screen(2))
            controller.reconcile()
            controller.reconcile() // the callback from our own mirror transaction
            #expect(hardware.applied == ["2"])
            controller.toggle()
            controller.reconcile(refreshImage: true)
            hardware.connected.append(Self.screen(3))
            controller.reconcile()
            #expect(hardware.brightness == 0.7 && hardware.applied.count == 1)
            hardware.connected = [Self.screen(1)]
            controller.reconcile()
            hardware.connected.append(Self.screen(3))
            controller.reconcile()
            #expect(hardware.applied == ["2", "3"])
            controller.toggleAutomatic()
            #expect(!controller.canRestore && hardware.brightness == 0.7)
        }
    }

    @Test func manualDimSurvivesSleepAndMovesToRemainingMonitor() throws {
        try withController { controller, hardware, journal, _ in
            hardware.connected += [Self.screen(2, main: true), Self.screen(3)]
            controller.toggle()
            hardware.connected = []
            controller.reconcile()
            #expect(journal.isPending)
            hardware.connected = [Self.screen(1), Self.screen(2, main: true), Self.screen(3)]
            controller.reconcile(refreshImage: true)
            #expect(hardware.applied == ["2", "2"])
            hardware.connected = [Self.screen(1), Self.screen(3)]
            controller.reconcile()
            #expect(hardware.applied.last == "3" && hardware.brightness == 0)
            hardware.connected = [Self.screen(1)]
            controller.reconcile()
            #expect(hardware.brightness == 0.7 && !journal.isPending)
        }
    }

    @Test func automaticDimsAnAlreadyConnectedScreenAndRestoresOnEveryLastUnplug() throws {
        try withController { controller, hardware, journal, defaults in
            hardware.connected.append(Self.screen(2))
            controller.toggleAutomatic()
            #expect(controller.canRestore && hardware.brightness == 0)
            for _ in 0..<2 {
                hardware.connected = [Self.screen(1), Self.screen(8, physical: false)]
                controller.reconcile()
                #expect(hardware.brightness == 0.7 && !journal.isPending)
                hardware.connected.append(Self.screen(2))
                controller.reconcile()
                #expect(hardware.brightness == 0 && journal.isPending)
            }
            controller.shutdown()
            #expect(hardware.brightness == 0.7 && !journal.isPending)
            let restarted = StandardDimController(hardware: hardware, recovery: journal, defaults: defaults)
            restarted.start(afterCrash: true)
            #expect(restarted.automatic && !restarted.canRestore)
            restarted.shutdown()
        }
    }

    @Test func failedApplyRollsBackAndFailedRestoreKeepsItsOriginalSnapshot() throws {
        try withController { controller, hardware, journal, _ in
            hardware.connected.append(Self.screen(2))
            hardware.failApply = true
            controller.toggleAutomatic()
            controller.reconcile()
            #expect(hardware.applied.count == 1 && hardware.brightness == 0.7 && !journal.isPending)
            #expect(controller.errorMessage != nil)
            hardware.failApply = false
            controller.toggle()
            hardware.failRestore = true
            controller.toggle()
            #expect(controller.canRestore && journal.isPending)
            journal.restoreAfterExit(of: getpid(), hardware: hardware)
            #expect(hardware.restores == 2) // another process cannot take an active session
            hardware.failRestore = false
            controller.reconcile()
            #expect(!controller.canRestore && hardware.brightness == 0.7)
        }
    }

    @Test func crashRecoveryOnlyRestoresTheMatchingOwnerAndStartupCanRetry() throws {
        try withController { controller, hardware, journal, _ in
            try RecoveryPaths.ensureDirectory(journal.directory)
            let old = DimSession(ownerPID: 1234, panel: "1", external: "2", brightness: 0.63, gamma: nil, layout: [])
            try journal.save(old)
            hardware.brightness = 0
            journal.restoreAfterExit(of: 9876, hardware: hardware)
            #expect(journal.isPending && hardware.brightness == 0)
            hardware.failRestore = true
            journal.restoreAfterExit(of: 1234, hardware: hardware)
            #expect(journal.isPending)
            hardware.failRestore = false
            hardware.connected.append(Self.screen(2))
            controller.start(afterCrash: true)
            #expect(hardware.brightness == 0.63 && !journal.isPending && hardware.applied.isEmpty)
        }
    }

    @Test func existingMirrorCanUseItsPhysicalFollowerAndVirtualRootsAreExcluded() {
        let panel = Self.screen(1, main: true)
        let follower = Self.screen(2, mirror: 1)
        #expect(DimDisplays(screens: [panel, follower]).target()?.id == 2)
        let virtual = Self.screen(3, physical: false)
        #expect(DimDisplays(screens: [panel, virtual, Self.screen(2, mirror: 3)]).target() == nil)
    }

    @Test func disconnectUsesTheSelectedMethodOnlyOnTheNextCloseAndRemembersIt() throws {
        try withController { controller, hardware, journal, defaults in
            hardware.supportsHardwareDisconnect = true
            hardware.connected.append(Self.screen(2))
            #expect(controller.mode == .standardDim)
            controller.toggle()
            controller.selectMode(.hardwareDisconnect)
            #expect(hardware.disconnects == 0 && hardware.brightness == 0)
            controller.toggle()
            controller.toggle()
            let hardwareSession = try journal.read()
            #expect(hardwareSession.disconnectedPanel != nil)
            #expect(hardware.disconnects == 1 && hardware.brightness == 0.7)
            controller.reconcile()
            controller.selectMode(.standardDim)
            controller.toggle()
            #expect(hardware.connected.contains(where: \.builtIn) && !journal.isPending)
            controller.selectMode(.hardwareDisconnect)
            #expect(StandardDimController(hardware: hardware, recovery: journal, defaults: defaults).mode == .hardwareDisconnect)
        }
    }

    @Test func automaticDisconnectRecoversEvenWithZeroOnlineDisplaysAndFollowsReplug() throws {
        try withController { controller, hardware, journal, _ in
            hardware.supportsHardwareDisconnect = true
            controller.selectMode(.hardwareDisconnect)
            controller.toggleAutomatic()
            hardware.connected += [Self.screen(2), Self.screen(3)]
            controller.reconcile()
            hardware.connected = [Self.screen(3)]
            controller.reconcile()
            #expect(journal.isPending && hardware.disconnects == 1 && hardware.restores == 0)
            hardware.connected = []
            controller.reconcile()
            #expect(!journal.isPending && hardware.connected.first?.builtIn == true)
            hardware.connected.append(Self.screen(4))
            controller.reconcile()
            #expect(hardware.disconnects == 2 && journal.isPending)
            controller.toggle()
            controller.reconcile(refreshImage: true)
            #expect(hardware.disconnects == 2 && !journal.isPending)
        }
    }

    @Test func hardwareFailureFallsBackOnlyAfterVerifiedReconnection() throws {
        try withController { controller, hardware, journal, _ in
            controller.selectMode(.hardwareDisconnect)
            hardware.connected.append(Self.screen(2))
            controller.toggle()
            #expect(hardware.disconnects == 0 && hardware.applied.count == 1 && controller.errorMessage != nil)
            controller.toggle()
            hardware.supportsHardwareDisconnect = true
            hardware.failDisconnect = true
            controller.toggle()
            #expect(hardware.disconnects == 1 && hardware.applied.count == 2)
            let fallbackSession = try journal.read()
            #expect(fallbackSession.disconnectedPanel == nil)
            controller.toggle()
            hardware.failRestore = true
            controller.toggle()
            #expect(hardware.applied.count == 2 && controller.canRestore)
            let pendingSession = try journal.read()
            #expect(pendingSession.disconnectedPanel != nil)
            hardware.failRestore = false
            controller.reconcile()
            #expect(!journal.isPending && hardware.connected.contains(where: \.builtIn))
        }
    }

    @Test func recoveryReconnectsOfflinePanelAfterExitAndReadsLegacyDimJournal() throws {
        try withController { _, hardware, journal, _ in
            try RecoveryPaths.ensureDirectory(journal.directory)
            let previous = Data(#"{"ownerPID":531,"panel":"1","external":"2","brightness":0.5,"layout":[]}"#.utf8)
            let legacy = try JSONDecoder().decode(DimSession.self, from: previous)
            #expect(legacy.brightness == 0.5 && legacy.disconnectedPanel == nil)
            let offline = DimSession(ownerPID: 531, panel: "1", external: "2", brightness: nil, gamma: nil,
                                     layout: [], disconnectedPanel: BuiltInPanelIdentity(vendor: 1, model: 1))
            try journal.save(offline)
            hardware.connected = []
            journal.restoreAfterExit(of: 530, hardware: hardware)
            #expect(journal.isPending && hardware.connected.isEmpty)
            journal.restoreAfterExit(of: 531, hardware: hardware)
            #expect(!journal.isPending && hardware.connected.first?.builtIn == true)
        }
    }
}
