# Reflex 项目 Spec 与沟通记录

这份文件记录项目沟通中的需求、反馈、已确认的决定、交付结果和待验证事项。[VibeKey-PRD.md](../VibeKey-PRD.md) 是功能需求与验收基线。本文件补充后续沟通，按先后顺序保留用户原话。后续沟通如调整已有决定，将新要求追加到记录，并更新对应的执行要求与状态。

## 当前执行要求

| 主题 | 要求 |
| --- | --- |
| 产品身份 | 项目从 VibeKey 演进，工具名称为 Reflex。保留 VibeKey 的原有效用和轻量化特点，避免不必要的重构。 |
| 功能与实施 | 严格按 PRD 的功能要求、架构原则、优先级和验收标准执行。先审计项目和参考项目的功能、源码结构、许可证及技术方案，再实施、测试、修复并构建。 |
| 硬件验证 | 暂无硬件时，用可测试的接口、模拟数据或协议数据样本完成开发，并在验收文档中明确列出仍需真机验证的事项。 |
| DJI 手机版接收器 | 搭配 DJI Mic Mini 2 时，分别验收 USB 录音、HID 按键联动、发射器状态与自动切麦。自动切麦需通过该组合的单发射器和双发射器状态验证。状态不可靠时保持自动切麦关闭，可独立使用已验证的按键映射。 |
| 耳机与按键映射 | 只监听耳机：3.5 毫米耳机口、DJI 接收器、带音频接口的 USB 设备，以及只声明媒体和通话控制的无线设备。键盘、鼠标、遥控器不进入列表。主窗口仅提示已接入的设备。列出系统报告的线控按键，可选择按键生成待配置规则。系统提供可区分的设备标识时，重新连接后沿用该设备的映射。普通 3.5 毫米耳机共用耳机口配置。 |
| 按键和手势层级 | 按物理按键分组，按钮标题下列出该按键的手势规则。新按键先生成一条待配置的单击，额外手势从同一个按键标题旁添加。 |
| 多击窗口 | 通用及逐键设置最低允许 10 毫秒、最高 800 毫秒；默认仍为 200 毫秒，不覆盖已有配置。短窗口防抖须小于识别窗口，避免第二击被吞。10 毫秒不是端到端延迟保证。 |
| 当前麦克风 | 「设置 → 麦克风」实时显示 macOS 默认输入，读取状态无需开启自动切换。DJI 自动切换仍须明确启用。 |
| DJI 备用输入 | 默认使用上次选择的非 DJI 输入，设备不在线时使用可用的内置麦克风。允许固定指定备用输入。耳机插入时由系统改选的临时输入不覆盖已记住的选择。 |
| 交付 | 源码、可运行测试、使用文档、功能对齐清单和可安装的 macOS App/DMG。 |
| 零付费签名与发布 | 本机重用专用自签名证书并检查升级身份。GitHub Actions 独立发布使用临时签名的 Universal 预览版。自用证书与私钥保存在本机钥匙串。 |
| 语言 | 软件及内部界面默认简体中文。支持中英文即时切换，重启后记住语言选择。README 根入口为中文，中文与英文文档页首互链。macOS 系统自带的权限页面按系统语言显示。 |
| 视觉与交互 | 原版 VibeKey 的紧凑原生主窗口是项目参考。主窗口以按键学习、快捷键录制和手势管理为主。语言、DJI 音频及诊断位于原生设置窗口，高级规则设置从对应映射卡打开。 |
| 后续设计 | 所有 Reflex 界面改动遵循用户指定的 [Apple Design Skill](https://github.com/dickwu/apple-design-skill/blob/244c4464ceac61de5aedbf5e406fe4734bade999/SKILL.md)。动手前阅读与 macOS 组件对应的参考文档。设计执行摘要见 [AGENTS.md](../AGENTS.md)。 |
| 应用图标 | 用简洁的几何造型表达物理输入触发系统动作，兼顾小尺寸辨识度。先看预览，经用户确认后再替换应用资源。 |
| 记录 | 持续记录项目相关沟通，包括需求变更、用户反馈、设计决定、已完成的验证和剩余问题。对话中的新约定需要写回项目文件。 |

## 沟通记录

### 1. 以 PRD 实施并交付 Reflex

用户原话：

> 阅读项目根目录下的 `VibeKey-PRD.md`，将其作为本次开发的完整需求基线。
>
> 首先审计现有项目及 PRD 中提及的参考项目，确认功能、源码结构、许可证和技术实现方案，然后制定实施计划并连续完成开发。
>
> 严格遵循 PRD 中的功能要求、架构原则、优先级及验收标准。保留 VibeKey 的原有能力和轻量化特点，避免不必要的重构。
>
> 不要只输出分析或实施计划，需要实际修改代码、执行测试、修复问题并完成构建。
>
> 对于暂时无法进行的硬件验证，使用可测试的接口和模拟数据完成开发，并明确记录待真机验证的事项。
>
> 最终交付完整代码、测试、使用文档、功能对齐清单以及可安装的 macOS 应用。
>
> 同时把这个工具的名字改成 Reflex。

交付结果：

- 将用户提供的 PRD 附件保存在仓库根目录。审计 VibeKey、MicTrigger、MicShift，并固定参考提交，记录许可证以及代码采用方式。
- 交付 Reflex 1.0.0 与 macOS 14+ Universal App/DMG。沿用原 bundle ID 以便迁移旧映射和系统设置，保留 HID 学习、快捷键映射及登录启动。
- 新增多击手势、应用专属映射、动作序列、DJI 双发射器状态监测、默认麦克风回退与异常释放。自动音频切换默认关闭，由用户确认无线与备用输入后启用。
- 初始交付通过 27 项 Swift 测试、34 项 Rust 测试、DMG 挂载、嵌套签名校验及 App/Helper 启动检查。原系统 SwiftPM 存在动态库不匹配，使用隔离的 Swift 6.1.2 工具链完成构建。

### 2. 软件与 README 都默认中文

用户原话：

> 软件整体及内部界面默认使用中文描述，支持切换语言。该逻辑同样适用于 README

交付结果：

- Reflex 1.0.1 默认使用简体中文，提供 English 切换。设置窗口、菜单栏、设备状态、诊断和应用提供的提示随选择更新，重启后保留偏好。
- [中文 README](../README.md) 成为项目首页，页首可切换到 [English README](../README.en.md)。保留 [README.zh-CN.md](../README.zh-CN.md) 作为旧链接入口。
- 通过默认语言、偏好持久化、动态本地化和日志预览测试。累计通过 30 项 Swift 测试和 34 项 Rust 测试。安装包内语言资源及 Apple Silicon / Rosetta 启动检查通过。

### 3. 用户反馈主界面偏离 VibeKey，并指定设计 Skill

用户原话：

> 感觉你这个当前整体的设计已经完全超出了，就是这个之前的 VibeKey 它的整体的 UI 设计。嗯。非常丑，非常丑的。

> https://github.com/dickwu/apple-design-skill
> 你后续整体的设计一定要完全按照这个skill的风格来。

处理决定与交付结果：

- 第一版主窗口将映射、DJI 音频、设置和诊断平铺为多个入口，削弱了原版打开就能录键的工作流。此设计已被用户否定。
- Reflex 1.0.2 恢复紧凑单列映射卡，保留设备按键标记、快捷键键帽、添加按键卡片和底部控制。在映射卡上操作常用手势与启用开关，从卡片菜单进入详细规则设置。
- 通用、设备、诊断使用独立的原生 macOS 设置窗口。当前语言路径为「设置 → 通用 → 界面 → 语言」。把 Apple Design Skill 固定版本及其适用方式写入 AGENTS.md。
- 用示例映射检查中文浅色界面和英文深色界面。通过 30 项 Swift 测试、34 项 Rust 测试，并从最终 DMG 验证 Apple Silicon 与 Rosetta 启动和原生设置工具栏。

### 4. 要求持续记录沟通

用户原话：

> 沟通的所有信息，你一定要去记录下来这些内容。呃无论是放到Agent MD也好，或者是放到一个Spec文档里面也可以。

处理决定：

- 将项目沟通集中记录在本 Spec。AGENTS.md 指向本文件，作为后续开发的固定入口。
- 后续收到新要求或纠正时，在本记录保留原话或准确摘录，并同步更新当前执行要求。实现决定、已验证结果和待办事项标明状态，详细技术或测试数据保存在对应项目文档。

### 5. 先看各界面截图

用户原话：

> 你先给我整体截图一下这个工具的各个界面。我现在不在电脑旁，看不到现在的整体风格和设计是什么样子

处理结果：

- 基于 Reflex 1.0.2 的现有 SwiftUI/AppKit 界面，在临时进程截取浅色和深色主窗口、外设按键学习、规则设置、通用、设备与音频切换、诊断、首次启动权限提示，以及可选菜单栏菜单。输出到本地 `dist/screenshots/reflex-1.0.2/`，同时提供六界面总览 `overview.png` 和单张原图。
- 截图中的按键映射、DJI 状态、音频输入和日志采用隔离的示例数据。此次交付用于远程查看现有界面，截图中的硬件状态不计入真机验收。
- 截图时观察到从「通用」切到「设备」或「诊断」后，设置窗口标题可变为 `Untitled`。界面截图按现有表现保留，标题问题待后续处理。

### 6. 手机版接收器与 Mini 2 的兼容性

用户原话摘录：

> 手机版接收器能给 Mac 收音，不等于它能告诉软件 Mini 2 发射器什么时候入盒、关机或重连。
>
> 拿不到可靠状态就保留按键映射，先不开自动切麦。转接头也不用先买，插得下就先直连测。

处理决定：

- 在原 PRD 基线上补充指定组合的真机验收。使用原生 USB-C 插头直连 Mac，单独验证录音和 Reflex 点按触发 OpenLess 的启停。分别检查最后一支发射器入盒、关机及重连后，下一次录音选中的输入。双发射器中还有一支可用时，继续使用 DJI。
- 核对现有实现，Reflex 默认关闭自动切麦。Lavdeck 在手机版接收器搭配上一代 Mic Mini 发射器时观测到状态上报，手机版接收器搭配 Mini 2 的结果仍待真机验证。测试矩阵及参考来源见 [手机版接收器专项验收](acceptance.md#手机版接收器--dji-mic-mini-2)。

### 7. 未插耳机时主窗口显示 Headset

用户原话：

> 我点开这个工具之后，上方显示的“Headset”是什么意思？这是指耳机接入吗？但是我本机没有接入任何设备。

- 在运行 Reflex 1.0.2 的 Mac 上复现。`hidutil` 列出 Apple 音频驱动提供的 `Headset` 按键接口，传输类型为 `Audio`，`Built-In` 标记为 `0`。IORegistry 确认其属于内置音频驱动，系统默认输入和输出分别是 MacBook Pro 内置麦克风和扬声器。
- Reflex 1.0.2 直接用 HID 接口列表显示设备名和绿点，导致内置音频按键接口看起来像是已插入的耳机。后续修正在第 8 节记录。

### 8. 耳机连接提示、按键发现和单独配置

用户原话摘录：

> 请调整一下这个逻辑：只有真正有设备插入或接入时，才应该出现这个提示。另外，那些按键在插入耳机后仍然没有显示，需要能够自动监测到耳机上有哪些按键。比如插入一个耳机后，我想针对这个耳机单独设置按键，但现在它无法识别耳机上有什么按键，能否先给出一些默认配置？
>
> 另外，它能否对设备进行识别？比如我插入了 A 耳机和 B 耳机，两者的设置可能不一样，它能否根据设备的唯一标识之类的信息判断当前插入的是哪个设备，然后选用我之前为该设备配置的按键配置或快捷键？

- Reflex 1.0.3 通过 Core Audio 的实际耳机接入状态启停 3.5 毫米 HID。主窗口在无外设时隐藏顶部设备提示。
- 连接后可从主窗口添加系统列出的媒体和通话按键。「全部添加」创建未分配快捷键的单击点按规则。3.5 毫米接口可以提供通用线控候选，实际按键仍取决于耳机的事件上报。
- USB 或蓝牙设备优先使用序列号或设备地址的本地哈希，缺少独立标识时按端口或共享接口匹配。「设置 → 设备」显示识别方式。3.5 毫米耳机以 Mac 耳机口为单位共用规则。相关检查见 [外设按键专项验收](acceptance.md#耳机连接线控按键与设备配置)。

### 9. 同一个按键下显示多条手势

用户原话：

> 这个操作逻辑有问题。同一个按键（比如耳机上的同一个按键）如果要添加不同的手势，应该在这里按父子列表的形式展示：外层是按键，内层是动作或手势，在外层按键下展示对应的动作。点击“添加”时，默认先出现一个“单击”动作让我配置按键，之后我可以再针对这个按键添加不同的动作。

- 主窗口以物理按键为标题，把这一按键的手势、快捷键、动作和开关显示为其下的规则行。添加手势从按键标题旁进入，可选择设备支持且当前范围未使用的手势。
- 新学习或从已检测按键中添加的按键先生成一条「单击 → 点按」，快捷键留空。重复学习已保存的按键时提示在该按键下添加手势。已有数据自动按按键呈现。
- 浅色中文和深色英文检查使用同一按键下的多条示例规则，覆盖单击、双击及应用专属规则。通过 [手势分组验收](acceptance.md#按键与手势分组)。

### 10. 完成后先推送远端

> 搞完之后先推送到远端。

- 交付 Reflex 1.0.4 的源码、测试、许可证和文档到项目 GitHub 仓库。构建产物按仓库配置保存在本地 `dist/`。

### 11. 3.5 毫米与蓝牙设备的识别方式

用户原话摘录：

> 有没有办法针对 3.5 毫米接口判定设备的来源？有哪些办法？另外还有哪些可以用来判定设备唯一标识的方式？比如我的蓝牙耳机，像 AirPods 这种，它是不是能识别到这个设备的唯一标识？

- DJI 的快捷键映射按可区分的接收器或按键接口识别。发射器槽位计入状态监测。键事件没有发射器来源时，两支发射器共用该接收器的规则。
- 普通模拟 3.5 毫米连接可检测插入，也可在硬件支持时判断阻抗范围或读取线控功能。这些信号不能稳定区分同一耳机口先后插入的两副耳机。可选方式包括手动选配置，或让每副耳机使用一个有独立标识且能透传线控事件的 USB 音频适配器。 [Apple 耳机口阻抗检测](https://support.apple.com/en-us/108351) · [模拟线控电气规范](https://source.android.com/docs/core/interaction/accessories/headset/plug-headset-spec)
- 蓝牙名称、厂商和产品 ID 用于显示设备或型号。可用的序列号、系统暴露的蓝牙地址及本机配发的 BLE UUID 可用于区分实例。Core Audio UID 用于关联音频设备，USB 音频设备缺少序列号时，其 UID 可能依赖端口。 [Apple 蓝牙设备接口](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice) · [Apple Core Bluetooth UUID](https://developer.apple.com/documentation/corebluetooth/cbpeer/identifier) · [Apple USB 音频 UID](https://developer.apple.com/documentation/technotes/tn3190-usb-audio-device-design-considerations)
- AirPods 的型号和序列号可在系统设置查看。原版 PX7 在配对列表显示产品名，支持 USB 音频，3.5 毫米模式的音量和播放按键不工作。Reflex 1.0.4 从 macOS 暴露的 HID 接口读取身份和事件。AirPods 或 PX7 是否提供可用的带来源按键事件，仍需分别实测。本机检查时未发现这两个型号的在线 HID 接口。 [Apple AirPods 信息](https://support.apple.com/en-gb/guide/airpods/dev8e2bab236/web) · [PX7 蓝牙配对](https://www.bowerswilkins.com/on/demandware.static/-/Sites-master-catalog-soundunited/default/bowers/Files/PX7%20Manual.pdf#page=6) · [PX7 有线连接](https://www.bowerswilkins.com/on/demandware.static/-/Sites-master-catalog-soundunited/default/bowers/Files/PX7%20Manual.pdf#page=7)

- 用户进一步确认耳机型号为 **Px7 S3**，并询问它与 AirPods 蓝牙连接后能否各自识别和读取按键。macOS 的蓝牙设备列表可分别识别连接。Reflex 1.0.4 只监听系统公开的 HID 接口，设备出现在蓝牙列表并不能确认它的按键会以带来源的 HID 事件交给 Reflex。AirPods 的播放键表现取决于代际。Px7 S3 提供播放／暂停、音量及通话等控制。两副耳机各自有哪些事件可学习、是否带来源仍待真机验证。本次读到的 macOS 15.6.1 蓝牙列表没有已连接条目。 [Apple 蓝牙设置](https://support.apple.com/guide/mac-help/blth8111/mac) · [AirPods 控制](https://support.apple.com/guide/airpods/use-controls-and-gestures-with-your-airpods-devb2c431317/web) · [Px7 S3 控制](https://www.bowerswilkins.com/on/demandware.static/-/Library-Sites-bowers_europe_shared/default/dw9d876cb8/downloads/Px7S3_Manual_250905.pdf#page=3)

### 12. 从 GitHub Actions 自动打包和发版

用户要求自动生成 macOS DMG，参考版本号、文件名和自动更新的发布方式。安装包要兼容 Apple 芯片和 Intel，优先保证 Apple 芯片。

- 使用 Apple 芯片运行器构建一个 Universal DMG，包含 arm64 和 x86_64。推送 `vX.Y.Z` 标签时，按标签设置应用版本、生成安装包和校验文件并发版。手动运行只生成 Actions 构建产物。
- Apple 凭证齐备时自动签名和公证。未配置凭证的标签生成预览版。正式版可用项目现有 Ed25519 签名清单发布更新。 [发布文档](release.md#github-actions-发版)
- 已在本机构建、挂载并核对带版本文件名的 Universal DMG、两个架构和 SHA-256。34 项 Swift 测试与 34 项 Rust 测试通过。使用临时 Ed25519 密钥验证公钥导出和最终镜像的签名清单。
- 首次云端试打包因 GitHub 未能分配 Apple 芯片运行器而在执行任何步骤前取消。保留 Apple 芯片运行器为默认，增加 Intel 备用运行器。两者都构建同一份 Universal 架构安装包。 [首次 Actions 记录](https://github.com/JacianLiu/reflex/actions/runs/49127601054)
- Apple 芯片运行器重试成功。下载云端生成的 DMG 后，已核对 SHA-256、嵌套签名、两个架构和 macOS 14.0 部署目标，并从镜像在 Apple 芯片原生和 Rosetta 下试启动。 [成功运行](https://github.com/JacianLiu/reflex/actions/runs/49127601054/attempts/2)

### 13. 简化应用标志并确认菜单栏行为

> 重新设计一个logo，简单点；当前代码有状态栏常驻图标吗？

- 当时的本地简化稿采用深靛蓝圆角底和白色几何 R。已检查 16 和 32 像素的辨识度，后续设计见第 14 节。
- 菜单栏图标默认关闭，可在主窗口底部启用「在菜单栏显示」。图标在应用运行期间可用，关闭窗口后仍保留。菜单提供暂停按键映射、查看 DJI 状态和打开设置。

### 14. 应用图标预览与改稿

> 为 macOS 系统级效率工具 Reflex 设计一个极简、精密、现代的应用图标。以抽象的字母 R 为核心，将字母结构与神经反射信号、瞬时脉冲折线自然融合，表达从外部物理输入到系统动作的快速响应。采用深石墨黑圆角底板、银白色几何主体，以及少量青绿色信号点缀。整体具有克制的工业设计美感和轻微的金属质感。不使用麦克风、键盘等具象硬件，不使用卡通形象。强调品牌辨识度、视觉平衡和小尺寸可读性。
>
> 按照这个思路设计一个我在看看，先让我看看，我确认之后才替换

> 一点不高级，甚至很丑。你重新设计一版我看看，按照你的思路和apple design的约定

- 首稿以金属质感和闪电形斜笔表达脉冲，用户否定了该方向。改稿用哑光石墨底和开放式银白色 R，让转折处的一段青绿色表现信号经过。已检查 16、32、64 像素的图像预览，16 像素主要依靠银白轮廓识别。 [Apple 应用图标指南](https://developer.apple.com/design/human-interface-guidelines/app-icons)

> 这版可以，就用这个，替换之后打包推送到远端。

- Reflex 1.0.5 采用已确认的预览原图。运行 `swift scripts/make-icon.swift`，从 [原图](../Resources/icon-art.png) 生成应用图标和 [PNG 预览](icon.png)。
- 本地通过 34 项 Swift 测试和 34 项 Rust 测试。挂载 Universal DMG 后核对了应用图标、版本、嵌套签名和两个二进制的架构，并在 Apple 芯片原生模式与 Rosetta 下试启动。
- 本机 SSH 签名等待 1Password 批准，发版提交改由 GitHub 签名。推送 `v1.0.5` 标签后，将已验证的本地 DMG 和 SHA-256 校验文件上传为预览版。已重新下载并核对校验值和原包一致。 [GitHub Release](https://github.com/JacianLiu/reflex/releases/tag/v1.0.5)

### 15. 只识别耳机，修复第二次按键无效

用户原话：

> 当前项目中，为什么会把我的蓝牙键盘也识别上？这不合理，我只想要它识别耳机，是否能区分出来是耳机、蓝牙耳机，还是键盘或蓝牙键盘、鼠标等

> 可以，按这个逻辑处理吧。另外还有个问题，我用我的 simgot 耳机按下播放键之后触发了快捷键，但是再次按下时候就触发不了了，你看看什么原因

处理决定：

- 调整 PRD 中「保留 Keyboard usage page 监听」的要求：Reflex 只监听耳机。耳机判定条件为：3.5 毫米耳机口（传输类型 `Audio`）、DJI 接收器、同一 USB 设备带 Audio 类接口，或无线设备只声明媒体与通话控制集合。声明了键盘、鼠标等集合且无音频证据的设备不进入列表，遥控器也被排除。
- 本机实测：NIZ BT5.0 蓝牙键盘声明键盘、媒体、鼠标集合，蓝牙 Class of Device 为 0，靠 HID 集合排除。SIMGOT EG280 的 USB 接口 0～2 为 Audio 类、接口 3 为 HID，判定为耳机。
- 第二次按键无效的原因：Reflex 发出右 Option 按下后，macOS 的 HID 状态把它记成左 Option（键码 58）按下。松开时 Reflex 把这个状态当成用户按着的物理键，在松开事件里带上了 Option 标志（`0x80120`），系统随即认为 Option 一直按着，OpenLess 收不到下一次按下。事件监听记录到首次 `0x80140/0x80120`，之后每次都是 `0x80160/0x80120`，用同样的事件序列可以复现。修复后，模拟修饰键的松开事件不再带同一修饰键族的标志，其他修饰键照旧保留。
- 本地 36 项 Swift 测试通过，新增修饰键松开和耳机判定测试。
- 真机结果：安装新版后，SIMGOT 播放键连续按下每次都能触发 OpenLess。启动日志只打开一个 HID 接口，NIZ 键盘未被打开。
- 旧版和排查用的模拟按键留下了异常状态，Shift 无法切换微信输入法中英文。退出 Reflex、OpenLess 及重启输入法都无效，系统修饰键状态和 Shift 事件均正常。重启 Mac 后恢复。

> 打标签升版

- 版本升到 1.0.6（构建号 7），推送 `v1.0.6` 标签，由 GitHub Actions 构建 Universal DMG 并发布。 [发布文档](release.md#github-actions-发版)

### 16. 核对 DJI 断连后的默认输入切换

> 拉取最新代码，然后确认是否已经实现了大疆麦克风断连后自动切换主麦克风的逻辑。

- 快进到 `9a509f6`（Reflex 1.0.6）后确认，启用自动切麦并选好输入时，已确认的接收器拔出或最后一支可用发射器变为不可用会切到备用输入，任一发射器恢复可用后切回 DJI。双发射器中仍有一支可用时保持 DJI。切换目标是 macOS 系统默认输入，功能默认关闭。 [配置方法](../README.md#使用-dji-智能音频)
- 重新运行 36 项 Swift 和 34 项 Rust 测试，全部通过。本机 USB 枚举发现匹配的 `Wireless Mic Rx`（`2ca3:4011`）。本次没有执行发射器入盒、断连或实际录音切换，相关场景仍以 [真机验收记录](acceptance.md#手机版接收器--dji-mic-mini-2) 为准。

### 17. 核对多击时间和 DJI 单击延迟，新增麦克风页

> 另外还需要确认一下：按下按键后，在多长时间内按第二次会触发连击、双击或三击这类动作。我目前的问题是，连接大疆麦克风后，按下第一下时感觉有很长的延迟，才会触发我配置的快捷键，这个问题也请帮我一起看一下。还需要在这个工具的页面中新增一个页面，用来展示当前使用的是哪个麦克风输入设备。另外想确认：是否必须开启“自动切换系统默认输入”这个开关后，它才会执行自动切换。

- 本机同一个 DJI 按键启用了单击和双击，窗口为 420 毫秒。Reflex 在每次释放后开启下一击窗口。达到最高启用次数即在释放时触发，只有单击时无多击等待。「设置 → 通用 → 手势与定时」说明等待原因，可将窗口调为 150–800 毫秒。保留 PRD 要求的单击和多击互斥语义。
- 新增原生「设置 → 麦克风」页，复用 Core Audio 的默认输入和设备列表通知。此页显示的是系统默认输入。Reflex 默认关闭自动切换，开启硬件监测并配置不同的无线、备用输入后，还须确认开启自动切换。本机检查时系统默认输入为 `Wireless Mic Rx`，Reflex 自动切换处于关闭状态。
- 37 项 Swift 和 34 项 Rust 测试通过。验证关闭自动切换时仍能更新当前输入，且不会写入路由。以当前设备名渲染简体中文浅色和英文深色页面，挂载本地 Universal DMG 后在 arm64 和 Rosetta 下启动麦克风页。物理按键到系统收到 HID 释放、以及 OpenLess 开始响应的时间尚未实测。

### 18. 保留已选择的麦克风，处理耳机接入和录音启动等待

用户要求记住 DJI 接入前的语音输入，处理 DJI 已连接后插耳机引起的默认输入切换，并报告从按 Option 到 OpenLess 录音框出现约一秒。

- 备用输入选「上次选择的非 DJI 输入」时，本地按 Core Audio UID 记住此前选中的设备，Reflex 重新启动后也能使用。不可用时使用内置麦克风。明确指定的备用输入优先。自动切换开启时，耳机刚插入导致的默认输入变化在约一秒关联窗口内按设备接入处理。DJI 可用时恢复 DJI，耳机输出仍可用。设备接入后手动改变默认输入会暂停接管。
- 本机 DJI 单击和双击的全局窗口为 420 毫秒。安装的 OpenLess 2.0.4 对右 Option 独立按键有 150 毫秒的判定窗口。增加按键级多击设置，可以只将 DJI 按键的窗口改为 150 或 200 毫秒。OpenLess 用自定义组合键可以绕过它的单修饰键判定。系统中现有快捷键和录音设置保留。 [OpenLess 2.0.4 快捷键实现](https://github.com/Open-Less/openless/blob/v2.0.4-tauri/openless-all/app/crates/openless-core/src/hotkey_interpreter.rs)
- 41 项 Swift 和 34 项 Rust 测试通过。新增测试覆盖先前输入在 DJI 自动成为默认时的保留、耳机接入与手动选择、重启后记忆、设备离线后回退到内置麦以及 150 毫秒窗口仍可识别双击。Universal DMG 已挂载并在 arm64 和 Rosetta 下试启动。物理按键和 OpenLess 录音框的端到端耗时仍待真机计时。 [验收记录](acceptance.md)

> 你提到 OpenLess 用 option 设置了一个 150 毫秒的延迟。我想确认：这个 150 毫秒的结论是从哪里得来的？如果我改用其他按键，还会遇到这个延迟问题吗？这个延迟能否取消、缩短或修改？

- 复核 OpenLess 2.0.4 源码，150 毫秒是从按下时刻开始算的修饰键判定窗口。处理代码扣除已经过去的时间，只等待剩余部分。单独的 Option、Control、Shift、Command，以及纯修饰键组合走该路径。带普通主键的组合键绕过这个窗口。macOS 上 Fn 在自动和切换模式下走原生释放判定，也不能据此推定为无延迟。此常量没有设置项，保留单独 Option 并改阈值需要修改 OpenLess 源码并重新构建。 [阈值定义](https://github.com/Open-Less/openless/blob/v2.0.4-tauri/openless-all/app/crates/openless-core/src/hotkey_interpreter.rs#L17-L35) · [实际等待](https://github.com/Open-Less/openless/blob/v2.0.4-tauri/openless-all/app/crates/openless-core/src/api.rs#L6473-L6486)

### 19. 右手快捷键、双击窗口和 Mic Mini 2 蓝灯

用户偏好右手可单独操作的 Option 组合键，报告录音框约 500–600 毫秒后出现，并询问参考项目的双击窗口及双击发射器配对键后变蓝的含义。

- 候选为右 Option + M，备选为右 Option + 句号。用于 OpenLess 时在两端录入相同的组合键。已核对 VibeKey 固定版本的 300 毫秒和 MicTrigger 固定版本的 420 毫秒，均在释放后开始等待下一次按下。MicShift 的参考用途是状态监测与切麦。键盘连击另有 QMK 和 ZMK 的 200 毫秒默认值，以及 Karabiner-Elements 延迟动作的 500 毫秒默认值。用于录音启停时，优先在 DJI 连接键仅启用单击。可可靠上报两次按键的其他设备可先试 200–250 毫秒；项目默认值维持原设置。 [VibeKey 源码](https://github.com/Outblock/vibekey/blob/d21675da6b4cf82aad923664162b1350c115f62f/Sources/VibeKey/AppModel.swift#L143-L164) · [MicTrigger 源码](https://github.com/josh-vincent/dji-mic-mini/blob/e00f7183c513b889d3da06692dec8696a505ed9c/Sources/MicTrigger/Models/PressSequenceRecognizer.swift#L21-L29) · [QMK](https://docs.qmk.fm/features/tap_dance) · [ZMK](https://zmk.dev/docs/keymaps/behaviors/tap-dance) · [Karabiner-Elements](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-delayed-action/)
- DJI 手册将发射器蓝灯常亮定义为已连蓝牙设备或手机版接收器，蓝灯慢闪表示未连蓝牙设备；配对章节明确可双击配对键从蓝灯切回绿灯。用户观察到的灯号变化符合发射器处理连接模式的行为。蓝灯无法确认两次短按是否都已送达 USB HID。先比对单次和连续两次短按的 HID 按下与释放，同时记录灯号和 TX 状态，再判断该 USB 接收器与固件组合能否稳定映射双击。 [DJI 灯号](https://dl.djicdn.com/downloads/MIC_MINI_2/20260421/UM/MINI2_um_zh-cn2.pdf#page=5) · [DJI 配对说明](https://dl.djicdn.com/downloads/MIC_MINI_2/20260421/UM/MINI2_um_zh-cn2.pdf#page=10)

### 20. 默认多击窗口为 200 毫秒，核对 Option 组合键

用户报告 Option 加句号或问号无法触发 OpenLess，询问 Mic Mini 2 连接键能否映射双击；要求先配置为 200 毫秒，每次短按滚动计时，快速完成时立即触发最高次数。

- 新配置默认 200 毫秒，本机 Reflex 的通用设置已从 420 调为 200 毫秒并核对落盘。已有逐键设置及其他用户保存的时间继续生效。一次短按松开后为下一次按下重新开窗；达到启用的最高击数时，最后一次松开即执行。若双击已完成且还有三击规则，则再等一个窗口。
- 已核对本机 OpenLess 2.0.4 保存的录音快捷键仍为单独右 Option。Reflex 原本为侧别组合只在主键事件上附带修饰标志，而 OpenLess 的侧别监听依赖独立修饰键事件。新版 Reflex 会先发送侧别修饰键按下，再发送主键，释放顺序相反。单独 Option 和普通无侧别组合沿用原行为。测试覆盖句号组合、权限恢复后的释放与物理键已按住的情况。 [OpenLess 侧别监听](https://github.com/Open-Less/openless/blob/v2.0.4-tauri/openless-all/app/src-tauri/src/side_aware_combo.rs#L663-L684)
- Mic Mini 2 的配对键能在发射器内识别快速双击并切换连接模式，Reflex 的双击需要 Mac 收到两组短按。蓝灯无法证明第二组有没有上报，当前组合仍待真机验证。
- 43 项 Swift 和 34 项 Rust 测试通过。滚动窗口用例覆盖 0、40、90 毫秒快速三击、跨过首次等待期限的第三击，以及双击在有无三击规则时的触发差异。组合键还覆盖多个动作共享同一侧别修饰键时的释放。Universal DMG 挂载后已在 Apple 芯片原生模式和 Rosetta 下试启动。OpenLess 实际录音与 DJI 的两组 USB 按键事件仍待真机验证。

### 21. 升级后反复丢失辅助功能和输入监控权限

用户报告重装后辅助功能和输入监控需要重新授权，即使系统设置仍显示 Reflex 的旧记录，也得移除后再授权。

- 已安装版和新构建都使用 `io.outblock.vibekey`，但都是临时签名，指定要求绑定到不同的代码哈希。实测两份 App 未通过签名身份匹配检查，同一 App 的双向检查通过。临时签名不能作为保留权限的升级渠道。 [Apple 签名要求说明](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)
- `build.sh --install` 在覆盖前检查签名身份。换签迁移使用显式选项，只在迁移时重授权。GitHub 标签发版可固定 Apple Team ID，固定后拒绝临时签名和其他团队的签名。 [升级与发布步骤](release.md#升级时保留权限)
- 本机没有可用的代码签名身份，GitHub 仓库没有配置正式发版所需的 Apple 凭证。保留当前已安装版与权限记录。签名检查已验证相同产物通过、两份不同的临时签名不通过、固定 Team ID 时拒绝临时签名。两版固定签名实机升级的权限继承待导入证书后验证。 [验收记录](acceptance.md)

> 你说的那些证书是不是要花钱？我不想花钱。另外，你还要考虑我如果发布到 GitHub 之后，别人下载这个 release 版本能不能正常使用。就是你刚才说的，我本地去构建一个签名的方案，会不会影响别人从 GitHub 下载的逻辑？

- 优先走零付费方案。本机测试可复用免费的自签名证书，GitHub 公开预览版仍由 Actions 独立构建并使用临时签名。下载者无需配置证书，但可能遇到 Gatekeeper 提示并在更新后重新授权。正常个人会籍的 Developer ID 公开发版与公证依赖 Apple Developer Program，官方标价每年 99 美元或当地货币等值。 [Apple 会籍说明](https://developer.apple.com/programs/whats-included) · [发版与权限说明](release.md)

> 行，就这么干吧。

- 为本机登录钥匙串创建免费专用签名身份 `Reflex Local Signing`，仅设置信任用途为代码签名。两份不同的本机签名构建已双向通过指定要求检查，临时签名版也已通过显式迁移安装为 1.0.7。首次迁移后须重新授权一次。授权后覆盖下一版本的权限续用仍待实机验证。

用户追问同证书升级由哪里控制、如何运行，以及 README 是否有操作说明。核对本机钥匙串和已安装 App 后，在[中文 README](../README.md#用本机证书更新)和[英文 README](../README.en.md#update-with-your-local-certificate)补充日常更新命令。证书由构建参数 `SIGN_IDENTITY` 显式指定，首次换签与日常覆盖安装的步骤见[发布文档](release.md#升级时保留权限)。

### 22. DJI 映射到 Command+Shift+P 后第二次按键失效

用户报告第一次触发正常，第二次无效，并指出此前的单修饰键修复可能遗漏组合键。

- 用两组模拟 DJI 短按复现。两次均被识别，旧输出路径只发送第一组按下。本机 Quartz 探针确认，经 HID 入口投递的合成按下进入 HID 键状态表，释放检查误判为用户仍按住，第二次触发被拦截。此前 `fb8fbc5` 修复的是单修饰键释放事件的标志位。
- 键盘快捷键改由登录会话的事件流投递。44 项 Swift 测试、34 项 Rust 测试通过，包括两次 Command+Shift+P、有无修饰键侧别，以及原有右 Option 和持键释放用例。真机仍需确认 DJI 发射器到用户目标应用的两次触发。 [架构](architecture.md) · [验收步骤](acceptance.md#真机验收)

### 23. 多击窗口最低允许 10 毫秒，先本机安装再推送标签

用户原话：

> 把双击间隔（连击）的最小延迟改成 10ms，允许的最小值设为 10ms；当前是 150ms。我刚才已经改过一版，但不确定改得对不对，请你确认。改完后，先构建一个本地版本，用它替换我本地已安装的版本；然后推送代码，在远端构建一个新版本的 tag。

- 核对 `d0a9bf3`：仅将配置解析下限从 150 改为 50 毫秒，通用 Stepper 仍为 150–800 毫秒、逐键 Picker 最低仍为 150 毫秒，未完整开放目标范围。
- 统一运行时与通用设置的范围为 10–800 毫秒，通用设置步长维持 10 毫秒。逐键保留原选项并加入 10、20、30、50、100 毫秒。新建配置默认仍为 200 毫秒，已有配置及逐键优先级不变。
- 新增回归测试复现固定 25 毫秒防抖吞掉 10 毫秒窗口内第二击的问题。改为 `min(25 ms, window / 2)`：10 毫秒窗口使用 5 毫秒防抖，50 毫秒及以上维持原行为。滚动计时、最高击数即时触发、单击与多击互斥保持不变。
- 界面沿用原生 Stepper/Picker、系统字体和语义色，无新增布局、动效或文案。实现前阅读指定 Apple Design Skill 及 macOS 控件参考。中文和英文 README 同步范围及短窗口限制。
- 50 项 Swift 与 34 项 Rust 测试通过。已以现有 `Reflex Local Signing` 身份构建 Universal 1.0.8（构建号 16），通过新旧签名身份检查后覆盖并启动本机 `/Applications/Reflex.app`。中文浅色 arm64 与英文深色 Rosetta 冒烟启动通过。不覆盖用户已有窗口配置。之后提交推送并创建 `v1.0.8`，由 GitHub Actions 独立构建 Universal 预览版。验证状态见 [验收记录](acceptance.md#reflex-10810-毫秒多击下限)。

## 当前交付状态与待验证事项

- 1.0.7 通过 `v1.0.7` 标签触发 GitHub Actions，构建 [公开 Universal 预览版](https://github.com/JacianLiu/reflex/releases/tag/v1.0.7)（arm64 和 x86_64）及 SHA-256 校验文件。Intel 本地运行结果来自 Apple 芯片上的 Rosetta。
- DJI 接收器固件差异、入仓和失联、双发射器、实际 HID 上报、Quartz 输入注入、OpenLess 联动、真实 Intel Mac、macOS 14 与 8 小时稳定性仍需真机验证。逐项状态以 [验收记录](acceptance.md) 为准。
- 正式版签名、公证及真实更新源验证仍需维护者凭证。发布条件和流程见 [release.md](release.md)。

## 项目资料索引

- [产品需求与验收基线](../VibeKey-PRD.md)
- [原版界面参考：浅色](screenshot-light.png)、[深色](screenshot-dark.png)、[学习按键](screenshot-learning.png)
- [中文使用文档](../README.md)与[英文使用文档](../README.en.md)
- [参考项目审计与功能对齐](feature-parity.md)、[架构与迁移](architecture.md)、[第三方许可](../THIRD_PARTY_NOTICES.md)
- [自动化、性能和真机验收](acceptance.md)、[签名、构建与发布](release.md)
