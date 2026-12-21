# Kumo 机械键盘线框图

默认配列为全尺寸 ANSI 104 键。数字键区上方从左到右依次是 Num Lock、Caps Lock 和 Scroll Lock 指示灯。三盏灯属于机身，分别对应数字锁定、大写锁定和滚动锁定。键距为 19.05 mm，空格键宽 6.25 U。键帽坡度、边框和机身厚度为设计值。

## 生成与预览

在安装了 Swift 工具链的 macOS 上，从 Kumo 项目根目录运行以下命令。

```sh
./Design/Keyboard/render.command
open .build/Keyboard/Kumo-104.html
```

第一个参数可指定输出目录，第二个参数可指定键数。例如 `./Design/Keyboard/render.command .build/Keyboard 108` 会生成带四个媒体键的扩展配列。原有的 `./Design/Keyboard108/render.command` 入口继续可用。

HTML 预览支持切换立体和俯视视角、明暗主题及键帽字符。悬停时显示对应键位。默认点亮 Num Lock，点击图中的 Num、Caps Lock 或 ScrLk 可切换对应指示灯。灯光仅作交互演示，预览不会读取或更改实体键盘的状态。

## 文件说明

- 预览与应用共用 [键盘模型和绘制代码](../../Sources/Kumo/UI/Keyboard)。KeyboardLayout.swift 定义键位尺寸和指示灯位置，生成前检查分区数量、边界、重叠和标识唯一性。
- KeyboardModel.swift 构建三维网格。每个键帽均有独立的面、边和选取锚点。
- `Kumo-104.mesh.json` 使用项目的 MeshData 结构，坐标单位为毫米。`Kumo-104.keys.json` 按相同顺序保存键位数据，以左上角为原点，单位为 U。这两份文件用于键盘功能开发。
- `Kumo-104-angle.svg` 和 `Kumo-104-top.svg` 分别为立体和俯视矢量图，可通过 `data-key` 和 `data-indicator` 定位键帽与指示灯。PNG 提供亮色、暗色和无刻字稿。
