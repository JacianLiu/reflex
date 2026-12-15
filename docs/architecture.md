# 架构与配置迁移

Reflex 保留 VibeKey 的 SwiftPM 菜单栏应用、SwiftUI 配置窗口、IOHID 输入、CGEvent 输出和 ServiceManagement 登录项。运行时由主进程和按需启动的 Rust Helper 组成。

| 模块 | 行为 |
| --- | --- |
| HIDMonitor / ButtonLearning / BindingIndex | IOHID 发现和学习。从报告描述枚举媒体与通话按键，补充实际收到的按键。使用 transport、VID/PID、usage、主集合、接口和实例锚点关联。序列号或设备地址从 HID 接口或设备上级获取并在本地哈希。HID 回调按接口 registry ID 和 element cookie 归并按下/释放。可选单向脉冲模式 |
| GestureRecognizer / VoiceSettings / ShortcutExecutor | 使用单调时钟。手势首事件确定前台 PID 代数和目标。存储虚拟键原组合及其所有者，按键码共享持有。配置、设备和生命周期变化取消定时器及后续动作 |
| KeySender | 键盘快捷键经 Quartz 登录会话事件流投递。物理键状态仍从 HID 表读取，避免已投递的虚拟按下被误判为物理键占用 |
| USBDiscovery / DJISession / HelperProcess | 用 IOKit 监听已知 VID/PID，加 30 秒兜底检查。按 USB registry ID 拉起独立 Helper。IOHID 用 locationID 关联 USB。只有单接收器且 HID 缺少 locationID 时，才使用唯一接收器关联 |
| Rust Helper | 从已验证的厂商接口 6 Bulk IN 端点 `0x86` 被动读取。使用已锁定的上游帧解析和 Mic Mini 解码，区分 link 状态包与电量/强度等记录。每秒心跳，状态改变即时发送，1.5 秒 link 过期，2 秒接口重试，Swift 重启按 2–30 秒退避 |
| ReceiverState / ReceiverSafety | 可信 v2 以已连接且明确未充电作为可用条件。v1 只用连接。任一 TX 可用时保持可用。无线 HID 不含可验证 TX 来源，聚合不可用时释放该接收器的动作 |
| CoreAudioHardware / AudioRouter | 监听设备列表和默认输入，使用 UID，300 ms 防抖，最多 3 次尝试。仅写入系统默认输入。用实际读回值识别所有权和用户操作。读取内置耳机输出的插孔状态、实时设备列表或当前输出源，确认 3.5 毫米接口可用后才打开其 HID 和关联映射 |
| Diagnostics / Updates | 用户主动读取和导出本地诊断，限制包长和数量。可选维护者 Ed25519 更新清单与 SHA-256 DMG 验证 |

Helper IPC 是每行一个 UTF-8 JSON 对象，状态接口包含 `schema_version`、`receiver_present`、`health`、`protocol_version`、`status_age_ms`、`firmware`、`model` 和独立 TX 字段。Swift 限制行长、槽位、数值、时间和协议版本，并按进程代数丢弃过期输出。无可靠代际标识时界面使用系列名。未知协议、从未确认的繁忙接口仍可作通用 HID 使用。已经确认可用的接收器失去可信状态时，优先取消并释放持键。

自动音频默认关闭。输入对经用户确认并绑定到接收器位置，一次管理一个明确关联的无线/备用输入对。用户切走后保留选择，直到可用性确实变化。只有 Reflex 的默认输入仍然有效且由它持有时，才恢复接管前仍可用的设备。缺少备用输入时暂停切换。没有可信协议状态时不会首次接管。休眠取消所有待定动作并停止监听，唤醒重新枚举。

按键清单使用系统的输入元素描述。普通 3.5 毫米耳机共享内置音频驱动提供的按键接口，端口启用后才参与映射和界面显示。 [Apple IOHID 元素枚举](https://developer.apple.com/documentation/iokit/1588671-iohiddevicecopymatchingelements) · [Apple Core Audio 插孔状态](https://developer.apple.com/documentation/coreaudio/kaudiodevicepropertyjackisconnected)

## 迁移

- 对外名称、进程、SwiftPM 目标及安装包使用 Reflex。保留原 bundle identifier `io.outblock.vibekey`，便于读取原偏好及延续登录项身份。权限能否延续由 macOS 签名要求决定。推荐退出旧副本后再运行 Reflex。
- 界面默认简体中文，可在「设置 → 界面 → 语言」切换英文。语言偏好保存在独立的 UserDefaults 项中，原有映射和配置 schema 无需迁移。诊断查看器按界面语言显示已知事件，原始日志和导出 JSON 保持稳定格式。
- 首次打开时，从原 `UserDefaults.mappings`、`enabled` 读取并原子写入 `~/Library/Application Support/Reflex/config.json`，使用 schema 2。原偏好保留。菜单栏偏好仍使用 `showInMenuBar`，登录状态仍由 ServiceManagement 提供。
- 原 Tap → Single/Tap，Double → Double/Tap，Long → Long Press/Tap，Hold → Hold/Mirror Hold，Toggle → Single/Toggle。原 Toggle 保留按下即切换的触发点及原优先级，编辑手势或动作后应用新手势语义。原右/左修饰物理键码保留。VibeKey 旧映射迁移时沿用 300 毫秒，Reflex 已保存的窗口按原配置读取，新设置默认 200 毫秒。
- 老映射先尝试精确匹配唯一在线接口。同型号多实例不明时规则暂停，界面可重绑。带设备锚点的映射优先使用本地哈希后的序列或系统稳定地址，没有这些字段时使用端口或共享实例标识。无法以共享标识区分两台设备时，需要断开其它设备后重绑并测试。换 USB 端口可能需要重绑。
- 旧规则若依赖 DJI 无法稳定上报的物理 Long/Hold，规则会保留并标为不兼容。可将其改成短按 Toggle。
- 读取或检测到未知 schema 失败时，现有配置留存。可以退出 Reflex、备份该文件，再排查内容。任何改动其他应用的快捷键均在该应用自己的设置中执行。

## 隐私和操作边界

只有 Core Audio 设备属性和 USB 状态参与自动路由。状态日志不写输入文本、原始序列号或普通键盘事件。协议诊断限时、限量、按用户选择启动，排除 USB 音频端点、USB 描述符序列及已知身份内容。报告留在本地，未知协议的数据仍可能包含标识符。更新配置缺省时不启动网络更新。P2 会话级按需音频切换未进入此次范围。
