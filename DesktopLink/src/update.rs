// SPDX-License-Identifier: GPL-2.0-or-later
use reqwest::Client;
use semver::Version;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{io::Write, time::Duration};

const API: &str = "https://api.github.com/repos/zhangchengzezcz/Androvia/releases/latest";
const BASE: &str = "https://github.com/zhangchengzezcz/Androvia/releases/download";
const SUFFIX: &str = if cfg!(windows) {
    "Windows-x64.exe"
} else {
    "macOS-arm64.dmg"
};
const INVALID: &str = "没有匹配的正式版安装包或校验信息。";
const NETWORK: &str = "连接 GitHub 失败，请稍后重试。";
type Result<T> = std::result::Result<T, &'static str>;

fn request_error(error: reqwest::Error) -> &'static str {
    match error.status().map(|code| code.as_u16()) {
        Some(403 | 429) => "GitHub 暂时限制了访问，请稍后再检查更新。",
        _ => NETWORK,
    }
}

struct Release {
    version: Version,
    url: String,
    sha: String,
    size: u64,
}

fn select(doc: &Value, installed: Version) -> Result<Option<Release>> {
    if doc["draft"] != false || doc["prerelease"] != false {
        return Err(INVALID);
    }
    let tag = doc["tag_name"].as_str().ok_or(INVALID)?;
    let version = Version::parse(tag.strip_prefix('v').ok_or(INVALID)?).map_err(|_| INVALID)?;
    if !version.pre.is_empty() || !version.build.is_empty() {
        return Err(INVALID);
    }
    if version <= installed {
        return Ok(None);
    }
    let name = format!("Androvia-Link-{version}-{SUFFIX}");
    let asset = doc["assets"]
        .as_array()
        .ok_or(INVALID)?
        .iter()
        .find(|a| a["name"] == name)
        .ok_or(INVALID)?;
    let url = format!("{BASE}/{tag}/{name}");
    let sha = asset["digest"]
        .as_str()
        .and_then(|d| d.strip_prefix("sha256:"))
        .ok_or(INVALID)?;
    let size = asset["size"].as_u64().ok_or(INVALID)?;
    if asset["browser_download_url"] != url
        || sha.len() != 64
        || !sha.bytes().all(|b| b.is_ascii_hexdigit())
        || !(1..=536870912).contains(&size)
    {
        return Err(INVALID);
    }
    Ok(Some(Release {
        version,
        url,
        sha: sha.to_lowercase(),
        size,
    }))
}

pub async fn run(requested: Option<String>) -> Result<()> {
    let client = Client::builder()
        .https_only(true)
        .user_agent("Androvia-Link")
        .connect_timeout(Duration::from_secs(12))
        .build()
        .map_err(|_| NETWORK)?;
    let mut response = client
        .get(API)
        .timeout(Duration::from_secs(20))
        .send()
        .await
        .and_then(|r| r.error_for_status())
        .map_err(request_error)?;
    let mut data = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(|_| NETWORK)? {
        if data.len() + chunk.len() > 1048576 {
            return Err(INVALID);
        }
        data.extend_from_slice(&chunk);
    }
    let doc: Value = serde_json::from_slice(&data).map_err(|_| INVALID)?;
    let Some(release) = select(
        &doc,
        Version::parse(env!("CARGO_PKG_VERSION")).map_err(|_| INVALID)?,
    )?
    else {
        super::send(json!({"done":"已是最新版本。"}));
        return Ok(());
    };
    let version = release.version.to_string();
    let Some(wanted) = requested else {
        let notes: String = doc["body"]
            .as_str()
            .unwrap_or("")
            .chars()
            .take(420)
            .collect();
        super::send(json!({"version":version,"notes":notes}));
        return Ok(());
    };
    if wanted != version {
        return Err("版本已变化，请重新检查。");
    }
    let mut response = client
        .get(&release.url)
        .timeout(Duration::from_secs(300))
        .send()
        .await
        .and_then(|r| r.error_for_status())
        .map_err(request_error)?;
    let dir = tempfile::Builder::new()
        .prefix("Androvia-Link-")
        .tempdir()
        .map_err(|_| "无法创建临时目录。")?;
    let path = dir.path().join(format!("Androvia-Link-{version}-{SUFFIX}"));
    let mut out = std::fs::File::create_new(&path).map_err(|_| "无法创建安装包。")?;
    let mut hash = Sha256::new();
    let mut count = 0u64;
    while let Some(chunk) = response.chunk().await.map_err(|_| NETWORK)? {
        count += chunk.len() as u64;
        if count > release.size {
            return Err(INVALID);
        }
        hash.update(&chunk);
        out.write_all(&chunk)
            .map_err(|_| "写入失败，请检查磁盘空间。")?;
    }
    drop(out);
    if count != release.size
        || hash
            .finalize()
            .iter()
            .map(|v| format!("{v:02x}"))
            .collect::<String>()
            != release.sha
    {
        return Err("安装包校验失败，已丢弃下载。");
    }
    let _ = dir.keep();
    super::send(json!({"installer":path}));
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_newer_stable_platform_builds() {
        let name = format!("Androvia-Link-1.10.0-{SUFFIX}");
        let mut doc = json!({"draft":false,"prerelease":false,"tag_name":"v1.10.0","assets":[{
            "name":name,"browser_download_url":format!("{BASE}/v1.10.0/{name}"),"size":123,
            "digest":format!("sha256:{}","b".repeat(64))}]});
        let check = |v: &Value| select(v, Version::new(1, 9, 0));
        assert!(check(&doc).unwrap().is_some());
        assert!(select(&doc, Version::new(1, 10, 0)).unwrap().is_none());
        doc["prerelease"] = json!(true);
        assert!(check(&doc).is_err());
        doc["prerelease"] = json!(false);
        doc["assets"][0]["browser_download_url"] = json!("https://example.invalid/setup.exe");
        assert!(check(&doc).is_err());
    }
}
