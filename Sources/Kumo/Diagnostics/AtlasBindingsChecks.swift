import SwiftUI

/// The same drafts used by layout sheets. No recorder, application, script,
/// event tap or profile store is invoked by these checks.
func checkAtlasBindings() {
    let ids = Set(AtlasBindingChoice.catalog.map(\.id))
    let supported = SystemShortcut.allShortcuts.values.filter {
        $0.isAvailable && $0.identifier != "shutdownDialog"
    }
    precondition(ids.count == AtlasBindingChoice.catalog.count && !ids.contains("shutdownDialog"))
    precondition(supported.allSatisfy { ids.contains($0.identifier) && AtlasBindingLabel.titles[$0.identifier] != nil })
    precondition(AtlasBindingsDraft.standardButtons(count: 2).isEmpty)
    precondition(AtlasBindingsDraft.standardButtons(count: 3) == [2])
    precondition(AtlasBindingsDraft.standardButtons(count: 4) == [2, 3])
    precondition(AtlasBindingsDraft.standardButtons(count: 16) == [2, 3, 4])

    for code in ([0, 1, 2, 3, 4] as [UInt16]) + Array(UInt16(100)...140) {
        let trigger = AtlasBindingsDraft.mouse(code)
        let draft = AtlasBindingsDraft(trigger: trigger, existing: nil)
        precondition(draft.committedBinding() == nil)
        draft.selected = "copy"
        guard let saved = draft.committedBinding() else { preconditionFailure("Action unavailable for \(code)") }
        precondition(saved.triggerEvent == trigger && saved.isEnabled)
        let options = AtlasBindingChoice.options(for: trigger, query: "", category: "")
        let wheel = (100...103).contains(code)
        precondition(options.contains { $0.id == "mosScrollDash" } == !wheel)
        precondition(options.contains { $0.id == "modifierShift" } == !wheel)
        precondition(options.contains { $0.id == "copy" })
        for name in ["mosScrollDash", "mosScrollToggle", "mosScrollBlock", "modifierCommand", "modifierFn"] {
            draft.selected = name
            precondition((draft.committedBinding() == nil) == wheel)
        }
        draft.page = .keys
        draft.custom = ButtonBinding.normalizedCustomBindingName(type: .mouse, code: 106, modifiers: 0)
        precondition(draft.committedBinding() == nil)
        draft.custom = ButtonBinding.normalizedCustomBindingName(code: 56, modifiers: 0)
        precondition((draft.committedBinding() == nil) == wheel)
        draft.chooseKey(.keyboard, code: 8)
        draft.changeModifiers(CGEventFlags.maskCommand.rawValue)
        let custom = draft.committedBinding()
        precondition(
            custom?.cachedCustomCode == 8 && custom?.cachedCustomModifiers == CGEventFlags.maskCommand.rawValue)
    }

    let left = AtlasBindingsDraft.mouse(0)
    let right = AtlasBindingsDraft.mouse(1)
    let edit = AtlasBindingsDraft(trigger: left, existing: nil)
    edit.selected = "mouseLeftClick"
    precondition(edit.committedBinding() == nil)
    edit.selected = "mouseRightClick"
    guard var original = edit.committedBinding() else { preconditionFailure("Left click reassignment failed") }
    original.isEnabled = false
    let other = AtlasBindingsDraft(trigger: right, existing: original)
    precondition(other.committedBinding() == nil)
    other.selected = AtlasBindingChoice.common[1].id
    let saved = other.committedBinding()
    precondition(saved?.id == original.id && saved?.createdAt == original.createdAt && saved?.isEnabled == true)
    precondition(saved?.triggerEvent == right && saved?.cachedCustomCode == 30)
    precondition(!original.isEnabled && original.triggerEvent == left)
    other.page = .target
    other.kind = .file
    precondition(other.committedBinding() == nil)
    other.path = "/AtlasFixture.pdf"
    let target = other.committedBinding()
    precondition(target?.openTarget?.path == other.path && target?.cachedCustomCode == nil)
    let reopened = AtlasBindingsDraft(trigger: right, existing: target)
    precondition(reopened.page == .target && reopened.committedBinding() == target)
    let app = OpenTargetPayload(
        path: "/AtlasFixture.app", bundleID: "test.fixture", arguments: "--one", kind: .application)
    let previous = ButtonBinding(triggerEvent: left, openTarget: app)
    let moved = AtlasBindingsDraft(trigger: left, existing: previous)
    moved.arguments = "--two"
    precondition(moved.committedBinding()?.openTarget?.bundleID == app.bundleID)
    precondition(moved.committedBinding()?.openTarget?.arguments == "--two")
    print("PASS single-key actions, primary buttons, scroll impulses, extended buttons and file targets")
}
