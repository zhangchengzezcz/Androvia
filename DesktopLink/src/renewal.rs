// SPDX-License-Identifier: GPL-2.0-or-later
//! The mobile signer only accepts a private copy of the running Androvia bundle.
#![cfg(any(target_os = "ios", all(test, target_os = "macos")))]
use apple_codesign_quick::ProvisioningProfile;
use idevice::{pairing_file::PairingFile, provider::TcpProvider};
use isideload::{
    anisette::remote_v3::RemoteV3AnisetteProvider,
    auth::apple_account::{
        AppleAccount, TwoFactorCallbackParams, TwoFactorCallbackResponse as Reply,
    },
    dev::{developer_session::DeveloperSession, teams::TeamsApi},
    sideload::{SideloaderBuilder, builder::MaxCertsBehavior, install::install_app},
    util::{
        callbacks::{ExtensionsBehaviorCallbackBox, MaxCertsCallbackBox},
        device::IdeviceInfo,
        keyring_storage::KeyringStorage,
    },
};
use plist::Value;
use std::{
    ffi::{CStr, c_char},
    net::Ipv4Addr,
    path::PathBuf,
    time::{Duration, SystemTime},
};
use zeroize::Zeroizing;

const BASE: &str = "app.orbito.androidvm";
const SERVICE: &str = "app.orbito.link.renewal";
type Notify = extern "C" fn(usize, i32, i32) -> i32;

fn validate(data: &[u8], team: &str, device: &str) -> Result<SystemTime, i32> {
    let profile = ProvisioningProfile::parse(data).map_err(|_| 6)?;
    let ent = profile.entitlements();
    let doc = profile.plist();
    let id = format!("{team}.{BASE}.{team}");
    if ent.get("application-identifier").and_then(Value::as_string) != Some(id.as_str())
        || ent
            .get("com.apple.developer.kernel.increased-memory-limit")
            .and_then(Value::as_boolean)
            != Some(true)
        || !doc
            .get("ProvisionedDevices")
            .and_then(Value::as_array)
            .is_some_and(|list| {
                list.iter().any(|v| {
                    v.as_string()
                        .is_some_and(|d| d.eq_ignore_ascii_case(device))
                })
            })
    {
        return Err(6);
    }
    doc.get("ExpirationDate")
        .and_then(Value::as_date)
        .map(SystemTime::from)
        .ok_or(6)
}

struct Request {
    bundle: PathBuf,
    email: String,
    password: Zeroizing<String>,
    provider: TcpProvider,
    notify: Notify,
    context: usize,
}

async fn renew(req: Request) -> Result<(), i32> {
    let Request {
        bundle,
        email,
        password,
        provider,
        notify,
        context,
    } = req;
    let info_path = bundle.join("Info.plist");
    let mut info = Value::from_file(&info_path).map_err(|_| 1)?;
    let dict = info.as_dictionary_mut().ok_or(1)?;
    let team_id = dict
        .get("CFBundleIdentifier")
        .and_then(Value::as_string)
        .and_then(|id| id.strip_prefix("app.orbito.androidvm."))
        .filter(|s| s.len() == 10 && s.bytes().all(|b| b.is_ascii_alphanumeric()))
        .ok_or(1)?
        .to_owned();
    let device = tokio::time::timeout(Duration::from_secs(12), IdeviceInfo::from_device(&provider))
        .await
        .map_err(|_| 2)?
        .map_err(|_| 2)?;
    let old = std::fs::read(bundle.join("embedded.mobileprovision")).map_err(|_| 1)?;
    let expiry = validate(&old, &team_id, &device.udid)?;
    // Sideloader appends the team once. Restoring the unsuffixed ID here
    // prevents creating a second sandbox on every renewal.
    dict.insert("CFBundleIdentifier".into(), Value::String(BASE.into()));
    info.to_file_binary(&info_path).map_err(|_| 1)?;
    notify(context, 1, 0);
    let anisette = RemoteV3AnisetteProvider::default_provider()
        .map_err(|_| 3)?
        .set_storage(Box::new(KeyringStorage::new(SERVICE.into())));
    let callback = move |params: TwoFactorCallbackParams| async move {
        let phone = params.numbers.first();
        let tail = phone
            .and_then(|p| p.last_two_digits.parse::<i32>().ok())
            .unwrap_or(-1);
        let result = tokio::task::spawn_blocking(move || {
            notify(context, if params.unknown { 3 } else { 2 }, tail)
        })
        .await
        .unwrap_or(-1);
        Ok(match result {
            -2 => Reply::SendToDevices,
            -3 => phone.map(|n| Reply::SendSms(n.id)).unwrap_or(Reply::Abort),
            0..=999999 if !params.unknown => Reply::SubmitCode(format!("{result:06}")),
            _ => Reply::Abort,
        })
    };
    let mut account = AppleAccount::builder(&email)
        .anisette_provider(anisette)
        .err_429_retries(None)
        .login(&password, callback)
        .await
        .map_err(|_| 3)?;
    drop(password);
    let mut session = DeveloperSession::from_account(&mut account)
        .await
        .map_err(|_| 3)?;
    let team = session
        .list_teams()
        .await
        .map_err(|_| 3)?
        .into_iter()
        .find(|t| t.team_id == team_id)
        .ok_or(4)?;
    notify(context, 4, 0);
    let mut signer = SideloaderBuilder::<MaxCertsCallbackBox, ExtensionsBehaviorCallbackBox>::new(
        session, email,
    )
    .storage(Box::new(KeyringStorage::new(SERVICE.into())))
    .max_certs_behavior(MaxCertsBehavior::Error)
    .machine_name("Androvia".into())
    .build();
    let (signed, _) = signer
        .sign_app(
            bundle,
            Some(team),
            true,
            None::<fn(f32) -> std::future::Ready<()>>,
            None,
            Some(&device.udid),
        )
        .await
        .map_err(|_| 5)?;
    let signed_info = Value::from_file(signed.join("Info.plist")).map_err(|_| 6)?;
    let expected = format!("{BASE}.{team_id}");
    if signed_info
        .as_dictionary()
        .and_then(|d| d.get("CFBundleIdentifier"))
        .and_then(Value::as_string)
        != Some(expected.as_str())
    {
        return Err(6);
    }
    let new = std::fs::read(signed.join("embedded.mobileprovision")).map_err(|_| 6)?;
    if validate(&new, &team_id, &device.udid)? <= expiry.max(SystemTime::now()) {
        return Err(7);
    }
    notify(context, 5, 0);
    install_app(&provider, &signed, |_| {})
        .await
        .map_err(|_| 8)?;
    Ok(())
}

