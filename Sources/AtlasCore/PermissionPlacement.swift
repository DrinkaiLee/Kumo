import CoreGraphics
import Foundation

/// All frames use AppKit screen coordinates. Return the panel's bottom-left point.
package enum PermissionPlacement {
    package static func origin(panel: CGSize, settings: CGRect?, visible: CGRect) -> CGPoint {
        // System Settings can take a moment to publish its first window.
        let estimate = CGRect(x: visible.midX - 380, y: visible.midY - 300, width: 760, height: 600)
        let window = settings.flatMap { frame in
            frame.isInfinite || frame.isEmpty || !frame.intersects(visible) ? nil : frame
        } ?? estimate
        let gap: CGFloat = 8
        let right = window.maxX + gap
        let left = window.minX - gap - panel.width
        // Prefer the list side. On narrow screens any overlap should fall
        // on the navigation sidebar, keeping the permission switches clear.
        let x = right + panel.width <= visible.maxX ? right : left
        let y = window.midY + min(48, window.height * 0.08) - panel.height / 2
        return CGPoint(
            x: max(visible.minX, min(x, visible.maxX - panel.width)),
            y: max(visible.minY, min(y.rounded(), visible.maxY - panel.height)))
    }
}
