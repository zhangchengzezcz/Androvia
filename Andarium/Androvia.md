# Androvia 开发说明

Androvia 复用 Andarium 的 SwiftUI 宿主、Linux UML 内核和 Android 运行时。开发工程保留原来的目标名称。Androvia 的系统选择由 `OrbitoStore` 管理，`AppEntry` 在进程启动或空闲切换时绑定系统和数据路径。测试实例与主实例各有自己的选择记录。系统盘仍为只读的 ubd0r，数据盘为可写的 ubd1。

## 本地构建

这份桌面工程的 `.build/andarium-system` 和 `.build/kernarium-xcframeworks` 使用匹配的 Andarium 1.2 设备版原始资源。空白工作区需先按 [上游构建说明](README.md#build) 准备相同基线和框架。设备框架不能用于模拟器，界面预览使用 AndariumPreview。

iOS 续签使用 [Androvia Link](../DesktopLink/README.md) 的 Rust 依赖。准备好 Cargo.lock 对应的离线依赖和 Rust 的 iOS 目标后，在仓库根目录执行 `bash DesktopLink/build-renewal.sh aarch64-apple-ios aarch64-apple-ios-sim`，再构建 Xcode 项目。签名组件许可随应用提供。

首次运行签名脚本会在本机生成 Ed25519 密钥和供 Xcode 打包的公钥。私钥只用于系统包签名，需单独安全备份。更换密钥后，旧版应用无法验证新包。应用的侧载签名与此密钥无关。

```sh
python3 Andarium/scripts/androvia-pack.py
Andarium/scripts/androvia-reader.sh
# 先按下节生成 ZIP 组装资源，再构建设备包。
TMPDIR=/private/tmp Andarium/scripts/androvia-ipa.sh
```

在仓库根目录运行，使用 Xcode 27 的开发者工具。若系统选择了 Command Line Tools，先将 DEVELOPER_DIR 设为完整 Xcode 的 Contents/Developer 目录。打包脚本拒绝覆盖已有 IPA。

## 更新与下载

iPhone 和 iPad 共用系统语言和更新页。首次安装记录当前版本，升级后在首页展示一次，用户可从「信息」重新查看。AltStore 使用 [Androvia 软件源](../sideload/source.json)，版本记录对应已发布的原始 IPA。

从 GitHub 下载 Google Play 安装包时使用系统网络路由和 TLS 校验，最多并行请求 64 个分段。代理状态来自网络任务，隧道存在不代表请求一定经过 VPN。断点续传仅复用通过摘要校验的块。

## 重建私有镜像

镜像脚本使用本地文件。输入为原版 r33 系统目录、`.build/MindTheGapps.zip` 和 `.build/erofs-utils-1.9.4.tar.gz`。主机需要 arm64 macOS、Python 3、Clang、Zstandard 与 OpenSSL 3。工具脚本从已校验的本地源码编译，给 dump.erofs 添加扩展属性输出，以便在不经过 macOS 文件系统权限转换的情况下保留原始 Android 元数据。请先移走同名的旧产物。

```sh
Andarium/scripts/androvia-erofs.sh
python3 Andarium/scripts/androvia-image.py
python3 Andarium/scripts/androvia-pack.py .build/androvia-guest Androvia-Android17-Play.androvia
```

1.3 的两个 Xcode 目标还需要本机构建的 .build/androvia-recipe 目录。以下命令另外生成可按固定偏移写入的 EROFS 分区，并从签名目标中提取组装方案。已有同名产物时先移走旧产物。不要移动或重新生成签名密钥。

```sh
python3 Andarium/scripts/androvia-image.py --template
python3 Andarium/scripts/androvia-recipe.py
```

blocks.bin 只包含未由原盘和 ZIP 提供的区间。recipe.json 包含签名布局、整个 ZIP 及下载分段的 SHA-256、数据来源与长度。iOS 校验 ZIP 后从固定区间流式解压，写入只读系统盘的临时副本。自动下载使用 8 MiB 分段，重试时重新校验已下载区间。成功后删除缓存。HTTPS 直链也可安装兼容的签名系统更新。这里没有公网 OTA 服务。

签名覆盖分区布局，布局包含整盘和分区的 SHA-256。打包前使用上游 GPT 工具验证布局、各分区和整盘。应用逐块写入临时目录并校验完整磁盘，验证成功才发布。每个镜像以磁盘摘要为标识，重新构建的不同摘要显示为本地镜像。运行时不对新磁盘复用原版的预翻译库。原版系统仍携带上游随附的 Root 文件，Androvia 不启用这些文件。

## 验证

```sh
ORBITO_LOCAL_TEST="$PWD" xcrun swift test --package-path Andarium/AndariumCore --filter OrbitoStoreTests
```

这会用真实安装包和 ZIP 测试导入、创建实例、模拟数据盘的 APFS 独立复制与拒绝覆盖，同时覆盖损坏、截断、签名不符、数据布局不兼容、试启动中断和手动回退。它不执行 Android。真机验证应覆盖首次向导、Play 登录、应用下载、断电重启和手动回退。


## GSF ID 读取组件

`Andarium/GSFReader` 是虚拟机内的 Android 组件。脚本使用 Android SDK 37、Build Tools 36.0.0 和 JDK 编译。为保留更新能力，请保护并备份 `.build/gsf-reader` 下的本地签名材料。IPA 携带签名后的 APK，未包含私钥。

该组件只读取 GServices 的 android_id，需声明普通读取权限。查询入口受 DUMP 权限和 Shell UID 检查保护。iOS 通过虚拟机已有的内部 ADB 通道安装并查询，无需打开网络 ADB。页面关闭或虚拟机重新启动会清除界面中的 ID。出现空值、权限错误或格式不符时停止复制。


## Xcode 模拟器复现

选择 AndariumPreview 和 iPhone 17。预览运行时模拟 Android 和触控反馈，使用真实的 OrbitoStore、签名校验和磁盘组装。只对预览应用使用以下参数。

1. 安装预览后，在模拟器预览应用的数据目录 Documents 中放入 MindTheGapps.zip。可用 `xcrun simctl get_app_container "iPhone 17" app.orbito.androidvm.Preview data` 定位目录。
2. 以 `-screen welcome -orbitoDisks YES -orbitoFixture YES` 启动一次。导入成功后出现恢复页。再次启动请去掉 fixture 参数。
3. 运行 AndariumPreviewUITests/OrbitoUITests，关闭并行测试以使用同一模拟器。未预置镜像时，切换测试会跳过。联网续传测试可对上面的 Swift 命令另设 `ORBITO_DOWNLOAD_TEST=resume`，以被截断且有一个坏块的本地副本测试从 GitHub 修复区间。
4. 设备版框架只有 ios-arm64 切片。真正的模拟器 Android 启动还需要独立的软件渲染运行时。设备启动、Google 账号和 Play 下载仍需实测。

项目来源与参考见[致谢](致谢.md)。该文件也作为资源进入设备与预览应用。

## 启动校验和 Play Integrity

宿主从应用包读取固定 RSA 公钥与独立 VBMeta，校验受信任的系统盘和启动参数文件。其他兼容镜像使用 Ed25519 签名布局和整盘摘要。启动锁密钥仅存本机钥匙串。宿主检查不覆盖运行时内核、可选 Root ramdisk、数据盘或硬件防回滚，不能替代 Android 原生 AVB 或 Google 设备认证。

维护 Resources/BootTrust 时，使用 AOSP avbtool 1.3 的 SHA256_RSA4096 单哈希描述符，将整盘作为 system.img 输入，使用空盐、无 A/B 后缀、独立 vbmeta.img。验证时两个文件放在同一目录，签名私钥独立保管。更新系统后同步维护可信摘要和对应的 VBMeta 文件。

## 屏幕亮度

iPhone 正常运行期间通过已有的虚拟机内部连接读取 Android 显示百分比和自动模式。手动调节只在前台拥有临时亮度控制权。自动模式使用当前窗口所在屏幕的系统亮度，镜像没有独立的环境光传感器。Recovery 不接管亮度。

## Recovery 标识

Lineage Recovery 运行时，iOS 从共享的低帧率画面识别标题栏和中央标识的位置，在对应区域显示应用的玻璃安卓标。此层不接受触控，不改写系统盘、产品名称或 Recovery 菜单。系统实际使用的设备标识仍为 andarium。
