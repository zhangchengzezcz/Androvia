// SPDX-License-Identifier: GPL-2.0-or-later
mod engine;
use engine::Event;
use isideload::auth::apple_account::TwoFactorCallbackParams;
fn prompt(p: &TwoFactorCallbackParams) -> serde_json::Value {
    let numbers = p
        .numbers
        .iter()
        .map(|n| {
            let end = n
                .last_two_digits
                .chars()
                .filter(char::is_ascii_digit)
                .take(2)
                .collect::<String>();
            json!({"id":n.id,"tail":end})
        })
        .collect::<Vec<_>>();
    json!({"verify":true,"sms":p.sms,"choose":p.unknown,"retry":p.last_error.is_some(),"numbers":numbers})
}
fn respond(p: &TwoFactorCallbackParams, s: String) -> Reply {
    match s.as_str() {
        "devices" => Reply::SendToDevices,
        "resend" if !p.unknown => Reply::ResendCode,
        v if v.starts_with("sms:") => match v[4..].parse::<u32>() {
            Ok(id) if p.numbers.iter().any(|n| n.id == id) => Reply::SendSms(id),
            _ => Reply::Abort,
        },
        v if !p.unknown && v.len() == 6 && v.bytes().all(|b| b.is_ascii_digit()) => {
            Reply::SubmitCode(s)
        }
        _ => Reply::Abort,
    }
}
#[cfg(test)]
mod verification {
    use super::*;
    use isideload::auth::apple_account::TrustedNumber;
    #[test]
    fn masked_challenge_and_routes() {
        let mut p = TwoFactorCallbackParams {
            unknown: false,
            sms: true,
            last_error: Some("private error".into()),
            selected_number_id: Some(8),
            numbers: vec![TrustedNumber {
                id: 8,
                last_two_digits: "42".into(),
                number_with_dial_code: "private number".into(),
                push_mode: String::new(),
            }],
        };
        assert!(!prompt(&p).to_string().contains("private"));
        assert_eq!(prompt(&p)["numbers"][0]["tail"], "42");
        assert!(matches!(respond(&p, "resend".into()), Reply::ResendCode));
        assert!(matches!(respond(&p, "000012".into()), Reply::SubmitCode(_)));
        for invalid in ["", "1234", "123abc", "sms:5"] {
            assert!(matches!(respond(&p, invalid.into()), Reply::Abort));
        }
        p.unknown = true;
        assert!(matches!(respond(&p, "000012".into()), Reply::Abort));
        assert!(matches!(respond(&p, "sms:8".into()), Reply::SendSms(8)));
        assert!(matches!(
            respond(&p, "devices".into()),
            Reply::SendToDevices
        ));
    }
}
use isideload::auth::apple_account::TwoFactorCallbackResponse as Reply;
use serde_json::json;
use std::{
    io::{self, Write},
    sync::mpsc,
    time::Duration,
};
use zeroize::Zeroizing;

fn send(message: serde_json::Value) {
    println!("{message}");
    let _ = io::stdout().flush();
}
fn input() -> Option<String> {
    let mut s = Zeroizing::new(String::new());
    io::stdin().read_line(&mut s).ok()?;
    serde_json::from_str(&s).ok()
}
fn main() {
    let _ = rustls::crypto::ring::default_provider().install_default();
    isideload::init().expect("isideload");
    if let Err(msg) = run() {
        send(json!({"error":msg}));
        std::process::exit(1);
    }
}
fn run() -> Result<(), &'static str> {
    let mut args = std::env::args_os().skip(1);
    let cmd = args.next().unwrap_or_default();
    if cmd == "--check" {
        let path = args.next().ok_or("缺少 IPA 路径")?;
        let (_tmp, dir) = engine::prepare(path.as_ref())?;
        if !dir.join("andarium-system/guest/system.img").is_file() {
            return Err("缺少系统镜像");
        }
        send(json!({"done":"Orbito 1.3.1 (22) SHA-256 OK"}));
        return Ok(());
    }
    let rt = tokio::runtime::Runtime::new().map_err(|_| "无法启动服务")?;
    let list = rt
        .block_on(async { tokio::time::timeout(Duration::from_secs(10), engine::devices()).await })
        .map_err(|_| "连接超时")??;
    if cmd == "--devices" {
        send(json!({"devices":list.iter().map(|d|&d.udid).collect::<Vec<_>>()}));
        return Ok(());
    }
    if cmd != "--sign" {
        return Err("参数无效");
    }
    let id = input().ok_or("未选择设备")?;
    let file = input().ok_or("安装包无效")?;
    let email = input().ok_or("账户无效")?;
    let pw = Zeroizing::new(input().ok_or("密码无效")?);
    let device = list
        .into_iter()
        .find(|d| d.udid == id)
        .ok_or("设备连接发生变化，请刷新。")?;
    let (tx, rx) = mpsc::channel();
    rt.spawn(async move {
        let result = tokio::time::timeout(
            Duration::from_secs(1800),
            engine::sign(
                file.into(),
                device,
                email.trim().to_lowercase(),
                pw,
                tx.clone(),
            ),
        )
        .await
        .unwrap_or(Err("操作超时，请检查设备安装状态。"));
        let _ = tx.send(Event::Finish(result));
    });
    let (answers, replies) = mpsc::channel();
    std::thread::spawn(move || {
        while let Some(s) = input() {
            if answers.send(s).is_err() {
                break;
            }
        }
    });
    for event in rx {
        match event {
            Event::Status(s) => send(json!({"status":s})),
            Event::Verify(params, ch) => {
                send(prompt(&params));
                let code = replies
                    .recv_timeout(Duration::from_secs(175))
                    .unwrap_or_default();
                let _ = ch.send(respond(&params, code));
            }
            Event::Teams(names, ch) => {
                send(json!({"teams":names}));
                if let Ok(i) = replies
                    .recv_timeout(Duration::from_secs(175))
                    .unwrap_or_default()
                    .parse()
                {
                    let _ = ch.send(i);
                }
            }
            Event::Finish(result) => {
                send(json!({"done":result?}));
                return Ok(());
            }
        }
    }
    Err("服务已中断。")
}
