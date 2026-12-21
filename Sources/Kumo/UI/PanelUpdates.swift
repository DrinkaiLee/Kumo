import Combine
import SwiftUI

/// A hidden panel can miss many device or preference updates. Coalesce
/// them into a single refresh when it is next shown.
final class PanelUpdates: ObservableObject {
    private var subscriptions = Set<AnyCancellable>()
    private var dirty = false
    private var visible = true {
        didSet {
            if visible && dirty {
                dirty = false
                objectWillChange.send()
            }
        }
    }

    init(_ state: AtlasState, tab: WorkspaceTab) {
        let workspace = state.workspaceNavigation
        Publishers.CombineLatest4(
            state.navigation.$current, workspace.$current, workspace.$section, workspace.$collapsed
        )
        .map { $0 == tab && $1 == .mouse && $2 == nil && !$3.contains(.mouse) }
        .removeDuplicates()
        .sink { [weak self] active in self?.visible = active }
        .store(in: &subscriptions)
        state.objectWillChange.merge(with: state.input.objectWillChange).sink { [weak self] in
            guard let self else { return }
            if self.visible { self.objectWillChange.send() } else { self.dirty = true }
        }.store(in: &subscriptions)
    }
    let objectWillChange = ObservableObjectPublisher()
}
