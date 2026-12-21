import SwiftUI

struct DeviceDetails: View {
    @ObservedObject var s: AtlasState
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("设备详情").font(.headline)
            if let device = s.device {
                detail("设备名称", device.name)
                detail("接口", device.transport + "  /  " + device.nameSource)
                detail("VID / PID", String(format: "%04X : %04X", device.vendorID, device.productID))
                detail("HID 按键容量", device.reportedButtons.map { String($0) } ?? "未报告")
                if !s.showingPreview, let dpi = s.lastResolution { detail("当前分辨率", "\(dpi) DPI") }
                if !s.showingPreview, let battery = s.lastBattery { detail("鼠标电量", battery.descriptionText) }
                if !s.showingPreview, let bank = s.lastProfile { detail("板载配置", "\(bank)") }
                if device.isG502X { detail("实体布局", "9 个 G 键 + 2 个滚轮侧倾键") }
                if device.isG304 { detail("实体布局", "6 个按键，含滚轮按压") }
                if !s.isBuiltin, let model = s.definition { detail("机型配置", model.name) }
                if s.preview != nil { detail("预览机型", s.heading) }
            } else {
                Text(s.preview == nil ? "未检测到外接鼠标。连接后可查看设备详情。" : "未检测到外接鼠标，当前展示预览模型。")
            }
            if s.device != nil {
                detail("输入监控", s.canRequestInput ? "未授权 · 可使用窗口测试" : "已授权")
            }
            Divider()
            Text("HID 容量来自设备或接收器，可能大于实体按键数。线框按机型匹配，尺寸为参考值。功能栏优先显示自定义动作，再显示读到的板载设置或参考默认值。")
            Text("测试只在本应用位于前台时工作。窗口事件可能来自其他指针设备。接收器支持时会显示 DPI 和配置变化，设备状态不能唯一确定实体键。机械开关可能没有系统事件。")
        }.font(.system(size: 13)).foregroundColor(.ink).lineSpacing(3).frame(width: 300).padding(21)
    }
    func detail(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Color.sub)
            Spacer()
            Text(value).font(.system(size: 12, weight: .medium, design: .monospaced))
        }
    }
}
