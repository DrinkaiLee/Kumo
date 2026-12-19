import AppKit
import SwiftUI

/// One sheet per key. The caller owns both the row identity and dismissal.
struct AtlasKeyEditor: View {
    let title: String
    let scope: String
    let onSave: (ButtonBinding) -> Void
    let onCancel: () -> Void
    @StateObject private var edit: AtlasBindingsDraft

    init(
        title: String, scope: String, trigger: RecordedEvent, existing: ButtonBinding?,
        onSave: @escaping (ButtonBinding) -> Void, onCancel: @escaping () -> Void
    ) {
        self.title = title
        self.scope = scope
        self.onSave = onSave
        self.onCancel = onCancel
        _edit = StateObject(wrappedValue: AtlasBindingsDraft(trigger: trigger, existing: existing))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).font(.system(size: 18, weight: .semibold))
                    .lineLimit(1).layoutPriority(1).help(title)
                Spacer(minLength: 0)
                Text(scope).font(.system(size: 12, weight: .medium)).foregroundColor(.sub)
                    .lineLimit(1).truncationMode(.middle).help(scope)
            }
            if edit.trigger.type == .mouse {
                switch edit.trigger.code {
                case 0, 1: warning("更改左右键会影响点按和拖动。按住 ⇧ + ⌥ 可临时恢复。", symbol: "exclamationmark.triangle.fill")
                case 102, 103, 106...109: warning("附加动作，鼠标原有的板载功能仍可能执行。", symbol: "info.circle.fill")
                default: EmptyView()
                }
            }
            Picker("执行动作", selection: $edit.page) {
                ForEach(AtlasBindingsDraft.Page.allCases, id: \.self) { page in Text(page.rawValue).tag(page) }
            }.pickerStyle(.segmented).labelsHidden().onChange(of: edit.page) { _ in edit.note = "" }
            Group {
                switch edit.page {
                case .catalog: AtlasBindingsLibrary(edit: edit)
                case .keys: customAction
                case .target: openAction
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            controls
        }.padding(20).frame(width: 472, height: 528)
            .foregroundColor(.ink).background(Color.panel).preferredColorScheme(.dark).tint(.mintWire)
    }

    private func warning(_ message: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(message).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 12, weight: .medium)).foregroundColor(Color(0xFFCE83))
            .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(0xFFCE83).opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
    }

    private var customAction: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("发送快捷键").font(.system(size: 14, weight: .semibold))
            AtlasBindingsKeyRow(edit: edit)
            let key = ButtonBinding.normalizedCustomBindingDescriptor(from: edit.custom)
            Group {
                Text(key.map { AtlasBindingLabel.shortcut($0.type, $0.code, $0.modifiers) } ?? "—")
                    .font(.system(size: 25, weight: .medium, design: .rounded))
                    .frame(maxWidth: .infinity).frame(height: 85)
                    .foregroundColor(.mintWire)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 10))
            }
            Text("可从菜单手动选择，也可点「录制」后按下组合键。按 Esc 取消，10 秒后自动结束。")
                .font(.system(size: 12)).foregroundColor(.sub).lineSpacing(3).fixedSize(
                    horizontal: false, vertical: true)
        }.padding(.top, 3)
    }
    private var openAction: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 9) {
                Text("目标类型").font(.system(size: 13))
                Picker(
                    "目标类型",
                    selection: Binding(
                        get: { edit.kind },
                        set: { newValue in
                            if newValue != edit.kind {
                                edit.kind = newValue
                                edit.path = ""
                                edit.arguments = ""
                                edit.note = ""
                            }
                        })
                ) {
                    Text("打开应用").tag(OpenTargetKind.application)
                    Text("打开文件").tag(OpenTargetKind.file)
                    Text("运行脚本").tag(OpenTargetKind.script)
                }.labelsHidden().frame(width: 145)
            }
            HStack(spacing: 12) {
                Image(systemName: edit.kind == .script ? "terminal" : "folder").foregroundColor(.mintWire)
                Text(edit.path.isEmpty ? "尚未选择" : edit.path).lineLimit(2).truncationMode(.middle)
                    .font(.system(size: 12)).foregroundColor(.sub).help(edit.path)
                Spacer(minLength: 0)
                Button("选择…") { edit.chooseTarget() }
            }.padding(12).background(Color.paper, in: RoundedRectangle(cornerRadius: 9))
            if edit.kind != .file {
                TextField("启动参数（可选）", text: $edit.arguments).textFieldStyle(.roundedBorder)
                    .onChange(of: edit.arguments) { _ in edit.note = "" }
            }
            Text(targetHint).font(.system(size: 12)).foregroundColor(.sub).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(.top, 2)
    }
    private var targetHint: String {
        switch edit.kind {
        case .script: return "选择可信且带执行权限的脚本。按下触发键时会直接运行该文件。参数中有空格时请用双引号包住。"
        case .application: return "按下触发键时会打开所选应用。启动参数中的空格可以用双引号保留。"
        case .file: return "文件将由系统默认应用打开。"
        }
    }
    private var controls: some View {
        let issue = edit.problem
        let summary = edit.note.isEmpty ? issue ?? edit.actionLabel : edit.note
        let canSave = issue == nil
        return HStack(spacing: 10) {
            Text(summary).font(.system(size: 12, weight: .medium)).lineLimit(2)
                .foregroundColor(canSave && edit.note.isEmpty ? .mintWire : .sub)
                .frame(maxWidth: .infinity, alignment: .leading).help(summary)
            Button(action: onCancel) {
                Text("取消").font(.system(size: 13, weight: .medium))
                    .frame(width: 68, height: 34).background(Color.inset, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            Button {
                if let value = edit.committedBinding() { onSave(value) }
            } label: {
                Text("保存").font(.system(size: 13, weight: .semibold))
                    .frame(width: 78, height: 34).foregroundColor(canSave ? Color(0x0C2422) : .low)
                    .background(canSave ? Color.mintWire : .inset, in: RoundedRectangle(cornerRadius: 8)).contentShape(
                        Rectangle())
            }.buttonStyle(.plain).keyboardShortcut("s", modifiers: .command).disabled(!canSave)
        }.padding(.top, 13).overlay(alignment: .top) { Rectangle().fill(Color.rule).frame(height: 1) }
    }
}

private struct AtlasBindingsKeyRow: View {
    @ObservedObject var edit: AtlasBindingsDraft

    private var target: RecordedEvent? {
        guard let k = ButtonBinding.normalizedCustomBindingDescriptor(from: edit.custom) else { return nil }
        return RecordedEvent(type: k.type, code: k.code, modifiers: UInt(k.modifiers), deviceFilter: nil)
    }
    private var keyName: String {
        guard let target else { return "选择按键" }
        return target.type == .keyboard ? AtlasBindingLabel.keyboard(target.code) : AtlasBindingLabel.mouse(target.code)
    }
    private func validation(_ event: InputEvent) -> String? {
        guard let custom = AtlasBindingsDraft.outputName(event) else {
            return "系统无法模拟该设备专用键。"
        }
        return edit.problem(for: custom)
    }
    private func receive(_ event: InputEvent) {
        edit.note = ""
        if let custom = AtlasBindingsDraft.outputName(event) { edit.custom = custom }
    }
    var body: some View {
        HStack(spacing: 9) {
            menu
            HStack(spacing: 4) {
                ForEach(AtlasBindingLabel.modifierKeys.indices, id: \.self) { idx in
                    modifier(idx)
                }
            }
            AtlasBindingsRecorder(
                mode: .adaptive,
                validation: validation, onProblem: { edit.note = $0 }, onResult: receive
            )
            .frame(width: 65, height: 30)
        }
    }
    private var menu: some View {
        Menu {
            ForEach([0, 1, 2, 3, 4] as [UInt16], id: \.self) { code in
                Button(AtlasBindingLabel.mouse(code)) { edit.chooseKey(.mouse, code: code) }
            }
            Divider()
            ForEach(AtlasBindingLabel.keyboardGroups.indices, id: \.self) { idx in
                Menu(AtlasBindingLabel.keyboardGroups[idx].0) {
                    ForEach(AtlasBindingLabel.keyboardGroups[idx].1, id: \.self) { code in
                        Button(AtlasBindingLabel.keyboard(code)) { edit.chooseKey(.keyboard, code: code) }
                    }
                }
            }
            if !AtlasBindingChoice.isWheelEvent(edit.trigger) {
                Menu("单个修饰键") {
                    ForEach([56, 59, 58, 55, 63] as [UInt16], id: \.self) { code in
                        Button(AtlasBindingLabel.keyboard(code)) {
                            edit.custom = ButtonBinding.normalizedCustomBindingName(code: code, modifiers: 0)
                            edit.note = ""
                        }
                    }
                }
            }
        } label: {
            Text(keyName)
        }
        .menuStyle(.borderlessButton).tint(.ink).font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 9).frame(maxWidth: .infinity).frame(height: 31)
        .background(Color.inset, in: RoundedRectangle(cornerRadius: 7))
    }
    private func modifier(_ index: Int) -> some View {
        let (symbol, code, mask) = AtlasBindingLabel.modifierKeys[index]
        let selected = UInt64(target?.modifiers ?? 0) & mask != 0
        let name = AtlasBindingLabel.keyboard(code)
        return Button {
            edit.changeModifiers(mask)
        } label: {
            Text(symbol).font(.system(size: 15, weight: .medium))
                .foregroundColor(selected ? .mintWire : .sub).frame(width: 28, height: 30)
                .background(
                    selected ? Color.mintWire.opacity(0.15) : Color.inset, in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(target == nil)
            .help(name).accessibilityLabel(name).accessibilityValue(selected ? "开启" : "关闭")
    }
}

private struct AtlasBindingsLibrary: View {
    @ObservedObject var edit: AtlasBindingsDraft
    private var available: [AtlasBindingChoice] {
        AtlasBindingChoice.options(for: edit.trigger, query: "", category: "")
    }
    private var categories: [String] {
        var result: [String] = []
        for entry in available where !result.contains(entry.section) { result.append(entry.section) }
        return result
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundColor(.low)
                    TextField("搜索动作或快捷键", text: $edit.query).textFieldStyle(.plain)
                    if !edit.query.isEmpty {
                        Button {
                            edit.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.sub)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 9).font(.system(size: 12.5)).frame(height: 30)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 7))
                Menu {
                    Button("全部分类") { edit.category = "" }
                    Divider()
                    ForEach(categories, id: \.self) { name in
                        Button((edit.category == name ? "✓  " : "") + name) { edit.category = name }
                    }
                } label: {
                    Text(edit.category.isEmpty ? "全部分类" : edit.category)
                }
                .menuStyle(.borderlessButton).font(.system(size: 12.5)).tint(.ink)
                .padding(.horizontal, 9).frame(width: 133, height: 30)
                .background(Color.inset, in: RoundedRectangle(cornerRadius: 7))
            }
            let rows = AtlasBindingChoice.options(for: edit.trigger, query: edit.query, category: edit.category)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if rows.isEmpty {
                            Text("没有匹配的动作").foregroundColor(.low).padding(.vertical, 16)
                        }
                        ForEach(rows, id: \.id) { row in
                            self.actionRow(row).id(row.id)
                        }
                    }.padding(.trailing, 6)
                }.enhancedWheelRegion()
                    .onAppear { jump(reader, rows) }
                    .onChange(of: edit.category) { _ in jump(reader, rows) }
                    .onChange(of: edit.query) { _ in
                        if let first = rows.first { reader.scrollTo(first.id, anchor: .top) }
                    }
            }
        }
    }
    private func jump(_ reader: ScrollViewProxy, _ rows: [AtlasBindingChoice]) {
        if rows.contains(where: { $0.id == edit.selected }) {
            reader.scrollTo(edit.selected, anchor: .center)
        } else if let first = rows.first {
            reader.scrollTo(first.id, anchor: .top)
        }
    }
    private func actionRow(_ row: AtlasBindingChoice) -> some View {
        let active = edit.selected == row.id
        return Button {
            edit.selected = row.id
            edit.note = ""
        } label: {
            HStack(spacing: 9) {
                Image(systemName: row.symbol).frame(width: 18)
                    .font(.system(size: 12)).foregroundColor(active ? .mintWire : .sub)
                Text(row.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 3)
                Text(row.keys.isEmpty ? row.section : row.keys).font(.system(size: 12, weight: .medium))
                    .foregroundColor(active ? .mintWire : .low)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).opacity(active ? 1 : 0)
            }.padding(.horizontal, 9).frame(height: 32)
                .foregroundColor(active ? .mintWire : .ink)
                .background(active ? Color.mintWire.opacity(0.105) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(row.section + " · " + row.title)
    }
}
