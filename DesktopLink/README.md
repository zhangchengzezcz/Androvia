# Androvia Link

Windows 11 x64（C# 与 WPF Fluent）和 Apple 芯片 Mac（macOS 26 以上，SwiftUI 与 Liquid Glass） 上的 USB 安装与手动续签工具。仅接受 [Androvia 1.7.0（30）的原始 Androvia.ipa](https://github.com/zhangchengzezcz/Androvia/releases/tag/v1.7.0)。Windows 运行 EXE 安装程序，Mac 打开 DMG 并将应用拖到「应用程序」。打开工具后选择同版本 IPA。电脑临时目录建议留出 5 GB，手机另需系统镜像与虚拟机数据空间。

Windows 需要 Apple Devices 或带 Apple Mobile Device 驱动的 iTunes，以及系统中文字体。Mac 包为本地临时签名，未经 Apple 公证，Windows 程序未做发布者签名。请先从公开仓库核对下载摘要。系统可能阻止启动。

用 USB 连接已解锁的设备并信任电脑。在工具内选择设备和 IPA，填写 Apple 账户并确认授权，点击签名安装。如有提示，请本人完成双重认证和团队选择。首次使用可能需要在设备上开启开发者模式、信任开发者。Apple 需要允许该团队使用增大内存权限。证书满额时工具会停止，不自动撤销证书。

续签需要在到期前重新连接并使用相同账户、团队和工具。签名后的应用 ID 为 app.orbito.androidvm 加团队后缀。更换工具或团队可能另装副本或更新失败。请先备份虚拟机，保留原应用。没有后台自动续期。

## 更新与本机续签

Link 启动时检查 Androvia 的最新 GitHub 正式版，也支持手动检查。确认后，Link 按当前系统选择安装包，核对发布地址、大小和 GitHub 提供的 SHA-256。Windows 打开安装程序，Mac 打开磁盘映像，退出旧版后拖动替换。更新 Link 不会更新手机上的应用或虚拟机。

支持本机续签的 Androvia 版本可在「信息」中导入本机配对文件。先连接 LocalDevVPN，再用原 Apple 账户完成验证。账户名可选择保存，配对文件保存在本机钥匙串。续签使用当前安装包副本，并核对设备、原签名团队、应用标识、增大内存权限和新到期日。请提前备份数据并在到期前手动续签。桌面 USB 续签仍可使用。

## 隐私和范围

账号验证使用 Apple 服务，第三方 ani.iloader.app 提供 Anisette 验证支持。仅在信任相关服务时操作。工具不主动保存密码或验证码，签名密钥与 Anisette 状态使用系统钥匙串或凭据管理器。设备名称和标识会用于 Apple 开发者注册。也可使用 Xcode 自行构建签名。iOS 签名不会改变 Android 的 Play 设备认证。

## 构建和致谢

界面通过匿名管道调用独立的 Rust 引擎。Windows 使用 .NET 10 和仓库的 Androvia Link 工作流构建。Mac 使用 Mac/build.sh。在 DesktopLink 中使用稳定版 Rust 运行 `cargo test --release --locked` 和 `cargo build --release --locked`。运行生成的程序并给出 `--check Androvia.ipa` 可离线检查包，使用 `--devices` 枚举 USB 设备。源码见 [Androvia](https://github.com/zhangchengzezcz/Androvia/tree/main/DesktopLink)。

本工具按 GNU GPL v2 或更新版本发布，见 LICENSE。感谢 imxieyi 的 [Kernarium / Andarium](https://github.com/imxieyi/Kernarium)、[isideload](https://github.com/nab138/isideload) 和 iLoader、idevice、apple-codesign-quick、Microsoft .NET 与 WPF、Apple SwiftUI 与 Rust 社区。安装和续签流程参考 [AltStore](https://github.com/altstoreio/AltStore) 与 [SideStore](https://github.com/SideStore/SideStore)。第三方依赖和许可见 NOTICES.txt。项目与 Apple、Google 无隶属关系。

## USB 开启 JIT

手机先完成开发者模式、StikDebug 配对和本地隧道配置。连接 USB，解锁手机，停留在 Androvia 首页，选择电脑上的「开启 JIT」并在手机确认。仅在自己刚发起请求时确认。手机通过 StikDebug 的 universal.js 准备本次进程，退出后需重新开启。请以手机首页显示的状态为准。更改虚拟机内存或 CPU 后可能需要重开应用。

请求经 USB 转发到手机的回环接口，不依赖同一 Wi-Fi、AltServer 或公共 JIT 服务器。首次配对、签名、开发者支持文件和第三方工具可能需要联网。受系统版本、VPN 或设备管理策略限制时可能失败。感谢 StikDebug 和 Andarium 的 JIT 支持。

Apple 双重认证支持受信任设备及 Apple 返回的可用短信号码。号码仅显示尾号，验证码请在本机输入。切换方式或重新发送后请使用最新验证码。
