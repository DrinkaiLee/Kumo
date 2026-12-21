import SwiftUI

struct KeyboardStatus: View {
    @ObservedObject var bindings: KeyboardBindings
    var body: some View {
        if let permission = bindings.missingPermission {
            Button {
                PermissionHelper.shared.show(permission)
            } label: {
                Label("待授权", systemImage: "lock").font(.system(size: 12, weight: .medium))
                    .foregroundColor(.warningInk).padding(.horizontal, 10).frame(height: 32)
            }.buttonStyle(PanelButtonStyle()).help("键盘映射需开启「\(permission.name)」")
        } else if !bindings.actions.isEmpty {
            Text(bindings.status.isEmpty ? "已生效 \(bindings.actions.count) 项" : bindings.status)
                .font(.system(size: 12)).foregroundColor(.low).lineLimit(1)
        }
    }
}

struct KeyboardAssignments: View {
    private let sideInset: CGFloat = 14
    private let scrollerWidth = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)
    @ObservedObject var bindings: KeyboardBindings
    let scene: KeyboardScene
    let index: KeyboardIndex
    let model: KeyboardVariant
    @PanelState private var query = ""
    @PanelState private var expanded: KeyboardKey.Cluster?
    @Environment(\.colorScheme) private var scheme
    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var assigned: [KeyboardBindingKey] { index.keys.filter { bindings.actions[$0.id] != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("按键映射").font(.system(size: 18, weight: .semibold))
                Spacer()
                Text("全部键盘").font(.system(size: 12)).foregroundColor(.low)
                    .help("同时用于内置和外接键盘")
            }.padding(.top, 12)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(.low)
                TextField("搜索键位", text: $query).textFieldStyle(.plain)
                    .onSubmit {
                        let result = index.matches(query)
                        if result.count == 1 { bindings.selection = result.first }
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.sub)
                    }.buttonStyle(PanelButtonStyle()).accessibilityLabel("清除搜索")
                }
            }.padding(.horizontal, 11).frame(height: 34).preferenceGroup(radius: 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if searching {
                        let result = index.matches(query)
                        if result.isEmpty {
                            Text("没有匹配的键位").foregroundColor(.low).padding(.vertical, 12)
                        } else {
                            keys(result)
                        }
                    } else {
                        if !assigned.isEmpty {
                            section("已自定义", count: assigned.count)
                            keys(assigned)
                        }
                        section(model == .mechanical ? "按区域查找" : "可自定义键位", count: index.keys.count)
                        VStack(spacing: 0) {
                            ForEach(index.groups) { group in
                                groupButton(group)
                                if group.id == expanded { keys(group.keys) }
                                if group.id != index.groups.last?.id { Divider().padding(.leading, 42) }
                            }
                        }.preferenceGroup()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, max(sideInset, scrollerWidth))
            }
            // Put the overlay scroller in the sidebar margin, outside the
            // counts, key assignments and disclosure buttons of every row.
            .enhancedWheelRegion()
            .padding(.trailing, -sideInset)
            .id(searching ? query : "")
            if !bindings.status.isEmpty {
                Text(bindings.status).font(.caption).foregroundColor(.warningInk)
            }
            if model == .mechanical {
                SwitchAudition(scene: scene)
            } else {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle")
                    Text(model.touchID ? "地球键和触控 ID 由系统管理。" : "地球键和锁定键由系统管理。")
                        .fixedSize(horizontal: false, vertical: true)
                }.font(.system(size: 12)).foregroundColor(.low)
            }
        }.padding(.horizontal, sideInset).padding(.bottom, 18)
    }

    private func section(_ text: String, count: Int) -> some View {
        HStack {
            Text(text)
            Spacer()
            Text(String(count)).monospacedDigit()
        }.foregroundColor(.low).font(.system(size: 12, weight: .medium)).padding(.horizontal, 3)
    }

    private func groupButton(_ group: KeyboardIndex.Group) -> some View {
        Button {
            expanded = expanded == group.id ? nil : group.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: group.icon).foregroundColor(.wire).frame(width: 20)
                Text(group.title).fontWeight(.medium)
                Spacer()
                Text(String(group.keys.count)).monospacedDigit().foregroundColor(.sub)
                Image(systemName: expanded == group.id ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundColor(.low)
            }.padding(.horizontal, 12).frame(height: 42).contentShape(Rectangle())
        }.buttonStyle(PanelButtonStyle()).accessibilityValue(expanded == group.id ? "已展开" : "已收起")
    }

    private func keys(_ keys: [KeyboardBindingKey]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(keys) { key in
                Button {
                    bindings.selection = key
                } label: {
                    HStack(spacing: 8) {
                        Text(key.title).fontWeight(.medium).lineLimit(1)
                        Spacer(minLength: 2)
                        if let action = bindings.actions[key.id] {
                            Text(AtlasBindingLabel.action(action)).lineLimit(1).truncationMode(.middle)
                                .foregroundColor(Color(cgColor: KeyboardArtwork.bindingColor(dark: scheme == .dark)))
                        }
                        Image(systemName: "chevron.right").font(.system(size: 10)).foregroundColor(.low)
                    }.padding(.horizontal, 12).frame(height: 34).contentShape(Rectangle())
                }.buttonStyle(PanelButtonStyle()).help("编辑 " + key.title)
            }
        }.preferenceGroup(radius: 10)
    }
}
