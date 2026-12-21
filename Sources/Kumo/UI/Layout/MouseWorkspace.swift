import AtlasHardware
import SwiftUI

struct MouseWorkspace: View {
    @ObservedObject var s: AtlasState

    var body: some View {
        if s.device == nil && s.preview == nil {
            OfflineMouse(s: s)
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ModelHeading(title: s.heading) {
                        MouseReadings(s: s)
                    }
                    Spacer(minLength: 0)
                    MouseDevicePicker(s: s)
                    TinyButton(icon: "info.circle", help: "设备详情", chosen: s.info) { s.info.toggle() }
                        .popover(isPresented: $s.info, arrowEdge: .bottom) { DeviceDetails(s: s) }
                }.padding(.horizontal, 24).padding(.top, 21)
                CanvasBridge(state: s, camera: s.camera).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                ModelFooter(hint: s.testing ? "在画布内点按或滚动，查看边栏中的测试记录" : "拖动旋转，滚轮缩放，点按模型定位按键") {
                    MouseCameraBar(s: s, camera: s.camera, revision: s.modelRevision)
                }
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 1) {
                    TinyButton(icon: "tag", help: "按键标注（⌘L）", chosen: s.labels) { s.labels.toggle() }
                    TinyButton(icon: "square.grid.3x3", help: "曲面网格", chosen: s.grid) { s.grid.toggle() }
                    TinyButton(icon: "cube.transparent", help: "透视隐藏边线", chosen: s.hidden) { s.hidden.toggle() }
                }.padding(4).floatingControls().padding(.top, 84).padding(.trailing, 22)
            }
        }
    }
}

private struct MouseCameraBar: View {
    let s: AtlasState
    @ObservedObject var camera: MouseCamera
    let revision: Int

    var body: some View {
        CameraBar(
            views: Pose.allCases, orbit: $camera.orbit, revision: revision,
            preview: { s.scrubPose = $0 }, choose: { s.setView($0) }, zoom: s.zoom)
    }
}

struct MouseReadings: View {
    @ObservedObject var s: AtlasState
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(s.preview != nil ? Color.wire : (s.scanning ? .orange : .green))
                .frame(width: 6, height: 6)
            Text(s.linkName)
        }
        if s.supportsReceiverStatus && (s.lastResolution != nil || s.lastProfile != nil || s.lastBattery != nil) {
            if let battery = s.lastBattery { BatteryLabel(reading: battery) }
            if let dpi = s.lastResolution { Label("\(String(dpi)) DPI", systemImage: "scope") }
            if let slot = s.lastProfile { Label("板载配置 \(slot)", systemImage: "memorychip") }
        } else {
            Text(s.definition?.formattedSize ?? s.details)
        }
    }
}

private struct MouseDevicePicker: View {
    @ObservedObject var s: AtlasState
    var body: some View {
        if s.preview != nil {
            Button {
                s.showModel(nil)
            } label: {
                Label(s.device == nil ? "结束预览" : "返回当前设备", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(PanelButtonStyle()).foregroundColor(.wire).fixedSize()
        } else if s.devices.count == 2 && Set(s.devices.map(\.profile)) == [.g502, .g304] {
            let devices = s.devices
            GlassSegments(
                title: "鼠标机型",
                labels: devices.map {
                    $0.isG502X ? "G502 X" : ($0.name.hasPrefix("G305") ? "G305" : "G304")
                }, selected: devices.firstIndex { $0.id == s.device?.id }, step: 71,
                descriptions: devices.map(\.name)
            ) { index in
                let target = devices[index]
                if target.id != s.device?.id, s.devices.contains(target) { s.switchDevice(target) }
            }.id(devices.map(\.id))
        }
        Menu {
            if s.devices.count > 1 {
                Section("已连接") {
                    ForEach(s.devices) { device in
                        Button(device.name) {
                            if s.preview != nil || s.device != device { s.switchDevice(device) }
                        }
                    }
                }
            }
            Button("重新检测鼠标") { s.refresh() }.disabled(s.scanning)
            Divider()
            Section("机型预览") {
                ForEach(s.library.models) { model in
                    Button(model.name) { s.showModel(model.id) }
                }
            }
            Divider()
            Button("管理机型…") { s.openSettings(.library) }
            Button("导入机型…") { s.importMouse() }
            if let id = s.definition?.id { Button("导出当前机型…") { s.exportMouse(id) } }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "computermouse")
                Text("机型").fontWeight(.medium)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }.padding(.horizontal, 12).frame(height: 32).background(Color.inset, in: Capsule())
        }.panelMenu().fixedSize().accessibilityLabel("切换、预览或管理鼠标机型")
    }
}

private struct OfflineMouse: View {
    @ObservedObject var s: AtlasState
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "computermouse").font(.system(size: 48, weight: .light))
                .foregroundColor(.wire).accessibilityHidden(true)
            Text(s.scanning ? "正在识别鼠标" : (s.sleepingReceivers > 0 ? "仅检测到接收器" : "未连接鼠标"))
                .font(.title2.weight(.semibold))
            if s.scanning {
                ProgressView().controlSize(.small)
            } else {
                Text(s.sleepingReceivers > 0 ? "移动鼠标以唤醒设备。" : "接入鼠标后会自动载入配置。也可以先预览机型。")
                    .foregroundColor(.low)
                HStack(spacing: 12) {
                    Button("浏览机型库") { s.openSettings(.library) }.controlSize(.large)
                    Button("重新检测") { s.refresh() }.primaryAction().controlSize(.large)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
