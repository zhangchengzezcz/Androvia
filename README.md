# Androvia · iPhone 上的 Android 17

这是基于 [Kernarium / Andarium 1.2](https://github.com/imxieyi/Kernarium/releases/tag/andarium-1.2) 的个人实验版本。应用标识为 `app.orbito.androidvm`。原 Andarium 和 Androvia 使用不同的沙盒、虚拟机和调试密钥，不会自动迁移账号。

## 第一次安装 · 1.5.1（28）

1. 用 [Androvia Link](DesktopLink/README.md)、AltStore 或 SideStore 等工具给 **Androvia.ipa** 重新签名并侧载。要求 iOS 26 或以上、支持 Metal 4 的设备。若工具提示覆盖原 Andarium，请取消并核对应用标识。
2. 打开 Androvia，在「选择系统版本」中选一种安装方式。首次启动默认选中原版。已有虚拟机可从首页「系统恢复与安装」进入同样的选项。
3. 如果安装了新镜像，校验通过后点 **切换系统**。查看页面上的版本名称，再点 **创建虚拟机**，配置内存和存储空间并启动。正常关机后可以直接切换系统。
4. 首次使用 Google Play 版建议在向导中跳过登录，进入桌面后从 Play 商店登录。已可正常下载应用时无需单独注册 GSF ID。启动使用原版 ramdisk，无需开启 Root 或安装 Magisk 模块。

| 选项 | 安装方式 |
| --- | --- |
| 原版 | 内置 Android 17 / LineageOS 24 r33，不含 Google Play，无需联网下载。 |
| Google Play 版 | 确认后从 GitHub 下载 [MindTheGapps 17.0.0 arm64 20261127_104311](https://github.com/MindTheGapps/17.0.0-arm64/releases/tag/MindTheGapps-17.0.0-arm64-20261127_104311)，约 544 MB。中断后可续传或清除下载。 |
| 从文件安装 | 先把桌面的 **Androvia-Android17-Play.androvia** 或上面指定的原始 ZIP 保存到 iPhone 的「文件」。不用解压。网络慢时推荐使用预制包。 |

建议预留至少 3 GB 安装空间，另需虚拟机数据盘空间。组装时请保持 Androvia 在前台。预制包和 ZIP 组装版的组件来源相同，磁盘布局和摘要不同，系统列表会分别保留。已使用预制包的用户可直接沿用。

## 导入 GApps

1. 下载 [MindTheGapps-17.0.0-arm64-20261127_104311.zip](https://github.com/MindTheGapps/17.0.0-arm64/releases/download/MindTheGapps-17.0.0-arm64-20261127_104311/MindTheGapps-17.0.0-arm64-20261127_104311.zip)，保存到 iPhone「文件」。保留原始 ZIP，不要解压、改包或混用其他版本。此版本的 SHA-256 为 `3e4cbb79d9b5caf74ebbbfaacf2097a59c48ad9432eaeff4c879842fda3bbd75`。
2. 首次使用时，在「选择系统版本」点「从文件安装」。已有实例请先备份并正常关闭 Android，再从首页进入「系统恢复与安装」→「从『文件』安装」。选中上面的 ZIP。也可直接选「Google Play 版」在线下载同一文件。
3. 核对文件名和来源，将滑块拖到最右端后松手。短滑不会安装，点「取消」即可退出。VoiceOver 用户可激活「确认安装」并在提示框中确认。请保持应用在前台，等待校验并生成独立的只读镜像。这一步由 iPhone 上的 Androvia 完成，无需进入 Lineage Recovery 的 Apply update。
4. 点「切换系统」，确认显示「LineageOS 24 · Google Play」后创建或启动虚拟机。原系统及快照会保留。已有实例默认使用独立数据盘，若有复制选项，请注意复制也会带上账号和设备身份。需要回退时正常关机，在「启动镜像」中选择原系统。
5. 进入桌面后打开 Play 商店登录。正常启动无需 Root、Magisk 或反复刷包。校验失败请确认版本和下载是否完整，勿尝试靠修改文件名通过校验。

## 启动锁、内存和 JIT

- 在 iPhone「系统恢复与安装」下方可以选择开启启动锁。默认关闭，适用于同一应用中的全部实例。开启后仅允许通过宿主 AVB 校验的原版和两种 Google Play 版启动，禁止以 Root 模式启动。正常启动和 Recovery 都检查镜像，不会格式化数据盘。此选项不会锁定 Android 硬件引导程序或改变 Play Integrity。
- 开启时生成随机 256 位密钥，使用系统钥匙串的本机专属访问控制，关闭时需通过设备密码、Face ID 或 Touch ID 验证。请使用同一签名团队及应用标识续签；更换签名身份、清除钥匙串或更换设备可能改变锁状态。此功能不负责加密数据盘，不提供防止修改宿主应用的硬件保障。
- 首页性能区显示当前 vCPU 配置的建议内存和可选上限。应用申请 increased-memory-limit 和 extended-virtual-addressing。后者扩大地址空间，实际 RAM 和进程终止策略仍由 iOS 决定。内存压力大时建议先降到建议上限以内。
- 「打开应用时请求 JIT」默认关闭。打开后，已有虚拟机且 StikDebug 可用时，每次进入新应用进程最多发起一次请求。首次配对、开发者模式和隧道仍需配置。同一进程内配置兼容时重启 Android 可复用 JIT。被 iOS 回收、强退、手机重启后需重新附加，变更虚拟机 CPU 或内存可能需要重开应用。未开启 JIT 仍可使用原有执行方式。

## 启动校验和 Play Integrity

iPhone 每次从宿主启动 Android 或 Recovery 前，在后台读取整个系统盘。原版、Google Play ZIP 版及预制版均使用 Android 官方 avbtool 生成的独立 VBMeta。应用用固定的 RSA-4096 公钥验证签名，然后核对整盘 SHA-256、长度和启动参数文件。导入版还要通过原有 Ed25519 布局签名检查。其他受信任的自定义 .orbito 包仅使用 Ed25519 签名布局和整盘摘要，不显示 AVB 签名通过。检查会增加启动读盘时间。

校验失败会阻止本次启动。请先保留数据，退出并重新打开应用。未完成的正常试启动会撤回；必要时在「系统恢复与安装」选择原版。不要卸载应用或删除数据盘。

**查看结果**：启动 Android，进入 Androvia「设置 → 高级选项 → Google Play 与设备注册」，点「检查当前虚拟机」。本地检查结果、Android 报告的 verifiedbootstate、vbmeta.device_state 及 veritymode 分开显示。空值显示「未报告」。此版本的来宾仍报告 orange / unlocked。独立 VBMeta 覆盖整盘，未改变分区表；不涵盖运行时内核、可选 Root 替换 ramdisk、用户数据、运行期间的修改或硬件防回滚。宿主和应用签名是本地检查的信任前提。Android 构建本身仍关闭原生 AVB，虚拟机没有硬件支持的 KeyMint。

**获取 Google 的实际判定**：在上述页面展开「检查 Play Integrity」，打开已登录的 Play 商店。点头像 → 设置 → 关于，查看 Play 保护机制认证。连续点「Play 商店版本」7 次，进入设置 → 常规 → 开发者选项 → Play Integrity → 检查完整性（Check integrity）。不同商店版本的入口可能不同。结果在商店中查看，Androvia 不收集账号或令牌。

Android 13 以上的 MEETS_DEVICE_INTEGRITY 要求硬件支持的证明，确认引导程序锁定且系统镜像经过认证。Google 对 MEETS_VIRTUAL_INTEGRITY 的说明针对 Google Play Games for PC。不能从本地校验、GSF 注册或能否下载某个应用推断这些判定。参见 [Google 检测步骤](https://developer.android.com/google/play/integrity/additional-tools)、[判定要求](https://developer.android.com/google/play/integrity/verdicts) 和 [Android 启动契约](android/lineage-24/README.md#static-disk-and-boot-contract)。

### 维护签名元数据

使用 [AOSP avbtool 1.3.0](https://android.googlesource.com/platform/external/avb/+/refs/tags/android-16.0.0_r1/avbtool.py)。在独立暂存目录操作 system.img 副本。签名私钥保留在发布者本机。校验已有元数据时可以用 openssl 从仓库中的 PKCS#1 公钥导出 PEM，传给 verify_image。avbtool 按元数据扩展名查找分区文件。验证仓库内已有的 .vbmeta 文件时，先把它复制为与 system.img 同目录的 vbmeta.img。

```sh
id=$(shasum -a 256 system.img | cut -d' ' -f1)
python3 "$AVBTOOL" add_hash_footer --image system.img --partition_name system \
  --dynamic_partition_size --algorithm SHA256_RSA4096 --key "$SIGNING_KEY" \
  --salt '' --do_not_use_ab --do_not_append_vbmeta_image --output_vbmeta_image vbmeta.img
python3 "$AVBTOOL" verify_image --image vbmeta.img --key "$SIGNING_KEY"
cp vbmeta.img "$id.vbmeta"
```

签名文件位于 AndariumCore 的 Resources/BootTrust。新增版本时同步更新 BootTrust.swift 内的受信任镜像摘要。若使用自己的密钥，需替换公钥、固定摘要并重签所有镜像。

## 为什么有的 Google 应用无法下载

2026-12-13 在独立 Google Play 版实例中检查到 GSF、Play 服务、商店与 GPS 声明，未检测到 NFC、HCE 或低功耗蓝牙声明。启动状态为 unlocked / orange。Google 在 2026-12-12 更新的[支持设备清单](https://storage.googleapis.com/play_public/supported_devices.html)中未列出 Andarium Virtual Device。可在 Play 商店「头像 → 设置 → 关于」检查当前实例的 [Play 保护机制认证](https://support.google.com/googleplay/answer/7165974)。注册 GSF ID 不会授予设备认证。

- [Google 钱包](https://support.google.com/wallet/answer/12200245)的非接触支付有 NFC 和设备安全要求，本虚拟机不支持碰一碰支付。
- [查找中心](https://support.google.com/android/answer/14796936)使用蓝牙参与附近物品的离线查找。可通过[网页版](https://www.google.com/android/find/)查找同一账号下符合条件的设备。
- [Google Play 过滤机制](https://developer.android.com/google/play/filters)会根据设备功能和应用发布配置等限制分发。上述功能限制无法单独证明两款应用被过滤的具体原因。本次未读取用户账号或商店后台记录。

## iPhone 显示区域

默认从系统安全区顶部显示 Android，底部延伸至屏幕边缘。请从 Android 状态栏下拉通知，屏幕物理顶边仍由 iOS 管理。若已选过全屏，可在首页「屏幕区域」选择「延伸到底部」（Extend to bottom），下次启动生效。分辨率调整不会改变这个起点。

## Mac 上直接试用

Mac 启动脚本仅适用于已准备本地运行文件的开发机。GitHub 仓库不含个人数据盘、设备身份或私钥。在开发机的 Androvia 文件夹里双击 **启动 Androvia 02.command**。02 已经完成首次设置，点击主屏的 **Play Store** 即可进入登录流程。原来的 **启动 Androvia 01.command** 仍打开 01。两个实例有各自的设备身份和数据盘。运行中保留终端，退出时请在 Android 内正常关机。运行文件与数据在隐藏的 `.build/AndroviaLab`，清理构建文件时请保留这个目录。

如果在首次设置确认 Google 服务和云备份后一直转圈，新实例可先在登录页点 **Skip**，在 Seedvault 恢复页选 **Skip**，完成桌面设置后再打开商店。此路径已在 Mac 通过测试，用户反馈可登录和下载。登录后首次设置中的云备份问题仍待复现。

## Google 钱包与查找中心

在 Android 运行期间，打开侧边设置的「高级选项 → Google Play 与设备注册」，点「检查当前虚拟机」。可查看 Play 商店、Play 服务、NFC、主机卡模拟、GPS 和低功耗蓝牙的可用情况。检查不会读取账号或设备标识。

- 商店显示设备不兼容时，先核对 Play 商店「设置 → 关于」中的 Play 保护机制认证。GSF 注册不改变 Play Integrity。应用能否下载还取决于 Google Play 的设备目录、地区及账号。
- 当前镜像不提供 NFC 或 HCE，无法使用 Google 钱包的碰一碰支付。缺少这些能力不能单独证明商店筛选原因。
- [查找中心网页版](https://www.google.com/android/find/)可用于查找同一账户的受支持设备。虚拟机的位置和蓝牙取决于宿主授权与配置，不能保证虚拟机加入离线查找网络。

## Google 设备注册

**当前限制**　实测 Play 服务 26.11.36 在设备签到成功后仍拒绝向 Androvia 读取组件提供 GSF ID，界面可能持续提示等待。尚未验证这一版本上的自动复制。读取受限本身无法说明设备是否注册，也不能用来判断云备份失败的原因。

已安装 Androvia 的用户可用原侧载工具和同一签名账号更新 `Androvia.ipa`，保留应用标识，无需重新导入镜像。请勿先卸载应用。

1. 正常启动 Google Play 版 Android，联网打开一次 Play 商店。
2. 打开 Androvia 侧边按键里的 **设置 → 高级选项 → Google Play 与设备注册 → 未认证设备注册 → 读取 GSF ID**。此操作会在虚拟机内安装或更新一个无联网权限的读取组件。若暂时没有 ID，等 Google 服务完成初始化后再重试。
3. 点 **复制并打开注册页**。在 [Google 未认证设备注册页](https://www.google.com/android/uncertified/) 登录，手动粘贴十进制 ID 并确认提交。也可只复制 ID。剪贴板内容限本机，5 分钟后失效。

读取的是当前 Android 主用户的 Google 服务框架 ID。应用不会使用 SSAID 代替，也不会把 ID 写进链接。Google 决定能否注册，注册不保证通过 Play Integrity。

## 恢复和回退

运行 Android 时，在侧边按键的 **设置 → 重启与关机** 里选择重启系统、重启到 Recovery 或关机。确认前请保存工作。关机后在首页打开 **系统恢复与安装**，顶部可直接安装系统、备份与恢复、启动系统或进入 Lineage Recovery。触控操作由 Androvia 提供，未刷入 TWRP。

- **安装与更新**。恢复页支持从文件或 HTTPS 直链安装兼容包。ZIP 只接受指定版本，应用不执行 ZIP 脚本。预置的 EROFS 布局与 ZIP 里的组件在 iPhone 上组合成新的只读系统盘。签名和整盘校验通过后才会发布到启动列表。
- **数据迁移**。各镜像默认使用独立数据盘。当前系统正常关机、目标尚无实例且二者属于同一兼容构建时，可选「复制当前数据并切换」。该选项复制应用、账号和 Android 设备身份，原盘和原快照会保留。普通数据快照只恢复所属实例的数据。清除虚拟机会删除当前实例的数据和快照。
- **试启动与回退**。若试启动未完成，彻底关闭并重开 Androvia 会自动回到上次确认的系统。启动成功的依据是 Android 报告启动完成。若已到桌面但 Play 登录失败，可在恢复页手动选回原版。两边的数据不会合并。
- **触控恢复**。创建虚拟机后可在恢复页备份和恢复数据，或单独进入 Lineage Recovery，点底部箭头移动、点确认执行。恢复出厂设置会清除当前数据，切换镜像无需执行此操作。
- **兼容范围**。目前提供两种 Android 17 系统配置。安装器要求 r33 相同的启动、system、vendor、odm 和数据盘布局，仅允许替换 product 和 system_ext。暂不支持任意 ROM、其他 Android 大版本、通用刷机 ZIP 或自动检查更新。

## 项目致谢

特别感谢 **Yi Xie（imxieyi）** 与 Kernarium、Andarium 社区。完整的[项目致谢](致谢.md)列出了系统来源、工具、适配参考和设计灵感。应用内打开 **信息 → 项目致谢与开源许可** 可阅读致谢、上游版权声明和许可证全文。

## 镜像与开发

本地 Google 镜像基于 Andarium r33 和 MindTheGapps 17 arm64，包含 GSF、Play 服务 APEX、Play 商店和配套权限配置，去掉了依赖 USB 的 Android Switch 和迁移声明。兼容性参考 [Kernarium PR #16](https://github.com/imxieyi/Kernarium/pull/16)。首次启动、Google 账号、设备认证及商店下载仍需在真机上验证。请仅供个人测试，勿分发包含 Google 组件的镜像。

Xcode 工程仍在 `Andarium/Andarium.xcodeproj`。构建、镜像和签名说明见 [Androvia 开发说明](Andarium/Androvia.md)。隐藏目录 `.build` 内含私钥，勿公开或随意清理。

---

Kernarium
===

Run a real Linux kernel natively on iOS, through the magic of [User-mode Linux](https://en.wikipedia.org/wiki/User-mode_Linux).

## Apps

### Andarium

The app was released on App Store but removed by Apple later due to violation of App Review Guidelines:
```
Guideline 2.5.2 & 1.1 - Performance - Software Requirements


We noticed that the app includes functionality that isn’t focused on the experience for supported Apple platforms.


Specifically, your app allows users to replicate Android operating systems on iOS platforms.
```

An Android emulator app built on the Kernarium runtime is **no longer** available for download in App Store. Source code is available under [`Andarium/`](/Andarium/).

#### Sideloading

You can sideload the app with [AltStore](https://altstore.io) or [SideStore](https://sidestore.io).

The easy way is to add the source, so updates show up in AltStore or SideStore:

```
https://raw.githubusercontent.com/imxieyi/Kernarium/main/sideload/source.json
```

Alternatively, install the IPA from [releases](https://github.com/imxieyi/Kernarium/releases) by hand:

1. Download `Andarium-<version>.ipa` on the device. It's about 1 GB.
2. Open AltStore or SideStore, tap `+` in **My Apps** and pick the IPA.

A few things to know:

- iOS 26 or later is required.
- A free Apple ID works, but the app expires after 7 days and must be refreshed in AltStore or SideStore.
- With a free Apple ID, Android gets less memory unless your tool keeps the increased memory limit: AltStore 2.2 or later does, SideStore doesn't by default.
- JIT is optional and turns on by itself. To use it, assign the universal script to Andarium in StikDebug once, then open Andarium from StikDebug.
- To update by hand, install the new IPA with the same Apple ID and the same tool. It replaces the old version and keeps your virtual machine.

### Kernarium

A generic Linux emulator app capable of running various Linux distributions. It's still at an early stage of development and isn't ready for release yet. Source code is available under [`Kernarium/`](/Kernarium/).

## Overview

The User-mode Linux kernel is compiled to native arm64 code, then linked to an iOS runtime framework. The kernel runs natively without emulation. Userspace programs are emulated using an [iSH](https://github.com/ish-app/ish)-style threaded interpreter, with SMP support. Guest GPU acceleration is provided by [KosmicKrisp](https://docs.mesa3d.org/drivers/kosmickrisp.html), a translation layer from Vulkan to Metal.

This emulator architecture sits between a full system emulator (like [UTM](https://github.com/utmapp/UTM)) and a full userspace emulator (like [iSH](https://github.com/ish-app/ish)). It combines the benefits of a real Linux kernel and a userspace emulator that only needs to emulate userspace code. It's capable of running advanced workloads including Docker containers, Linux desktops, Wine/Proton and a full Android system at decent speed on modern iOS devices.

## Features

- Kernel
    - Mainline 6.18 LTS kernel for both Linux and Android guests
    - Supports most kernel features, including namespaces, SELinux and more
- CPU emulation
    - Supports `arm64`, `arm32`, `x86_64` guest instructions
    - Both interpreter and JIT execution modes
- GPU acceleration
    - Vulkan 1.4 via [KosmicKrisp](https://docs.mesa3d.org/drivers/kosmickrisp.html)
    - OpenGL 4.6 & GLES 3.2 via [Zink](https://docs.mesa3d.org/drivers/zink.html)
    - Hardware video encoding and decoding (H.264, HEVC; VP9 decoding) via [VideoToolbox](https://developer.apple.com/documentation/videotoolbox)
- Storage
    - Supports virtual disks via UBD driver, with discard support
    - Supports any Linux filesystem including ext2/3/4, erofs, xfs, ...
    - Supports loop devices and FUSE
- Network
    - Full Linux networking stack
    - Guest network access via [libslirp](https://gitlab.freedesktop.org/slirp/libslirp)

## Build or Embed

Point your coding agent at this repo if you want to build the project or embed its runtime in other apps. The agent guide is [`AGENTS.md`](/AGENTS.md), and the documentation is under [`docs/`](/docs/).

Building Android system image requires a powerful remote x86_64 Linux building machine ([requirements](https://source.android.com/docs/setup/start/requirements)). Alternatively, you can download prebuilt images from [releases](https://github.com/imxieyi/Kernarium/releases) and point your coding agent at it.

## License

This project is licensed under GPL-2.0-or-later, except where a file's SPDX header says otherwise; see [`LICENSES/`](/LICENSES/).