/// # Safety
/// The input must be a valid buffer of the specified size.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn androvia_profile_expiry(data: *const u8, length: usize) -> u64 {
    std::panic::catch_unwind(|| {
        let profile =
            ProvisioningProfile::parse(unsafe { std::slice::from_raw_parts(data, length) }).ok()?;
        let expiry = SystemTime::from(profile.plist().get("ExpirationDate")?.as_date()?);
        Some(
            expiry
                .duration_since(SystemTime::UNIX_EPOCH)
                .ok()?
                .as_secs(),
        )
    })
    .ok()
    .flatten()
    .unwrap_or(0)
}

/// # Safety
/// The caller holds all buffers and the callback context until this call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn androvia_renew(
    path: *const c_char,
    peer: *const c_char,
    record: *const u8,
    length: usize,
    email: *const c_char,
    password: *const c_char,
    notify: Notify,
    context: usize,
) -> i32 {
    std::panic::catch_unwind(|| {
        let text = |p| unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned();
        let Ok(ip) = text(peer).parse::<Ipv4Addr>() else {
            return 2;
        };
        if !ip.is_private() && !ip.is_link_local() {
            return 2;
        }
        let Ok(pairing_file) =
            PairingFile::from_bytes(unsafe { std::slice::from_raw_parts(record, length) })
        else {
            return 2;
        };
        let provider = TcpProvider {
            addr: ip.into(),
            scope_id: None,
            pairing_file,
            label: "Androvia".into(),
        };
        let _ = rustls::crypto::ring::default_provider().install_default();
        let Ok(rt) = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
        else {
            return 5;
        };
        let request = Request {
            bundle: PathBuf::from(text(path)),
            email: text(email),
            password: Zeroizing::new(text(password)),
            provider,
            notify,
            context,
        };
        let result = rt.block_on(async {
            tokio::time::timeout(Duration::from_secs(600), renew(request))
                .await
                .unwrap_or(Err(9))
        });
        rt.shutdown_timeout(Duration::from_secs(1));
        result.err().unwrap_or(0)
    })
    .unwrap_or(5)
}

#[cfg(test)]
mod tests {
    use super::*;
    extern "C" fn reject(_: usize, _: i32, _: i32) -> i32 {
        -1
    }

    #[test]
    fn rejects_malformed_profile() {
        assert!(validate(b"invalid", "team", "device").is_err());
        assert_eq!(
            unsafe { androvia_profile_expiry(b"invalid".as_ptr(), 7) },
            0
        );
    }

    #[test]
    fn rejects_invalid_pairing_before_sign_in() {
        for addr in [c"example.invalid", c"127.0.0.1", c"169.254.1.1"] {
            let empty = c"".as_ptr();
            let result = unsafe {
                androvia_renew(
                    empty,
                    addr.as_ptr(),
                    b"invalid".as_ptr(),
                    7,
                    empty,
                    empty,
                    reject,
                    0,
                )
            };
            assert_eq!(result, 2);
        }
    }
}
