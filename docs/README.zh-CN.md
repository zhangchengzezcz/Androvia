# Androvia

[English](../README.md) · **简体中文**

在 iPhone 和 iPad 上运行 Android 17。基于 [Kernarium / Andarium](https://github.com/imxieyi/Kernarium)，支持触控、独立系统镜像、数据快照和 Lineage Recovery。

**[下载最新版本](https://github.com/zhangchengzezcz/Androvia/releases/latest)**　·　[安装与续签](../DesktopLink/README.md)　·　[开发指南](../Andarium/Androvia.md)　·　[项目致谢](../Andarium/致谢.md)

## AltStore Classic

在 AltStore Classic 的「浏览 → 来源 → ＋」粘贴下方地址，确认显示 Androvia 后添加。已用 Androvia Link 安装的用户请继续用 Link 更新，以保留现有数据。

<https://raw.githubusercontent.com/zhangchengzezcz/Androvia/main/sideload/source.json>

## 选择安装包

在同一条 Release 中下载 iPhone 安装包和电脑对应的工具。Androvia Link 会校验同版本原始 IPA 的 SHA-256。

| 设备 | 下载 | 用途 |
| --- | --- | --- |
| iPhone 或 iPad | `Androvia.ipa` | iOS / iPadOS 26 及以上，设备需支持 Metal 4 |
| Apple 芯片 Mac | `Androvia-Link-…-macOS-arm64.dmg` | macOS 26 及以上，打开磁盘映像后拖入「应用程序」 |
| Windows 电脑 | `Androvia-Link-…-Windows-x64.exe` | Windows 11 x64，运行安装程序，需 Apple Devices 驱动 |

Mac 工具未公证，Windows 安装程序没有发布者签名。请核对 Release 中的校验文件。Apple 账号验证还依赖第三方 Anisette 服务，使用前请阅读[隐私说明](../DesktopLink/README.md#隐私和范围)。

## 第一次启动

1. 用 USB 连接并信任电脑，打开 Androvia Link，选择设备和原始 IPA，完成签名和安装。也可使用支持所需内存权限的侧载工具。
2. 在手机上选择「原版」或「Google Play 版」，创建虚拟机，配置内存和存储空间。原版可离线启动。
3. 启动 Android。使用 Google Play 版时，可先跳过设置向导中的账号登录，进入桌面后再打开 Play 商店。

**升级前先备份。** 保持原签名工具、账号和团队，直接覆盖更新。请勿先卸载应用。Androvia 与上游 Andarium 使用独立沙盒。

## 导入 GApps

只支持 [MindTheGapps 17.0.0 · ARM64 · 20261127_104311](https://github.com/MindTheGapps/17.0.0-arm64/releases/tag/MindTheGapps-17.0.0-arm64-20261127_104311)。可以在应用内下载，也可以将该版本的原始 ZIP 保存到「文件」，无需解压。请预留至少 3 GB 组装空间，另需虚拟机数据盘空间。

1. 首次设置选「从文件安装」。已有实例请正常关机，再打开「系统恢复与安装」→「从文件安装」。
2. 选择 ZIP，核对来源，向右滑动确认。保持应用在前台，等待校验和镜像组装完成。
3. 点「切换系统」，确认显示「LineageOS 24 · Google Play」，再创建或启动虚拟机。

正常使用无需 Root、Magisk 或重复刷入。安装由 Androvia 完成，无需进入 Recovery。Google 组件由用户单独获取，受其许可条款约束。请勿分发包含这些组件的镜像。

## 日常使用

| 功能 | 说明 |
| --- | --- |
| 亮度 | iPhone 上，Android 手动滑块调节手机屏幕。自动模式跟随 iOS，环境光调节由 iOS 控制。退出虚拟机时恢复先前亮度，保留控制中心中途作出的调整。 |
| 显示区域 | 默认避开 iPhone 顶部安全区。已手动选择全屏时，可改为「延伸到底部」并重启虚拟机。 |
| 备份与回退 | 每份镜像使用独立数据盘。快照只恢复所属实例的数据。关机后可切回原镜像；正常试启动未完成时，重新打开应用会撤回该次切换。 |
| 启动锁 | 在「系统恢复与安装」中按需启用。开启后仅允许受信任的原版和 Google Play 镜像，禁止 Root 启动。关闭需系统身份验证。 |
| JIT | 可在首页请求 StikDebug，或使用 [USB 工具](../DesktopLink/README.md#usb-开启-jit)。进程结束后需重新附加。内存额度由 iOS 与签名权限决定。 |

### Google Play 兼容性

宿主检查签名和系统盘摘要，Android 仍报告 `orange / unlocked`。注册 GSF ID 无法获得 Play Protect 认证。需要检查时，请在「设置 → 高级选项 → Google Play 与设备注册」查看启动状态和 [Play Integrity 检测方法](https://developer.android.com/google/play/integrity/additional-tools)。

部分应用可能受 Google Play 设备过滤限制。虚拟机不支持 Google 钱包碰一碰支付。可使用[查找中心网页版](https://www.google.com/android/find/)管理账号下受支持的设备。

## 开发与许可

[Androvia 构建与验证](../Andarium/Androvia.md) · [宿主架构](../docs/architecture.md) · [Android 系统镜像](../android/lineage-24/README.md) · [测试指南](../docs/testing.md)

感谢 **Yi Xie（imxieyi）** 和 Kernarium、Andarium 社区，以及 [所有上游项目和贡献者](../Andarium/致谢.md)。Androvia 为独立项目，与 Apple、Google 及上游作者没有官方隶属关系。

项目采用 [GPL-2.0-or-later](../LICENSE)，单个文件以 SPDX 标识为准。详见 [LICENSES](../LICENSES/README.md)。
