# Kumo

<img src="Previews/AppIcon.png" width="88" align="right" alt="Kumo 键盘与鼠标图标">

Kumo 是一款 macOS 鼠标与键盘工具。点按三维模型上的按键即可修改映射。你还可以查看鼠标电量和 DPI，为不同应用调整滚轮手感，或展开机械键盘，试听线性轴与段落轴。

[下载 Kumo v1.6.1 · Apple 芯片](https://github.com/DrinkaiLee/Kumo/releases/download/v1.6.1/Kumo-v1.6.1-macOS-arm64.zip) · [红轴与茶轴试听（MP4）](https://github.com/DrinkaiLee/Kumo/releases/download/v1.4.0/Kumo-MX.mp4) · [键盘操作](#键盘) · [机型格式](Skills/kumo-add-mouse/references/format.md) · [非商用许可](#许可与致谢)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Previews/Kumo-Dark.png">
  <img alt="Kumo 的 G502 X LIGHTSPEED 三维线框与按键布局" src="Previews/Kumo.png">
</picture>

[浅色外观](Previews/Kumo.png) · [深色外观](Previews/Kumo-Dark.png) · [滚动设置](Previews/Scroll.png) · [未连接鼠标时预览机型](Previews/Offline.png)

## 工作区

从 v1.5.0 开始，键盘和鼠标共用一张画布。应用图标和菜单栏图标也同时呈现两种设备。

- **设备** 在顶部切换键盘与鼠标。左侧编辑功能，右侧查看模型。点左上角边栏按钮或按 ⌃⌘S 放大画布，键盘和鼠标分别记住本次打开期间的边栏状态。
- **设置** 点右上角齿轮或按 ⌘, 打开通用、鼠标配置、键盘、机型库和隐私与安全。点「完成」或按 Esc 返回原页面。
- **视角** 画布底部可以切换视角、缩放和复位。点问号可查看手势与快捷键。

## 从这里开始

1. 在装有 Apple 芯片的 Mac 上使用 macOS 13 或更高版本。解压发布包，将 **Kumo.app** 放到「应用程序」后打开。发布包采用本机临时签名，未经 Apple 公证。也可以[从源码构建](#构建与检查)。
2. 连接鼠标，在「按键布局」里点选线框或按键行。支持的接收器会自动显示电量和 DPI。要核对实际输入，点「测试按键」，把指针放到画布上。
3. 要启用全局映射和平滑滚动，请按应用提示在「隐私与安全」中授权。只看模型或查看支持的接收器读数无需启动按键测试。

界面默认跟随系统外观，也可在「设置 → 通用 → 主题」中选择「亮色」或「暗色」。在 macOS 26 及以上版本，视角、显示和缩放工具使用 Liquid Glass。截图使用离线示例数据和静态材质。另有 [v1.0 鼠标操作演示（MP4）](https://github.com/DrinkaiLee/Kumo/releases/download/v1.0/Kumo-v1.0.mp4)。

## 新增鼠标

在「机型 → 导入机型」或「设置 → 机型库」选择 `.kumo.json` 文件。也可以按 ⌘O。导入后若匹配在线设备会切到对应的实机，否则进入模型预览。点击「返回当前设备」结束预览。未连接鼠标时，可直接从左侧机型库选择模型，点「结束预览」返回。通过机型库的省略号菜单可导出或移除自制机型，内置机型受保护。

- 从 [五键示例](Examples/orbit-five.kumo.json) 开始。示例名为 Orbit Five，是虚构的五键鼠标，另有滚轮上下两个方向。它的匹配规则留空，不会覆盖已连接鼠标。
- 文件保存硬件匹配、毫米尺寸、模型、按键位置、默认功能和输入编号。自定义快捷键和按应用规则单独保存在本机。导入不会写入鼠标固件。外部机型支持系统标准 HID 键和滚轮，厂商私有协议仍需驱动支持。
- 导入的副本保存在 `~/Library/Application Support/Kumo/Mice`。重复编号会请求替换确认。移除机型将这个副本移入废纸篓，不会删除原始文件。
- 参考 [格式指南](Skills/kumo-add-mouse/references/format.md)、[JSON Schema](Design/kumo.schema.json) 和 [两款内置机型](Sources/Kumo/Mice)。数据可用参数化截面和局部面板表示，也可以保存显式网格。未确认的 VID、PID 或按钮映射不要用猜测补齐。
- 在 Codex 中使用 [`$kumo-add-mouse`](Skills/kumo-add-mouse/SKILL.md) 可从照片和尺寸生成并检查机型。可直接说「用 $kumo-add-mouse 把这款鼠标做成可导入机型，并检查五个视角」。

[示例预览](Previews/OrbitFive.png) · [通用设置](Previews/Settings.png) · [机型库](Previews/Library.png)

## 常用操作

![菜单栏图标在浅色和深色背景下的效果，依次为运行、暂停和待授权](Previews/StatusMenu.png)

- 窗口右上角的「鼠标优化」统一控制所有鼠标的按键映射与平滑滚动。首次使用默认开启，旁边的文字显示实际运行状态。单独停用某款鼠标请在「设置 → 鼠标配置」中关闭「启用此鼠标的配置」。
- 在「设置」和「滚动调节」页，请直接点按开关或复选框。点击标题、说明和旁边的空白处会保留当前设置。
- 点主窗口左上角的红色关闭按钮或按 ⌘W，Kumo 会结束按键测试，从程序坞隐藏，只保留菜单栏中的键鼠图标。设备识别和已启用的「鼠标优化」继续在后台运行。点黄色按钮最小化时，程序坞图标保留。
- 在菜单栏选择「打开 Kumo」或「设置…」可恢复主窗口和程序坞图标。即使开启「主窗口打开时隐藏菜单栏图标」，关闭主窗口后也会显示菜单栏入口。要完全退出，请选「退出 Kumo」或在主窗口按 ⌘Q。
- 主窗口按普通应用窗口参与桌面切换。授权引导只在 Kumo 和系统设置之间保留，切换到其他应用后自动关闭。

连接鼠标并轻动一下，应用自动匹配机型。点击画布右上方的「机型」可直接预览 G502 X LIGHTSPEED 或 G304，也可以在菜单栏「机型」中切换。选择「跟随当前设备」恢复自动匹配。右上角可以切换已连接的鼠标并刷新设备。两只鼠标分别保留各自的滚动、动作和应用规则。预览不改变鼠标实际配置。

没有检测到鼠标时，画布显示「未连接鼠标」。如果仅识别到接收器，界面会提示移动鼠标唤醒设备。侧栏「可用机型」列出可以预览的模型，连接状态以实际检测结果为准。

- 上下拖动时朝向你的模型表面跟随指针。左右拖动旋转，滚轮向上放大、向下缩小，也支持触控板捏合缩放，按住 Shift 拖动平移。双击画布或按 ⌘0 复位。
- 整个窗口共用模型画布的背景，左侧栏悬浮显示。在「设置 → 通用 → 玻璃透光度」调节全窗透光度，默认值为 10%。之前手动保存的数值会保留，点击「恢复默认」可回到 10%。从最左端向右拖动，窗口底色和侧栏逐步变淡，最右端仍保留部分系统模糊。开启降低透明度或增强对比度后，Kumo 会优先使用实色背景。
- 顶部中央切换「键盘 / 鼠标」。画布下方集中放置视角、缩放和复位，右上角切换已连接的鼠标。各组分页支持点按与横向拖动。切到键盘页时，鼠标优化继续运行，按键测试与快捷键录制会结束。
- ⌘1 至 ⌘5 切换立体、俯视、左侧、右侧和底面。点左侧列表的 G4、G5 会定位到左侧，G6 会定位到相应机型的拨片或 DPI 键，点电源会切换到底面。
- 启动时，一条线会展开成当前鼠标的轮廓，逐步显出线框并移入画布。点击画面或按 Esc 可跳过。开启系统「减少动态效果」时直接进入主界面。从菜单栏重新打开窗口不会重播。
- 切换机型时，当前轮廓收成一条线，再展开为新机型，侧栏同步切换。连续选择多个机型时以最后一次选择为准。直接拖动模型可结束过渡，开启「减少动态效果」可跳过动画。
- 默认开启网格和透视。按 ⌘L 切换引线和编号。取消选择并关闭「标注」「网格」「透视」可查看纯边线。网格显示曲面结构线，透视显示被遮挡的边。
- 点击「测试按键」后在画布内试按，退出时点「结束测试」或按 Esc。测试期间暂停拖动与缩放。结束测试会释放按键测试使用的监听器。

[纯线框](Previews/Edges.png) · [俯视](Previews/Top.png) · [左侧](Previews/Thumb.png) · [底面](Previews/Base.png)

[G304 立体](Previews/G304.png) · [俯视](Previews/G304-Top.png) · [左侧](Previews/G304-Thumb.png) · [底面](Previews/G304-Base.png)

## 哪些按键能检测到

[按键测试示意图](Previews/ButtonTest.png) 使用模拟按键和 DPI 样本。

- 选中实际连接的设备，在「按键布局」点「测试按键」，将指针移到线框画布内逐个试按。高亮保留至少 160 毫秒，松开后保留勾选。顶部按当前机型累计识别进度。点「清空记录」可重新测试，已有按键映射与位置标注不变。
- G502 X 合计 13 项，G304 合计 8 项，均含上下滚动。左右侧倾会切到滚轮页。滚轮模式和电源是机械开关，不纳入计数。
- 前台测试合并窗口输入、标准 HID 与所选接收器的物理通知。硬件声明支持某个按键时仍会接收窗口反馈。只有确认来自同一接收器且匹配板载功能的快捷键才能转成按键提示。普通键盘的同名快捷键不会用于猜测。
- 「硬件直读」表示专用接口已应答，能否逐键上报取决于设备固件。「窗口事件」表示当前主要依靠前台窗口。需要直接读取标准 HID 或区分多只鼠标时，可在「设置 → 隐私与安全」单独允许输入监控。B6 等未知编号可用「标注」指定实体位置，仅影响测试高亮。
- 型号下方会显示当前鼠标通过 LIGHTSPEED 接收器上报的电量。G502 X 支持百分比，使用四档电量的 G304 会标注「约」，点右上角的设备详情可查看精度和充电状态。未收到有效数据时隐藏电量。可见窗口每分钟查询一次，充电时每 20 秒查询一次。菜单栏显示上次读取的电量。
- 使用支持的接收器时，鼠标型号下方还会显示 DPI 和板载配置，切到滚动页或设置页仍可查看。窗口显示时约每秒只读查询一次，前台测试时约每 200 毫秒一次。退出测试后保留读数并恢复普通刷新。窗口隐藏、最小化或关闭时暂停查询，切换设备时清空上一台设备的读数。数值变化无法确定由哪颗按键触发。
- G304 有 6 个可编程按键，含顶面的 DPI 键。G305 使用同一套外形布局。未连接对应鼠标时，预览模式不会将其他型号冒充为 G304 进行测试。

## 首次启用

1. 若顶部显示「待授权」，点「去授权」。在 macOS 27.3 上，Kumo 每次运行只在首次点击时发起一次系统请求。系统没有直接显示确认界面时，Kumo 会打开对应的设置页。最终授权由你确认，引导浮窗在检测到授权后自动关闭。
   - macOS 27.3 的「系统与App保护覆盖」页只支持从系统菜单选取应用。点列表下方的 **＋**，在「最近请求」中选 **Kumo.app**。若没有该项，点「选取App…」查找 Kumo。请先阅读系统提示，按需决定授权范围。[Apple 的权限变更说明](https://developer.apple.com/news/?id=oqng0zjk)
   - 旧版系统的「辅助功能」等支持添加文件的页面可以尝试拖入浮窗中的 Kumo 图标。若系统未接收，请点 **＋**，选取「应用程序」中的 Kumo。应用被列出后，仍需确认权限。
2. 若另一款滚动工具仍在运行，点「退出旧工具并启用」才会尝试切换。切换失败会尝试恢复原工具。旧软件和旧配置均保留。
3. 若检测到旧版登录项，确认「替换登录项」可先注册 Kumo，成功后再移除匹配到的旧登录项。若系统需要批准或没有检测到旧登录项，可在「系统设置 → 通用 → 登录项与扩展」中核对并关闭原工具的自动启动。两套工具同时运行时，「鼠标优化」会自动暂停。
4. 断开、睡眠或权限变化都不会覆盖手动暂停的选择。需要恢复时再打开顶部开关。
   如果运行中的事件监听暂时中断，Kumo 会先尝试恢复受影响的监听。若端口失效，顶部会显示「等待重试」，随后自动重新建立监听。为避免连续重启影响操作，每分钟最多尝试自动恢复三次。也可点击「重试」立即尝试一次。若显示「待授权」，请先完成系统授权。
5. 需要检测更多实体按键或区分多只鼠标时，可在「设置 → 隐私与安全 → 输入监控」点「去授权…」，拖入 Kumo 或点 **＋** 手动添加，按系统提示单独授权。未启用时仍可查看模型、编辑配置、手选快捷键和试滚。
6. 在「设置 → 通用」开启「登录时启动」。若已安装 Kumo，请从「应用程序」中的副本操作。若系统要求批准，点「打开登录项…」并允许 Kumo。若提示旧副本占位，在系统「登录时打开」列表中只移除已失效的 Kumo，再回到应用开启。

## 按设备配置

- 检测到接收器后查询实际配对的型号。读数来自当前接收器，DPI 与板载配置可以分别返回。这里只显示设备返回的状态，软件配置单独存储。点击刷新可以更新读数。
- G502 X 和 G304 同时连接时，窗口顶部可以直接切换。配置按厂商、产品编号和设备名保存，同型号同接口的鼠标共用一份配置。拔插会重新识别，手动预览不会写入已连接鼠标的配置。
- 鼠标优化根据事件的设备来源选择配置。窗口里选中的是正在编辑的设备。多鼠标时先匹配系统的发送者编号，已授权时可结合相应的硬件事件时间进行匹配。无法可靠归属的输入保留原行为。键盘触发的绑定跟随最近匹配的鼠标配置。
- 新鼠标从「所有应用」开始，沿用兼容的全局滚动设置、快捷键和按键映射。其他工具的应用规则和「仅对列表内的应用生效」开关不会自动复制。需要一起迁移时，在「设置 → 鼠标配置」点「重新导入配置」。导入和恢复默认值都会先确认，只替换当前鼠标的软件配置。
- 发布包中的鼠标资源只包含机型定义和通用模型。每台 Mac 上的个人按键、应用规则和排除列表单独保存在本机，更新不会清空这些配置。

## 键盘

![MacBook Air 内置键盘与按键映射](Previews/Keyboard-Air.png)

点顶部「键盘」，再选「MacBook 内置键盘」或「外接键盘」。点机型名称旁的下箭头切换具体型号。两组分别记住本次会话选中的模型。机型旁的「本机」和「已连接」表示识别结果，「预览」表示可查看的模型。手动选择模型不会连接设备或更改修饰键。

| 类型 | 可选机型 | 主要差异 |
| --- | --- | --- |
| MacBook Air | 13、15 英寸，另有 13 英寸 M1 版 | 键区与掌托比例、功能键高度 |
| MacBook Pro | 13、14、16 英寸 | 13 英寸显示 Touch Bar，14 和 16 英寸显示整排功能键和两侧扬声器 |
| MacBook Neo | 13 英寸 | 按锁定键版本绘制 |
| 妙控键盘 | 紧凑版、带数字小键盘版，各有锁定键和触控 ID 版本 | 78 或 109 个键位，后者包括 F13 至 F19、导航区与数字区 |
| 通用外接键盘 | 104 键机械键盘 | 支持轴体试听、分层和电路板视图 |

[MacBook Pro 俯视图](Previews/Keyboard-Pro.png) · [仅查看键区](Previews/Keyboard-Keys.png) · [紧凑型妙控键盘](Previews/Keyboard-Magic.png) · [带数字小键盘的妙控键盘](Previews/Keyboard-Numeric.png) · [机械键盘](Previews/Keyboard.png)

默认根据 [MacBook Air](https://support.apple.com/en-us/102869)、[MacBook Pro](https://support.apple.com/en-us/108052) 等机型标识选择内置键盘。外接妙控键盘结合厂商、名称和[产品编号](https://github.com/torvalds/linux/blob/master/drivers/hid/hid-ids.h)识别。设备未被识别时可手动选择最接近的机型。

当前按美式 ANSI 配列建模，采用 Apple 公布的[机身尺寸](https://support.apple.com/en-us/126320)和[妙控键盘紧凑版](https://support.apple.com/en-us/121954)、[数字小键盘版](https://support.apple.com/en-us/121953)外形尺寸。键帽、触控板、扬声器孔及壳体细节为示意。点「掌托」可收起掌托和触控板，放大键区。地球键、锁定键和触控 ID 由系统管理，Touch Bar 仅作展示。左侧计数只包括可自定义键位。

拖动旋转，按住 Shift 拖动平移，滚轮或双指捏合缩放。双击或按 ⌘0 复位，⌘L 切换键帽字符。使用 104 键机械键盘模型时，按住 ⌥ 再点图中的 Num、Caps Lock 和 ScrLk 可预览右上方三盏灯，灯光仅作演示，不会改变系统状态。

### 自定义按键

点按键帽（机械键盘请先收起「整机」分层），选择动作、录制快捷键或指定打开目标，点「保存」后用实体键盘触发。录制只接收编辑窗口中的一次按键，按 Esc 取消。已设置的键帽带薄荷绿色底和短横标记，隐藏字符时仍可见。左侧「按键映射」可按名称搜索，也可展开按键分区。点「已自定义」中的键位可修改或恢复默认。若显示「待授权」，点它前往对应的系统设置，完成授权后 Kumo 会重新检查。

正式版需要辅助功能与输入监控授权。同一套映射适用于 Mac 内置和外接键盘，按 macOS 实际收到的键位识别，独立于鼠标配置。单按普通键会替代原功能，配合 ⇧、⌃、⌥、⌘ 的组合键保留原用途。修饰键单独轻按松开时触发，Caps Lock 切换时附加动作。功能键和特殊按键能否触发取决于键盘固件和系统设置，例如 PrtSc、ScrLk、Pause 对应 F13、F14、F15。

Kumo 在编辑按键、录入快捷键、操作应用内对话框或文本框以及系统安全输入期间暂停映射。未设置动作时不启动键盘映射监听。配置仅保存在本机，编辑预览版使用独立配置，不执行系统映射。

### 按压与试轴

Apple 键盘使用短键程按压反馈。试听与机械结构菜单仅在「外接键盘 → 全尺寸机械键盘」下显示。

[查看七层结构](Previews/Keyboard-Stack.png) · [单轴拆解](Previews/Switch.png)

在「整机」或「轴体」页按住 ⌥ 点按不同键位，可以连续试轴。按住鼠标时键帽、轴芯和长键卫星轴一起下沉，松开后回弹。展开整机后可直接点按键帽和轴体试听。左侧「机械轴」可切换轴体，点「试听」可用同一个 A 键对比按下和回弹声。扬声器按钮可静音，设置会保留。

线性轴使用 Cherry MX 红轴录音，段落轴使用 Cherry MX 茶轴录音，两组均为 ABS 键帽。按下和回弹分开播放，长按时松手才会响起回弹声。空格、回车和字母键能听出差别。两套录音均覆盖 104 个键位，部分键位共用样本。只有试按模型时才播放声音，日常使用实体键盘时保持安静。

### 结构与视角

键盘和鼠标都支持 ⌘1 至 ⌘5 切换立体、俯视、左侧、右侧和底面。点选时从当前角度平滑旋转，可随时重新选取视角或直接拖动接手。键盘立体图使用轻微透视，俯视图保留等距键位。底面按通用机械键盘示意绘制。切换设备时两个页面短暂交叠，各自保留视角与缩放。打开系统的「减少动态效果」会关闭页面和视角过渡。

在键盘右上方切换结构。整机、轴体和电路板保留同一观察角度及缩放，单轴拆解单独记忆视角。线性轴以琥珀色标示，段落轴以蓝色标示。轴体和电路板共用取景范围，切换时原位淡入淡出。

- **整机** 点击「展开」后，键帽、上盖、轴体、定位板、电路板、底座和下板沿装配方向逐层分开。立体视角显示部件名称。展开时仍可拖动旋转和缩放，点击「收起」会恢复原来的观察角度、平移和缩放。动画中途也可以反向操作。
- **线性轴与段落轴** 在边栏底部切换。隐藏边栏后，选项会移到画布上方。单轴拆解的立体视角提供触脚侧面放大图，线性轴的触脚是连续斜面，段落轴的触脚有凸起。轮廓参考[轴芯与簧片接触原理](https://www.theremingoat.com/blog/beginners-guide)，示意图仅用于观察结构，不代表实测压力曲线。
- **轴体** 显示 104 颗十字轴、定位板和 8 组长键卫星轴。点按轴体打开单轴拆解，选择底面可观察定位柱和引脚。
- **电路板** 显示对应的安装孔、焊盘、二极管、主控和接口。正面显示行走线，底面显示列走线。矩阵按 [QMK 扫描原理](https://docs.qmk.fm/how_a_matrix_works) 示意绘制，仅供结构观察，未做电气或生产验证。
- **单轴拆解** 可旋转查看上盖、十字轴芯、复位弹簧、金属簧片、底座与引脚。切到立体视角后按 ⌘L 显示或隐藏标注。部件参考 [MX 机械轴结构](https://www.cherry.de/en-gb/company/news/cherry-blog/article/cherry-mx-switches-at-a-glance)，具体尺寸和间隔为通用示意。

### 键盘 Mac 模式

键盘页右上角的「Mac 模式」开关与「设置 → 键盘」同步，默认开启。点击圆形问号查看说明，点击标题不会改变开关。连接非 Apple 的 USB 或蓝牙外接键盘后，Kumo 会分别交换左侧和右侧的 ⌥ Option 与 ⌘ Command。内置键盘、识别为 Apple 的外接键盘和已知的罗技游戏鼠标接收器保持原布局。此功能独立于「鼠标优化」，切换或拔掉鼠标不会改变键位。

部分第三方键盘也会报告 Apple 的厂商编号，Kumo 会结合制造商和产品名称识别。设备信息无法可靠反映键盘自身的 Mac 模式。如果键盘已经在硬件上交换了键位，请在设置中单独关闭该型号的开关，避免交换两次。此选择会保存在本机，同型号键盘下次连接时沿用。

Kumo 使用 [macOS 的键盘映射接口](https://developer.apple.com/library/archive/technotes/tn2450/) 单独设置每个键盘。检测到已有映射占用这些修饰键时会跳过该设备。关闭开关或正常退出时，Kumo 会移除自己添加的映射。若意外退出后键位仍未恢复，可重新打开 Kumo 并关闭开关，或断开并重新连接键盘。

## 直接编辑按键布局

[鼠标布局](Previews/Kumo.png) · [G502 X 滚轮](Previews/G502-Wheel.png) · [G304 滚轮](Previews/G304-Wheel.png) · [滚动](Previews/Scroll.png) · [设置](Previews/Settings.png)

1. 在画布右上角切换设备，在左侧「按键布局」顶部选择应用范围。悬停时列表与模型联动高亮，移开后高亮消失。点按键名称可在模型上定位，点右侧「当前功能」即可选择动作。点击模型按键也会打开对应的布局页面，此时可点侧栏底部的「自定义」。
2. 可以从动作库选择系统功能，也可以设置快捷键、应用、文件或脚本。选择动作后点「保存」。仅绑定自己信任的脚本。滚动四方向是瞬时动作，不能用作需要持续按住的修饰键。
3. 蓝色功能名表示软件自定义。点所在行的 ↺ 恢复该键的原有行为。「全部重置」只针对当前鼠标和当前应用范围的这些按键，保留快捷组合、滚动参数和其他应用的独立配置。恢复按键原有行为会使用当前板载配置，其内容可能与出厂值不同。
4. 更改左右键后，按住 **⇧ Shift + ⌥ Option** 再点按或拖动可临时恢复原有操作。Kumo 自身窗口保留系统点按行为，便于撤销设置。
5. 在「按键布局」和「滚动调节」里用 + 添加应用或可执行文件。两个页面的规则可以分别继承或自定。在继承状态保存单键操作会为该应用创建独立按键设置。「排除整项」同时关闭该应用的滚动和按键增强。「设置 → 鼠标配置」中的「仅对列表内的应用生效」会让未列出的应用保留原行为。

## 罗技专用按键

- G502 X LIGHTSPEED 的 9 个 G 键、左右侧倾、上下滚动共 13 个动作。G304 的 6 个键和上下滚动共 8 个动作。电源和滚轮模式为机械开关，布局中仅显示位置。
- 连接后读取当前板载键表，依次显示软件自定义、实际板载设置或参考默认值。按 ⌘R 可重新读取。[专用通知接口](https://openlogi.org/hidpp/features/x8110-mouse-button-filter) 的位图按机型解码，参考 [G502 X 的实测槽位](https://github.com/AprilNEA/OpenLogi/pull/2230) 和 [G305 的实测槽位](https://github.com/AprilNEA/OpenLogi/pull/2634)。仍需在目标设备上逐键确认。
- 用户态驱动按 USB 位置和设备注册号区分接收器。仅在启用专用键动作或前台按键测试时临时订阅设备通知，不安装内核扩展，不切换鼠标工作模式，不写入板载存储。普通鼠标键和滚轮仍用系统事件处理。
- 处于板载模式时，设备内部执行的 DPI、配置切换等功能可能与软件动作同时发生。对已确认来源、功能及对应自定义动作的部分键盘快捷键，程序会过滤重复响应。无法可靠识别来源时，原始输入仍会保留。设备是否为每个按键发送通知要通过实际按压确认。

## 滚动

- 开启「鼠标优化」后，动作库、按键布局、滚动和设置列表会使用当前鼠标的滚动参数。列表内不会执行绑定给滚轮方向的快捷键。模型画布保留滚轮缩放，录制快捷键和测试按键期间保留原始输入。
- 可分别调整横向与纵向的平滑及反向开关，拖动滑块或输入步长、速度、持续时间与停止阈值。支持模拟触控板及屏幕帧率校正。触控板模式优先使用本机内置触控板，无法找到兼容触控板时仍可正常滚动，但依赖触控板身份的 iPhone 镜像适配不生效。「试滚一格」在应用内估算位移。
- 滚轮快捷键位于滚动页底部，默认按住 ⇧ 横向滚动、⌥ 加速、⌘ 暂停平滑。兼容处理随引擎自动生效。可保留 ⌃ 给文档缩放功能。
- 启用「鼠标优化」后，从「滚动调节」、「设置 → 鼠标配置」或菜单栏打开「滚动监视器」即开始采集。手动暂停后切换窗口会保留暂停状态。关闭监视器会停止采集并清空记录，再次打开会开始新一轮采集。前台按键测试期间暂停执行自定义动作。

## 设备范围与数据

- G502 X LIGHTSPEED 与 G304 配有专用模型。相近版本的细节可能不同。其他机型使用通用布局。未确认在线的接收器不会被当作独立鼠标。没有连接设备时可从「模型预览」查看外形。
- 罗技接收器 046D:C547、C53F、C539 不能单独确认鼠标型号。程序查询 HID++ 设备名，直连时可识别 046D:C098。约每 3 秒检查设备变动，通常每 60 秒复核接收器身份，有未响应接收器时约每 12 秒重试。休眠时移动鼠标后按 ⌘R。
- G502 X 的 9 个 G 键加滚轮左右侧倾共 11 键，另有上下滚动，共 13 个可编程动作。接收器声明的 16 代表 HID 按键位容量。按键布局展示当前有效功能。固件自行处理且未上报的按键无法直接录制。
- 启用「鼠标优化」后，应用会在本机处理滚轮、附加按键和快捷键事件，按配置执行对应动作。系统权限和设备支持情况会影响硬件专用按键的可用性。设备操作可以离线使用。手动检查更新时，Kumo 请求 GitHub 的公开发布信息，不上传设备、按键映射或个人配置。用户设置的外部动作受目标程序控制。
- [G502 X LIGHTSPEED](https://www.logitechg.com/zh-cn/shop/p/g502-x-wireless-lightforce) 与 [G304 LIGHTSPEED](https://www.logitechg.com/zh-cn/shop/p/g305-lightspeed-wireless-gaming-mouse) 的名称使用接收器返回的无线型号。LIGHTSPEED 指无线连接技术。

## 几何来源

G502 X 依据[罗技产品图库及三维展示](https://www.logitechg.com/en-us/shop/p/g502-x-wireless-lightforce)的俯视、左右侧、后视和斜视图构建分段曲面，并参考[官方规格](https://support.logi.com/hc/en-ch/articles/7639086777111-Specification-G502-X-LIGHTSPEED-Gaming-Mouse)和[按键图示，第 7 页](https://www.logitech.com/content/dam/support/g-mice/g502-x-plus-and-g502-x-lightspeed/user-manual/g502-x-plus-and-g502-x-lightspeed-web-qsg-ap.pdf#page=7)。标称长、宽、高分别为 131.4、79.2、41.1 毫米。各零件及轮廓为目视拟合，适合按键定位，不用于加工。程序包中没有官方模型或产品照片。

G304 参照[罗技规格](https://support.logi.com/hc/en-au/articles/360023303474-G304-LIGHTSPEED-Wireless-Gaming-Mouse-Technical-Specifications)、[G304 实物图库](https://www.logitechg.com/en-in/shop/p/g304-lightspeed-wireless-gaming-mouse)和[G305 多视角展示](https://www.logitechg.com/en-gb/shop/p/g305-lightspeed-wireless-gaming-mouse.910-005282)独立构造。长、宽、高约 116.6、62.15、38.2 毫米。两款模型均以分段曲面近似实物，未附带厂商资产。

内置模型由 [离线建模源文件](Design/MeshSources) 生成，程序运行时直接从机型配置读取。修改内置几何后先执行 `./Design/MeshSources/bake.command` 再构建。自制机型不需要编译。`Geometry.swift` 构建可拾取的曲面。`Projection.swift` 用正交投影和深度缓冲确定遮挡与按键归属。`Drawing.swift` 只把轮廓和选定的边绘制到画布。切换视角时重新投影，无预渲染贴图。

## 代码结构

SwiftPM 将纯逻辑、macOS 硬件访问、应用宿主分成三个目标。依赖方向为 `Kumo → AtlasHardware → AtlasCore`，应用也可以直接使用纯逻辑。

| 位置 | 职责 |
| --- | --- |
| [AtlasCore](Sources/AtlasCore) | 机型、增强启动条件、按键去重与短按反馈。无设备访问和图形界面依赖 |
| [AtlasHardware](Sources/AtlasHardware) | 设备枚举、发送者归属、HID 监听、接收器能力快照、通知会话和重连 |
| [Catalog](Sources/Kumo/Catalog) | 机型匹配、格式校验、几何读取、用户机型库与缓存 |
| [Application](Sources/Kumo/Application) | 主窗口、菜单栏、系统生命周期、增强运行状态与输入引擎连接 |
| [Model](Sources/Kumo/Model) 和 [Profiles](Sources/Kumo/Profiles) | 展示状态、按键布局、设备配置、按应用规则和旧配置迁移 |
| [UI](Sources/Kumo/UI) | 线框投影与拾取、按键编辑器、滚动、权限和设置面板 |
| [Engine](Sources/Kumo/Engine) | 事件拦截与派发、按键动作、滚动插值和兼容处理 |
| [Diagnostics](Sources/Kumo/Diagnostics) | 命令行诊断、离线自检和预览，均不启动全局增强 |

[WorkspaceNavigation](Sources/Kumo/Model/WorkspaceNavigation.swift) 统一处理设备、边栏和设置间的切换。设备页面和鼠标分页共用 [WorkspaceDeck](Sources/Kumo/UI/WorkspaceDeck.swift)，保留视角与滚动位置，离开页面即停止响应输入。视角更新独立于按键列表。[KeyboardIndex](Sources/Kumo/Model/KeyboardIndex.swift) 与三维模型共用 ANSI 键位标识。

## 检查更新

在「设置 → 通用 → 软件更新」点击「检查更新」。Kumo 只在手动检查时查询 [GitHub 正式版](https://github.com/DrinkaiLee/Kumo/releases/latest)。找到适用的签名更新后，点击「下载并安装…」，在更新窗口确认。安装时会退出并重新打开 Kumo。个人配置会保留，macOS 可能要求重新确认系统权限。

从 v1.6.1 开始，Kumo 直接查询 GitHub 的最新正式发布页。只有在发现更高版本时，才会检查更新清单和安装包的可用性。这些请求只读取响应头，不消耗 GitHub REST API 的匿名查询额度，也不需要 GitHub 账号或令牌。编辑预览版仅提供查询和版本说明。更新文件暂时不可用时，仍可从发布页手动下载。

**旧版出现「GitHub 请求次数已达上限」时**，v1.5.0 和 v1.6.0 用户可以等待[当前网络的匿名额度](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)恢复后再点「检查更新」，也可以直接从[最新正式发布页](https://github.com/DrinkaiLee/Kumo/releases/latest)下载 Apple 芯片版 ZIP。完全退出旧版，解压并替换「应用程序」中的 Kumo.app，保留已有配置。v1.4.0 及更早版本需要先手动安装一次。

Sparkle 验证更新清单和压缩包的签名。macOS 另行依据[应用的代码签名身份](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac)识别应用。v1.5.0 至 v1.6.1 的安装包采用临时签名。升级这些版本，或首次转到固定的 Developer ID 签名时，系统可能需要重新确认权限。

**更新后按键映射失效时**，打开 Kumo 的「设置 → 隐私与安全」，只处理显示「去授权」的项目。若「输入监控」中的 Kumo 已开启，先完全退出并重开 Kumo。仍未恢复时，在系统设置中关闭再开启 Kumo 的输入监控，按提示退出并重新打开。如果旧条目仍然无效，只移除「输入监控」列表里的 Kumo，点「＋」重新选择 `/Applications/Kumo.app`。回到 Kumo 查看授权状态。保留其他应用和其他权限。

## 构建与检查

切换主题后，主窗口和辅助窗口立即更新。Kumo 会记住选择，下次启动时开场动画也会使用该主题。选择「跟随系统」可恢复自动切换。使用 Swift 6.2 及以上版本和 macOS 26 或更新的 SDK 构建时，支持的系统会在浮动工具栏和主要操作上使用原生 Liquid Glass。旧系统使用标准材质。构建脚本分别指定 SDK 和最低系统版本，最低支持 macOS 13。

安装 Swift 5.9 或更新版和 macOS SDK 后，双击 `build.command`。首次构建时 SwiftPM 会下载并校验 [Sparkle](https://sparkle-project.org/documentation/) 2.11.0。脚本默认在本目录进行本机临时签名，未做 Apple 公证。手动安装时请退出旧版，再用新版本替换「应用程序」中的 Kumo。

运行 `./build.command --preview` 会生成 `KumoEditPreview.app`。编辑预览版启动时自动检测实际连接的鼠标。也可在「设置 → 机型库」中手动选择 G304 和 G502 X 示例编辑按键、滚动和应用规则。预览导入的机型保存在 `~/Library/Application Support/KumoEditPreview/Mice/`，与正式版分开。预览会显示键盘识别结果和开关状态，实际键位保持不变。预览不启动驱动，登录启动、菜单栏、滚动监视和系统授权请在正式版设置。

具备有效代码签名身份的开发者可在构建时指定 `KUMO_SIGN_IDENTITY="签名身份的 SHA-1 哈希值" ./build.command`，多次构建保持同一身份和应用标识。显式签名失败时脚本会停止。若打包产物与现有构建完全一致且原签名有效，脚本将保留现有文件。

### 发布在线更新

正式更新使用同一 Apple 开发团队签发的 Developer ID Application 证书，保持标识 `local.mouseatlas.MouseAtlas`。首次配置时，将该团队的 10 位 Team ID 单独写入 `Design/ReleaseTeamID.txt` 并纳入版本控制。运行 `security find-identity -v -p codesigning` 核对本机证书。证书续期后只需更新构建机上的证书指纹，保留团队编号。切换团队可能导致用户需要重新授权。

1. 在 `Design/Info.plist` 中同时递增三段式版本号 `CFBundleShortVersionString` 和整数构建号 `CFBundleVersion`。GitHub 版本比较使用前者，Sparkle 使用后者。
2. 在持有两种签名密钥的发布机上运行 `KUMO_SIGN_IDENTITY="证书的 40 位 SHA-1 指纹" ./Design/package-update.command`。脚本会检查证书与团队、启用强化运行时和安全时间戳，并在打包前验证签名及应用标识。缺失或不匹配时停止，普通本地构建仍可使用临时签名。脚本另用钥匙串账户 `DrinkaiLee.Kumo.updates` 校对应用内的公钥并签署更新。按 [Sparkle 发布指南](https://sparkle-project.org/documentation/publishing/) 妥善保管签名密钥及离线备份，私钥不能提交到仓库或上传至发布页。Apple 公证需[单独完成](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。
3. 创建名为 `vX.Y.Z` 的 GitHub Release 草稿，上传脚本输出目录中的 `Kumo-vX.Y.Z-macOS-arm64.zip`、`appcast.xml` 和 `SHA256SUMS.txt`。保持原始文件名与内容，核对后发布为最新正式版。脚本只生成本地文件。
4. 每次正式更新都在 GitHub 发布。发布后核对最新版本、标签与源码提交，重新下载公开文件，执行 `shasum -a 256 -c SHA256SUMS.txt`，并验证应用能识别新版本和安装包。

### 本地检查

```sh
./build.command
app="./Kumo.app/Contents/MacOS/Kumo"
"$app" --scan
"$app" --diagnose
"$app" --check
"$app" --check-interface
"$app" --validate-profile Examples/orbit-five.kumo.json
"$app" --snapshot "$PWD/orbit.png" --profile Examples/orbit-five.kumo.json --pose iso
"$app" --snapshot "$PWD/preview.png" --pose iso --no-labels
"$app" --snapshot "$PWD/light.png" --fixture g502 --sample-status --appearance light
"$app" --snapshot "$PWD/dark.png" --fixture g304 --sample-status --appearance dark --panel scroll
```

`--check-receivers` 单独测试已连接设备的临时通知通道，立即关闭并比对前后快照。请先退出正在使用该通道的程序。此命令不会模拟按键，也不能替代逐键测试。

键盘截图还可指定 `--keyboard air13`、`air15`、`airM1`、`pro13`、`pro14`、`pro16`、`neo`、`magic`、`magicTouch`、`numeric`、`numericTouch` 或 `mechanical`。搭配 `--keys-only` 可隐藏掌托。

`--check-interface` 在离屏窗口检查原生分页、边栏收放、视口复用和设置返回。用 `--snapshot` 生成预览时可加 `--hide-sidebar` 隐藏边栏，`--workspace keyboard` 切换到键盘，`--panel settings --section library` 查看机型库。

`--snapshot` 可追加 `--device g304` 或 `--device g502` 指定实机，未连接时会报错。`--fixture` 只用于离线测试。`--wheel` 查看滚轮与开关，`--panel scroll` 和 `--panel settings` 选择面板。`--no-grid` 和 `--no-xray` 关闭默认显示的网格和透视。

生成公开演示时可使用 `--snapshot` 配合 `--fixture g502` 或 `--fixture g304`。截图使用默认按键和滚动设置，不读取个人应用规则或本机测试标注。

`--appearance light` 和 `--appearance dark` 仅作用于截图窗口。离屏截图使用静态材质，动态折射和高光需在应用窗口中查看。

`--check` 支持仅安装命令行工具的环境。使用支持 Swift Testing 的工具链（本机 Swift 6.4）时，运行 `swift test --disable-xctest` 可单独验证设备识别、登录项状态、默认启动、手动暂停和多来源按键反馈。内置自检覆盖模型投影、拖动方向、配置读取、插值、按键、通知报文解析及分步缩放。配置测试使用随机临时偏好域，结束即清理。自检不安装全局监听，不发送真实输入。

## 许可与致谢

Keyboard sounds from Mechvibes (https://mechvibes.com)

键盘录音来自 Hai Nguyen 的 [Mechvibes 内置音效包](https://github.com/hainguyents13/mechvibes/tree/7074575c7af03f9ea644e8fee3cdbd564b453a0f/soundpacks/keyboard)。Kumo 对录音做了分段、裁剪、滤波、音量平衡和短淡入淡出，转为单声道并映射到键位。录音及其改编版本单独遵循 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，详见[音频说明](Sources/Kumo/KeySounds/Notice.txt)和[处理脚本](Design/KeySounds/prepare.py)。

© 2026 DrinkaiLee 与贡献者。Kumo 公开源码，采用 [CC BY-NC 4.0 署名－非商业性使用](https://creativecommons.org/licenses/by-nc/4.0/deed.zh-hans) 许可。可以在署名、链接许可并说明改动的前提下进行非商业性分享和改编。此许可不授予商业使用权。完整条款见 [LICENSE](LICENSE)。

输入引擎改编自 Caldis 和贡献者的 [Mos 4.4.1](https://github.com/Caldis/Mos/tree/d482cf5)，沿用 CC BY-NC 4.0。Kumo 重新设计了界面、设备配置及输入路由，并调整了滚动兼容处理。详见[来源与改动](Design/Licenses/Attribution.txt)。各第三方组件分别遵循[原有许可](Design/Licenses/ThirdParty.txt)。本项目与罗技、Apple 和上游项目没有官方隶属关系。
