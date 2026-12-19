import AtlasCore
import CoreGraphics
import Foundation
import Testing

struct PermissionPlacementTests {
    private let size = CGSize(width: 232, height: 190)

    private func panel(_ settings: CGRect?, in visible: CGRect) -> CGRect {
        CGRect(origin: PermissionPlacement.origin(panel: size, settings: settings, visible: visible), size: size)
    }

    @Test func tracksListOnSecondaryScreen() {
        let screen = CGRect(x: -1920, y: -360, width: 1920, height: 1000)
        let window = CGRect(x: -1420, y: -210, width: 770, height: 620)
        let card = panel(window, in: screen)
        #expect(card.minX == window.maxX + 8)
        #expect(card.midY > window.midY && card.midY <= window.midY + 48)
        #expect(screen.contains(card))
    }

    @Test func usesLeftSideWhenRightIsFull() {
        let screen = CGRect(x: 0, y: 45, width: 1440, height: 815)
        let window = CGRect(x: 640, y: 125, width: 800, height: 640)
        let card = panel(window, in: screen)
        #expect(card.maxX == window.minX - 8)
        #expect(screen.contains(card))
    }

    @Test(arguments: [-410, 650])
    func narrowDisplayKeepsListClearAndCardVisible(windowY: Int) {
        let screen = CGRect(x: 120, y: 35, width: 1024, height: 770)
        let window = CGRect(x: 230, y: windowY, width: 800, height: 550)
        let card = panel(window, in: screen)
        #expect(card.maxX <= window.minX + 200)
        #expect(screen.contains(card))
    }

    @Test func missingOrOffscreenWindowUsesCenteredEstimate() {
        let screen = CGRect(x: 0, y: 25, width: 2560, height: 1340)
        let card = panel(nil, in: screen)
        #expect(card.minX == screen.midX + 380 + 8)
        #expect(card == panel(CGRect(x: -1100, y: 0, width: 760, height: 600), in: screen))
    }
}
