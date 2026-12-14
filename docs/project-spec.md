# Reflex 项目 Spec 与沟通记录

这份文件记录项目沟通中的需求、反馈、已确认的决定、交付结果和待验证事项。[VibeKey-PRD.md](../VibeKey-PRD.md) 是功能需求与验收基线。本文件补充后续沟通，按先后顺序保留用户原话。后续沟通如调整已有决定，将新要求追加到记录，并更新对应的执行要求与状态。

## 当前执行要求

| 主题 | 要求 |
| --- | --- |
| 产品身份 | 项目从 VibeKey 演进，工具名称为 Reflex。保留 VibeKey 的原有效用和轻量化特点，避免不必要的重构。 |
| 功能与实施 | 严格按 PRD 的功能要求、架构原则、优先级和验收标准执行。先审计项目和参考项目的功能、源码结构、许可证及技术方案，再实施、测试、修复并构建。 |
| 硬件验证 | 暂无硬件时，用可测试的接口、模拟数据或协议数据样本完成开发，并在验收文档中明确列出仍需真机验证的事项。 |
| DJI 手机版接收器 | 搭配 DJI Mic Mini 2 时，分别验收 USB 录音、HID 按键联动、发射器状态与自动切麦。自动切麦需通过该组合的单发射器和双发射器状态验证。状态不可靠时保持自动切麦关闭，可独立使用已验证的按键映射。 |
| 耳机与按键映射 | 主窗口仅提示已接入的设备。列出系统报告的线控按键，可选择按键生成待配置规则。系统提供可区分的设备标识时，重新连接后沿用该设备的映射。普通 3.5 毫米耳机共用耳机口配置。 |
| 按键和手势层级 | 按物理按键分组，按钮标题下列出该按键的手势规则。新按键先生成一条待配置的单击，额外手势从同一个按键标题旁添加。 |
| 交付 | 源码、可运行测试、使用文档、功能对齐清单和可安装的 macOS App/DMG。 |
| 语言 | 软件及内部界面默认简体中文。支持中英文即时切换，重启后记住语言选择。README 根入口为中文，中文与英文文档页首互链。macOS 系统自带的权限页面按系统语言显示。 |
| 视觉与交互 | 原版 VibeKey 的紧凑原生主窗口是项目参考。主窗口以按键学习、快捷键录制和手势管理为主。语言、DJI 音频及诊断位于原生设置窗口，高级规则设置从对应映射卡打开。 |
| 后续设计 | 所有 Reflex 界面改动遵循用户指定的 [Apple Design Skill](https://github.com/dickwu/apple-design-skill/blob/244c4464ceac61de5aedbf5e406fe4734bade999/SKILL.md)。动手前阅读与 macOS 组件对应的参考文档。设计执行摘要见 [AGENTS.md](../AGENTS.md)。 |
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

## 当前交付状态与待验证事项

- 当前本地交付为 Reflex 1.0.4，App 与 DMG 位于 `dist/`。构建支持 arm64 和 x86_64，使用本地 ad-hoc 签名。此处的 Intel 运行结果来自 Apple Silicon 上的 Rosetta。
- DJI 接收器固件差异、入仓和失联、双发射器、实际 HID 上报、Quartz 输入注入、OpenLess 联动、真实 Intel Mac、macOS 14 与 8 小时稳定性仍需真机验证。逐项状态以 [验收记录](acceptance.md) 为准。
- 公开发布、公证以及真实更新源验证仍需维护者凭证。发布条件和流程见 [release.md](release.md)。

## 项目资料索引

- [产品需求与验收基线](../VibeKey-PRD.md)
- [原版界面参考：浅色](screenshot-light.png)、[深色](screenshot-dark.png)、[学习按键](screenshot-learning.png)
- [中文使用文档](../README.md)与[英文使用文档](../README.en.md)
- [参考项目审计与功能对齐](feature-parity.md)、[架构与迁移](architecture.md)、[第三方许可](../THIRD_PARTY_NOTICES.md)
- [自动化、性能和真机验收](acceptance.md)、[签名、构建与发布](release.md)
