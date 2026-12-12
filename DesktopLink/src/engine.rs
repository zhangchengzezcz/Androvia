// SPDX-License-Identifier: GPL-2.0-or-later
use apple_codesign_quick::ProvisioningProfile;
use idevice::usbmuxd::{Connection, UsbmuxdAddr, UsbmuxdConnection, UsbmuxdDevice};
use isideload::{
    anisette::remote_v3::RemoteV3AnisetteProvider,
    auth::apple_account::{AppleAccount, TwoFactorCallbackParams, TwoFactorCallbackResponse},
    dev::{developer_session::DeveloperSession, devices::DevicesApi, teams::TeamsApi},
    sideload::{SideloaderBuilder, builder::MaxCertsBehavior, install::install_app},
    util::{
        callbacks::{ExtensionsBehaviorCallbackBox, MaxCertsCallbackBox},
        device::IdeviceInfo,
        keyring_storage::KeyringStorage,
    },
};
use plist::Value;
use sha2::{Digest, Sha256};
use std::{
    fs::File,
    io::{Read, Seek},
    path::{Path, PathBuf},
    sync::mpsc::{self, Sender},
    time::{Duration, SystemTime},
};
use zeroize::Zeroizing;

pub const DIGEST: &str = "2d9af12864a32006b6aa55c02c2c1dc5208d8573067dfdb67e0721a3f2819c9c";
pub const ID: &str = "app.orbito.androidvm";
const SERVICE: &str = "app.orbito.link.signing";
type Result<T> = std::result::Result<T, &'static str>;
pub enum Event {
    Status(String),
    Verify(TwoFactorCallbackParams, Sender<TwoFactorCallbackResponse>),
    Teams(Vec<String>, Sender<usize>),
    Finish(Result<String>),
}

pub async fn devices() -> Result<Vec<UsbmuxdDevice>> {
    let mut c = UsbmuxdConnection::default()
        .await
        .map_err(|_| "无法连接 Apple 设备服务。Windows 请检查 Apple Devices 或 iTunes 驱动。")?;
    let all = c
        .get_devices()
        .await
        .map_err(|_| "无法读取设备列表，请重新连接。")?;
    Ok(all
        .into_iter()
        .filter(|d| d.connection_type == Connection::Usb)
        .collect())
}

