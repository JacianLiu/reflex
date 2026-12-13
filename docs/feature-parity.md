# Reflex 功能对齐

## 固定审计基线

| 项目 | 版本 | 许可证与采用方式 |
| --- | --- | --- |
| VibeKey | [d21675d](https://github.com/Outblock/vibekey/tree/d21675da6b4cf82aad923664162b1350c115f62f)，与本地起点一致 | MIT，沿用 SwiftPM、SwiftUI、IOHID、CGEvent 和 ServiceManagement，保留 Outblock 版权 |
| MicTrigger | [e00f718](https://github.com/josh-vincent/dji-mic-mini/tree/e00f7183c513b889d3da06692dec8696a505ed9c) | 固定树中未发现明确许可证。查阅 README 和模块职责、快捷键配置格式，从需求独立实现 |
| MicShift | [aa91dce](https://github.com/dvnkshl/MicShift/tree/aa91dceee46bebfafd1311c9e9f8658c4b654b1f) | MIT。其 DJI Mic Control 传输与解析来自 [9ba7688](https://github.com/ShadowBitBasher/DJI-Mic-Control/tree/9ba76880807a71d4eaba74c785dbee186a98f43b)，Unlicense。固定版本保留许可与协议说明 |

初始工作树干净，无测试 target。原 `swift test` 与 `./build.sh` 触发 Command Line Tools 的 SwiftPM/llbuild 动态链接错误。用同一工具链的 `swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 Sources/VibeKey/*.swift` 成功编译原版。

实施顺序为通用 HID/迁移/动作 → DJI USB 状态与 Core Audio → 应用规则/诊断/更新 → 自动化与打包。验收以根目录 PRD 的 P0/P1 为准。

## 对齐矩阵

「已通过」指列出的自动化或本地构建检查。设备、权限、固件和目标应用的现场组合见 [真机验收](acceptance.md)。

| 需求 | 固定参考能力与原项目实现 | Reflex 实现 | 验证状态 |
| --- | --- | --- | --- |
| FR-01 通用 HID | VibeKey 的 Consumer、Telephony、外置键盘及按键学习。原匹配只有 VID/PID 与 usage | `HIDMonitor`、`ButtonLearning`、`BindingIndex`。实例锚点、选定接口独占、歧义暂停和重绑。3.5 毫米接口经 Core Audio 确认接入后启用，媒体和通话按键可生成待配置规则 | T02、T05 已通过。外设组合见真机验收 |
| FR-02 专属识别 | MicShift 对 DJI USB VID/PID 和厂商接口识别 | `USBDiscovery` 加 Helper 协议探测，系列名，按 USB 实例隔离。蓝牙和其他 PID 仅能使用通用 HID | T07 和无接收器 Helper 冒烟已通过。两代固件待真机验证 |
| FR-03 能力 | VibeKey 文档记录 DJI 的假长按限制及 Free3-P 的短上报 | 按设备/按键限制手势，支持配置 paired、short pair 和 pulse。DJI 只显示短按规则和 Toggle | T03、T04、T07 已通过。实际 HID 频率和双/三击待真机验证 |
| FR-04/05 手势 | VibeKey 原五种旧模式、300 ms 双击、500 ms 长按。MicTrigger 单/双/三击及 420 ms | 模式迁移，输入和动作分离，每键单调计时，150–800 ms 可调，去重、反弹和缺失释放处理。冲突提示及安全优先级 | T01–T06 已通过 |
| FR-06 快捷键 | VibeKey CGEvent 左右修饰键、HID 媒体抑制与透传 | 保留原输出方式，增加组合键左右侧记录、虚拟键所有权与紧急停止。仅选定媒体/电话接口请求独占 | T06、T14、T16 已通过。Quartz 合成与真实键盘共用待真机验证 |
| FR-07 OpenLess 示例 | PRD 新增示例 | 全局空闲手势填充右 Option、Option+反斜杠、Cmd+Return | 代码及短按测试已通过。OpenLess 待真机验证 |
| FR-08 应用规则 | MicTrigger 的前台快照、Codex/Claude/Hermes/Wispr/macOS/Focused App Voice | 独立实现所有预设，按 Bundle ID 解析，显式允许字典回退，支持自定义备用。前台变化取消延迟操作 | T15 已通过。各目标应用用户快捷键待真机验证 |
| FR-09 关联和序列 | MicTrigger 只读配置解析、释放后 Return | 只读锁定版本配置结构，手动及按需检测文件更新。释放后有序延时并且提交快捷键需要显式录制 | T06、T15 已通过。真实配置与端到端提交待真机验证 |
| FR-10 DJI 状态 | MicShift 和 DJI Mic Control 的 v1/v2 解码、TX 槽、充电和电量档 | 原解码器与只读 transport，1.5 秒 link 超时，单独的低频可选信号强度，协议可提供时显示固件 | T08–T11 和 Rust 解码已通过。原始固件矩阵待真机验证 |
| FR-11 生命周期 | MicShift 的 USB/音频通知、30 秒兜底、2 秒重试 | 原生 USB 和 Core Audio 监听，按需 Helper、超时退避、进程代数排除迟到数据。接口繁忙有提示 | T11、T16、无接收器实机进程检查已通过。繁忙恢复待 DJI 验证 |
| FR-12/13 路由 | MicShift 默认输入、备用、重连。PRD 增加用户手动选择语义 | 用户确认稳定 UID、单对自动管理、300 ms 防抖、默认输入异步确认与重试，失去所有权时保留用户选择 | T10–T13 已通过。系统设置、OpenLess 和固定输入应用待真机验证 |
| FR-14 异常释放 | VibeKey 按住时可释放，旧版设备拔出可能触发普通释放 | 无线聚合可用性和异常联动，异常无提交、无重放，可设 Toggle 超时 | T06、T14、T16 已通过。无线 Toggle 真机待验证 |
| FR-15 会话按需路由 | P2 | 按 PRD 作为后续独立范围 | 本次不验收 |
| FR-16 协议诊断 | MicShift 的复合音频设备枚举、被动协议扫描、标记和脱敏报告 | 用户选择后才启动，限制时间、数量和字段，预览并在本地导出，明确未知二进制风险 | T17 和无接收器枚举已通过。候选硬件端点捕获待真机验证 |
| FR-17 发布与更新 | VibeKey 签名/DMG，MicTrigger 手动/每日签名更新 | Universal App/DMG，内嵌 Helper 与许可。自有 Ed25519 清单、HTTPS、SHA-256 DMG 校验和手动安装 | T17、签名封装、构建和挂载已经通过。公开签名、公证、更新源凭证阻塞 |
| 界面及保留项 | VibeKey Add Button、Set Shortcut、重开窗口、登录项、默认隐藏菜单栏 | 按物理按键显示父子列表，新按键默认单击，每条手势独立配置。提供设备状态、快速暂停、权限与诊断设置及中英文界面切换 | 打包 GUI 冒烟与手势分组已通过。实际权限授予、登录启动待用户现场验证 |
| NFR-01/02 | 本地原生常驻与明确数据边界 | 无额外 GUI 运行时，只有已知 USB 候选或显式诊断才起 Helper。有限日志，离线核心路径，不读取麦克风音频流 | 本地资源与测量方法见验收文档。DJI 在场与 8 小时待真机验证 |

## 参考能力的额外差异

- MicTrigger 原本默认配置三种手势，并在 Codex 长按释放后自动 Return。Reflex 不预置全局按键规则，按 PRD 让用户显式添加提交动作。原项目的远程安装脚本、资源和更新源均未采用。
- MicShift 的文档还记录接收器/发射器设置的厂商写入协议。Reflex 只读取 link、充电、电量、可选强度和身份信息，未提供硬件写操作。它也不修改默认输出、隐藏设备、改变设备电源或使用音量推断离线。
- MicShift 与 MicTrigger 的 GUI 作为行为参考。Reflex 延续 VibeKey 的原生设置窗口及默认隐藏菜单栏体验，参考应用无需安装。
