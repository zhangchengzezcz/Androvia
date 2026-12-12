# Orbito Link

Windows 11 x64（C# 与 WPF Fluent）和 Apple 芯片 Mac（macOS 26 以上，SwiftUI 与 Liquid Glass） 上的 USB 安装与手动续签工具。仅接受 [Orbito 1.3.1（22）的原始 Orbito.ipa](https://github.com/zhangchengzezcz/Orbito/releases/tag/v1.3.1)。解压工具后将 IPA 放在应用旁边或手动选择。电脑临时目录建议留出 5 GB，手机另需系统镜像与虚拟机数据空间。

Windows 需要 Apple Devices 或带 Apple Mobile Device 驱动的 iTunes，以及系统中文字体。Mac 包为本地临时签名，未经 Apple 公证，Windows 程序未做发布者签名。请先从私有仓库核对下载摘要。系统可能阻止启动。

用 USB 连接已解锁的设备并信任电脑。在工具内选择设备和 IPA，填写 Apple 账户并确认授权，点击签名安装。如有提示，请本人完成双重认证和团队选择。首次使用可能需要在设备上开启开发者模式、信任开发者。Apple 需要允许该团队使用增大内存权限。证书满额时工具会停止，不自动撤销证书。

续签需要在到期前重新连接并使用相同账户、团队和工具。签名后的应用 ID 为 app.orbito.androidvm 加团队后缀。更换工具或团队可能另装副本或更新失败。请先备份虚拟机，保留原应用。没有后台自动续期。

## 隐私和范围

账号验证使用 Apple 服务，第三方 ani.iloader.app 提供 Anisette 验证支持。仅在信任相关服务时操作。工具不主动保存密码或验证码，签名密钥与 Anisette 状态使用系统钥匙串或凭据管理器。设备名称和标识会用于 Apple 开发者注册。也可使用 Xcode 自行构建签名。iOS 签名不会改变 Android 的 Play 设备认证。

## 构建和致谢

界面通过匿名管道调用独立的 Rust 引擎。Windows 使用 .NET 10 和仓库的 Orbito Link 工作流构建。Mac 使用 Mac/build.sh。在 DesktopLink 中使用稳定版 Rust 运行 `cargo test --release --locked` 和 `cargo build --release --locked`。运行生成的程序并给出 `--check Orbito.ipa` 可离线检查包和枚举 USB 设备。源码见 [Orbito](https://github.com/zhangchengzezcz/Orbito/tree/main/DesktopLink)。

本工具按 GNU GPL v2 或更新版本发布，见 LICENSE。感谢 imxieyi 的 [Kernarium / Andarium](https://github.com/imxieyi/Kernarium)、[isideload](https://github.com/nab138/isideload) 和 iLoader、idevice、apple-codesign-quick、Microsoft .NET 与 WPF、Apple SwiftUI 与 Rust 社区。安装和续签流程参考 [AltStore](https://github.com/altstoreio/AltStore) 与 [SideStore](https://github.com/SideStore/SideStore)。第三方依赖和许可见 NOTICES.txt。项目与 Apple、Google 无隶属关系。