fn hash(mut file: impl Read) -> Result<String> {
    let mut h = Sha256::new();
    let mut buf = vec![0; 1024 * 1024];
    loop {
        let n = file.read(&mut buf).map_err(|_| "读取 IPA 失败。")?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    Ok(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

// Extract only a verified release, into a unique temporary directory.
// Hand the directory to the signer so it never modifies the original IPA.
pub fn prepare(path: &Path) -> Result<(tempfile::TempDir, PathBuf)> {
    let mut file = File::open(path).map_err(|_| "请选择从私有 Release 下载的 Androvia.ipa。")?;
    if hash(&mut file)? != DIGEST {
        return Err("安装包校验失败。请使用未修改的 Androvia 1.4.0（23）原始 IPA。");
    }
    file.rewind().map_err(|_| "无法重新读取安装包。")?;
    let tmp = tempfile::tempdir().map_err(|_| "无法创建临时目录。")?;
    let mut archive = zip::ZipArchive::new(file).map_err(|_| "安装包格式错误。")?;
    archive
        .extract(tmp.path())
        .map_err(|_| "解包失败，请检查临时目录是否有 5 GB 可用空间。")?;
    let dir = tmp.path().join("Payload/Androvia.app");
    let info = Value::from_file(dir.join("Info.plist")).map_err(|_| "应用清单读取失败。")?;
    if info
        .as_dictionary()
        .and_then(|d| d.get("CFBundleIdentifier"))
        .and_then(Value::as_string)
        != Some(ID)
    {
        return Err("应用标识不匹配。");
    }
    isideload::sideload::application::Application::new(dir.clone())
        .map_err(|_| "签名引擎无法识别应用结构。")?;
    Ok((tmp, dir))
}

fn profile_ok(
    ent: &plist::Dictionary,
    doc: &plist::Dictionary,
    team: &str,
    udid: &str,
) -> Result<String> {
    let expected = format!("{team}.{ID}.{team}");
    if ent.get("application-identifier").and_then(Value::as_string) != Some(expected.as_str()) {
        return Err("描述文件中的团队或应用标识不符，已停止安装。");
    }
    if ent
        .get("com.apple.developer.kernel.increased-memory-limit")
        .and_then(Value::as_boolean)
        != Some(true)
    {
        return Err("Apple 未授予虚拟机需要的增大内存权限，已停止安装。");
    }
    if !doc
        .get("ProvisionedDevices")
        .and_then(Value::as_array)
        .is_some_and(|list| {
            list.iter()
                .any(|v| v.as_string().is_some_and(|s| s.eq_ignore_ascii_case(udid)))
        })
    {
        return Err("描述文件没有包含这台设备。");
    }
    let exp = doc
        .get("ExpirationDate")
        .and_then(Value::as_date)
        .ok_or("描述文件缺少到期时间。")?;
    if SystemTime::from(exp) <= SystemTime::now() {
        return Err("描述文件已过期。");
    }
    Ok(exp.to_xml_format())
}

pub async fn sign(
    path: PathBuf,
    selected: UsbmuxdDevice,
    email: String,
    password: Zeroizing<String>,
    tx: Sender<Event>,
) -> Result<String> {
    let status = |s: &str| {
        let _ = tx.send(Event::Status(s.to_owned()));
    };
    status("校验 SHA-256 并解包…");
    let (_temp, dir) = prepare(&path)?;
    let usb = devices()
        .await?
        .into_iter()
        .find(|d| d.udid == selected.udid)
        .ok_or("目标设备已断开。")?;
    let provider = usb.to_provider(UsbmuxdAddr::default(), "Androvia Link");
    let device = IdeviceInfo::from_device(&provider)
        .await
        .map_err(|_| "请解锁 iPhone 或 iPad，确认信任此电脑并重新连接。")?;
    if !device.udid.eq_ignore_ascii_case(&selected.udid) {
        return Err("USB 设备发生变化，请重新选择。");
    }
    status("正在与 Apple 验证账号…");
    let provider_v3 = RemoteV3AnisetteProvider::default_provider()
        .map_err(|_| "无法初始化 Anisette。")?
        .set_storage(Box::new(KeyringStorage::new(SERVICE.into())));
    let auth_tx = tx.clone();
    let callback = move |params: TwoFactorCallbackParams| {
        let ch = auth_tx.clone();
        async move {
            let (reply, rx) = mpsc::channel();
            if ch.send(Event::Verify(params, reply)).is_err() {
                return Ok(TwoFactorCallbackResponse::Abort);
            }
            Ok(rx
                .recv_timeout(Duration::from_secs(180))
                .unwrap_or(TwoFactorCallbackResponse::Abort))
        }
    };
    let login = AppleAccount::builder(&email)
        .anisette_provider(provider_v3)
        .err_429_retries(None)
        .login(&password, callback)
        .await;
    drop(password);
    let mut account = login.map_err(|_| "登录取消或失败。请检查 Apple 账号、双重认证和网络。")?;
    status("检查开发团队与设备注册…");
    let mut session = DeveloperSession::from_account(&mut account)
        .await
        .map_err(|_| "无法建立开发者会话，请检查 Apple 开发者账户状态。")?;
    let teams = session
        .list_teams()
        .await
        .map_err(|_| "无法读取开发团队。")?;
    let index = match teams.len() {
        0 => return Err("尚未加入 Apple 开发团队。"),
        1 => 0,
        _ => {
            let (reply, rx) = mpsc::channel();
            tx.send(Event::Teams(
                teams
                    .iter()
                    .map(|t| format!("{} · {}", t.name.as_deref().unwrap_or("Team"), t.team_id))
                    .collect(),
                reply,
            ))
            .map_err(|_| "已取消。")?;
            rx.recv_timeout(Duration::from_secs(180))
                .map_err(|_| "未选择团队。")?
        }
    };
    let team = teams.get(index).ok_or("没有选择团队。")?.clone();
    session
        .ensure_device_registered(&team, &device.name, &device.udid, None)
        .await
        .map_err(|_| "Apple 拒绝注册这台设备，请检查团队设备限额。")?;
    let mut signer = SideloaderBuilder::<MaxCertsCallbackBox, ExtensionsBehaviorCallbackBox>::new(
        session, email,
    )
    .storage(Box::new(KeyringStorage::new(SERVICE.into())))
    .max_certs_behavior(MaxCertsBehavior::Error)
    .machine_name("Androvia Link".into())
    .build();
    status("申请内存权限和描述文件，签名中…");
    let (signed,_)=signer.sign_app(dir,Some(team.clone()),true,None::<fn(f32)->std::future::Ready<()>>,None,Some(&device.udid)).await
        .map_err(|_|"签名失败，请检查开发证书名额、应用 ID、内存权限或系统钥匙串。没有自动撤销其他证书。")?;
    let data = std::fs::read(signed.join("embedded.mobileprovision"))
        .map_err(|_| "签名结果没有描述文件。")?;
    let profile = ProvisioningProfile::parse(&data).map_err(|_| "无法解析描述文件。")?;
    let expiry = profile_ok(
        profile.entitlements(),
        profile.plist(),
        &team.team_id,
        &device.udid,
    )?;
    status("已签名，正在写入设备…");
    let mut last = 0;
    let progress = std::sync::Mutex::new(&mut last);
    install_app(&provider, &signed, |n| {
        if let Ok(mut v) = progress.lock() {
            if n > **v {
                **v = n;
                status(&format!("写入并安装到设备  {n}%"));
            }
        }
    })
    .await
    .map_err(|_| "设备未完成安装。请检查开发者模式、存储空间、连接和签名是否一致。")?;
    Ok(format!("安装完成。描述文件有效期至 {expiry}（UTC）。"))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn correct_hash() {
        assert_eq!(
            hash(&b"abc"[..]).unwrap(),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }
    #[test]
    fn refuses_unknown_ipa() {
        let t = tempfile::NamedTempFile::new().unwrap();
        assert!(prepare(t.path()).is_err());
    }
    #[test]
    fn checks_team_device_expiry_and_memory() {
        let mut ent = plist::Dictionary::new();
        ent.insert(
            "application-identifier".into(),
            Value::String(format!("TEST.{ID}.TEST")),
        );
        let mut doc = plist::Dictionary::new();
        doc.insert(
            "ProvisionedDevices".into(),
            Value::Array(vec!["demo".into()]),
        );
        doc.insert(
            "ExpirationDate".into(),
            Value::Date((SystemTime::now() + Duration::from_secs(7200)).into()),
        );
        assert!(profile_ok(&ent, &doc, "TEST", "demo").is_err());
        ent.insert(
            "com.apple.developer.kernel.increased-memory-limit".into(),
            true.into(),
        );
        assert!(profile_ok(&ent, &doc, "TEST", "demo").is_ok());
        assert!(profile_ok(&ent, &doc, "OTHER", "demo").is_err());
        assert!(profile_ok(&ent, &doc, "TEST", "other").is_err());
        doc.insert(
            "ExpirationDate".into(),
            Value::Date(SystemTime::UNIX_EPOCH.into()),
        );
        assert!(profile_ok(&ent, &doc, "TEST", "demo").is_err());
    }
}
