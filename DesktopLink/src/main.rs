// SPDX-License-Identifier: GPL-2.0-or-later
#![cfg_attr(target_os = "windows", windows_subsystem = "windows")]
mod engine;
use eframe::egui::{self, Color32, RichText};
use engine::Event;
use idevice::usbmuxd::UsbmuxdDevice;
use isideload::auth::apple_account::TwoFactorCallbackResponse as Reply;
use std::{
    path::PathBuf,
    sync::mpsc::{self, Receiver, Sender},
    time::Duration,
};
use zeroize::{Zeroize, Zeroizing};

const BLUE: Color32 = Color32::from_rgb(25, 84, 209);
const INK: Color32 = Color32::from_rgb(18, 36, 66);
fn runtime() -> tokio::runtime::Runtime {
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .expect("runtime")
}
fn nearby() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    exe.ancestors()
        .skip(1)
        .take(6)
        .map(|p| p.join("Orbito.ipa"))
        .find(|p| p.is_file())
}
fn main() -> eframe::Result {
    let _ = rustls::crypto::ring::default_provider().install_default();
    isideload::init().expect("isideload");
    let mut args = std::env::args_os().skip(1);
    if args.next().as_deref() == Some(std::ffi::OsStr::new("--check")) {
        let path = args
            .next()
            .map(PathBuf::from)
            .or_else(nearby)
            .expect("IPA path");
        let (_tmp, dir) = engine::prepare(&path).expect("IPA check");
        assert!(dir.join("andarium-system/guest/system.img").is_file());
        let devices = runtime().block_on(engine::devices());
        println!(
            "Verified Orbito 1.3.1 (22), SHA-256 and application structure. USB count: {:?}",
            devices.map(|list| list.len())
        );
        return Ok(());
    }
    let viewport = egui::ViewportBuilder::default()
        .with_inner_size([566., 680.])
        .with_min_inner_size([438., 500.]);
    eframe::run_native(
        "Orbito Link",
        eframe::NativeOptions {
            viewport,
            ..Default::default()
        },
        Box::new(|cc| {
            let mut fonts = egui::FontDefinitions::default();
            for path in [
                "/System/Library/Fonts/STHeiti Light.ttc",
                "C:/Windows/Fonts/msyh.ttc",
                "C:/Windows/Fonts/simhei.ttf",
                "C:/Windows/Fonts/simsun.ttc",
            ] {
                if let Ok(data) = std::fs::read(path) {
                    fonts
                        .font_data
                        .insert("zh".into(), egui::FontData::from_owned(data).into());
                    fonts
                        .families
                        .get_mut(&egui::FontFamily::Proportional)
                        .unwrap()
                        .push("zh".into());
                    break;
                }
            }
            cc.egui_ctx.set_fonts(fonts);
            cc.egui_ctx.set_visuals(egui::Visuals::light());
            cc.egui_ctx.style_mut(|s| {
                s.spacing.item_spacing = egui::vec2(10., 9.);
                s.spacing.interact_size.y = 32.;
                s.visuals.selection.bg_fill = BLUE;
                s.visuals.hyperlink_color = BLUE;
                s.text_styles
                    .insert(egui::TextStyle::Body, egui::FontId::proportional(15.));
                s.text_styles
                    .insert(egui::TextStyle::Button, egui::FontId::proportional(15.));
            });
            Ok(Box::new(Link::new()))
        }),
    )
}
struct Link {
    tx: Sender<Event>,
    rx: Receiver<Event>,
    devices: Vec<UsbmuxdDevice>,
    selected: Option<usize>,
    file: Option<PathBuf>,
    email: String,
    password: String,
    consent: bool,
    otp: String,
    verify: Option<Sender<Reply>>,
    team: Option<(Vec<String>, Sender<usize>)>,
    status: String,
    busy: bool,
    error: bool,
}
impl Drop for Link {
    fn drop(&mut self) {
        self.password.zeroize();
        self.otp.zeroize();
    }
}
impl Link {
    fn new() -> Self {
        let (tx, rx) = mpsc::channel();
        let mut app = Self {
            tx,
            rx,
            devices: vec![],
            selected: None,
            file: nearby(),
            email: String::new(),
            password: String::new(),
            consent: false,
            otp: String::new(),
            verify: None,
            team: None,
            status: String::new(),
            busy: false,
            error: false,
        };
        app.refresh();
        app
    }
    fn refresh(&mut self) {
        self.busy = true;
        self.error = false;
        self.status = "查找 USB 设备…".into();
        self.devices.clear();
        self.selected = None;
        let tx = self.tx.clone();
        std::thread::spawn(move || {
            let found = runtime().block_on(async {
                tokio::time::timeout(Duration::from_secs(10), engine::devices())
                    .await
                    .unwrap_or(Err("连接超时，请重新检测。"))
            });
            let _ = tx.send(Event::Devices(found));
        });
    }
    fn start(&mut self) {
        let Some(d) = self.selected.and_then(|i| self.devices.get(i)).cloned() else {
            return;
        };
        let Some(file) = self.file.clone() else {
            return;
        };
        self.error = false;
        self.busy = true;
        self.consent = false;
        let pw = Zeroizing::new(std::mem::take(&mut self.password));
        let email = self.email.trim().to_lowercase();
        let tx = self.tx.clone();
        std::thread::spawn(move || {
            let result = std::panic::catch_unwind(|| {
                runtime().block_on(async {
                    tokio::time::timeout(
                        Duration::from_secs(1800),
                        engine::sign(file, d, email, pw, tx.clone()),
                    )
                    .await
                    .unwrap_or(Err("操作超时。请先确认设备上的安装状态。"))
                })
            })
            .unwrap_or(Err("操作异常终止。请检查驱动和设备状态。"));
            let _ = tx.send(Event::Finish(result));
        });
    }
    fn receive(&mut self) {
        while let Ok(event) = self.rx.try_recv() {
            match event {
                Event::Devices(res) => {
                    self.busy = false;
                    match res {
                        Ok(ds) => {
                            self.devices = ds;
                            self.selected = (self.devices.len() == 1).then_some(0);
                            self.status = match self.devices.len() {
                                0 => "请通过 USB 连接并解锁设备，信任此电脑后点「刷新」。",
                                1 => "设备已连接。续签请沿用原账号和开发团队。",
                                _ => "请选择要安装的设备。",
                            }
                            .into();
                        }
                        Err(e) => {
                            self.status = e.into();
                            self.error = true;
                        }
                    }
                }
                Event::Status(s) => self.status = s,
                Event::Verify(tx) => {
                    self.otp.zeroize();
                    self.verify = Some(tx);
                }
                Event::Teams(names, tx) => self.team = Some((names, tx)),
                Event::Finish(r) => {
                    self.busy = false;
                    self.verify = None;
                    self.team = None;
                    self.otp.zeroize();
                    self.error = r.is_err();
                    self.status = r.unwrap_or_else(str::to_owned);
                }
            }
        }
    }
    fn panel(ui: &mut egui::Ui, content: impl FnOnce(&mut egui::Ui)) {
        egui::Frame::new()
            .fill(Color32::WHITE)
            .corner_radius(17)
            .inner_margin(17)
            .show(ui, |ui| {
                ui.set_width(ui.available_width());
                content(ui);
            });
    }
    fn target(device: &UsbmuxdDevice) -> String {
        let tail = device
            .udid
            .chars()
            .rev()
            .take(6)
            .collect::<String>()
            .chars()
            .rev()
            .collect::<String>();
        format!("USB  ·  尾号 {tail}")
    }
    fn form(&mut self, ui: &mut egui::Ui) {
        Self::panel(ui, |ui| {
            ui.horizontal(|ui| {
                ui.strong("设备");
                egui::ComboBox::from_id_salt("devices")
                    .width((ui.available_width() - 85.).max(130.))
                    .selected_text(
                        self.selected
                            .map(|i| Self::target(&self.devices[i]))
                            .unwrap_or_else(|| "选择 iPhone 或 iPad".into()),
                    )
                    .show_ui(ui, |ui| {
                        for (i, d) in self.devices.iter().enumerate() {
                            ui.selectable_value(&mut self.selected, Some(i), Self::target(d));
                        }
                    });
                if ui.button("刷新").clicked() {
                    self.refresh();
                }
            });
            ui.separator();
            ui.horizontal(|ui| {
                ui.strong("应用");
                let name = self
                    .file
                    .as_ref()
                    .and_then(|p| p.file_name())
                    .unwrap_or_default()
                    .to_string_lossy();
                ui.add_sized(
                    [ui.available_width() - 84., 30.],
                    egui::Label::new(if name.is_empty() {
                        "请选择 Orbito.ipa"
                    } else {
                        &name
                    })
                    .truncate(),
                )
                .on_hover_text(
                    self.file
                        .as_ref()
                        .map(|p| p.display().to_string())
                        .unwrap_or_default(),
                );
                if ui.button("选择").clicked() {
                    if let Some(f) = rfd::FileDialog::new()
                        .add_filter("Orbito IPA", &["ipa"])
                        .pick_file()
                    {
                        self.file = Some(f);
                    }
                }
            });
        });
        Self::panel(ui, |ui| {
            ui.strong("Apple 账户");
            ui.add(
                egui::TextEdit::singleline(&mut self.email)
                    .hint_text("邮箱地址")
                    .desired_width(f32::INFINITY)
                    .margin(10.),
            );
            ui.add(
                egui::TextEdit::singleline(&mut self.password)
                    .password(true)
                    .hint_text("密码，仅本次使用")
                    .desired_width(f32::INFINITY)
                    .margin(10.),
            );
            ui.label(RichText::new("通过 Apple 验证账户，使用 ani.iloader.app 的 Anisette 服务。签名私钥和验证状态保存在系统钥匙串或凭据管理器。").size(13.).color(Color32::DARK_GRAY));
            ui.checkbox(
                &mut self.consent,
                "允许注册所选设备、申请开发签名并安装 Orbito",
            );
        });
        let ok = self.selected.is_some()
            && self.file.is_some()
            && self.consent
            && !self.email.trim().is_empty()
            && !self.password.is_empty();
        if ui
            .add_enabled(
                ok,
                egui::Button::new(
                    RichText::new("签名并安装  /  续签")
                        .size(17.)
                        .strong()
                        .color(Color32::WHITE),
                )
                .fill(BLUE)
                .corner_radius(14)
                .min_size(egui::vec2(ui.available_width(), 48.)),
            )
            .clicked()
        {
            self.start();
        }
    }
}
impl eframe::App for Link {
    fn update(&mut self, ctx: &egui::Context, _: &mut eframe::Frame) {
        self.receive();
        if self.busy {
            ctx.request_repaint_after(Duration::from_millis(150));
        }
        egui::CentralPanel::default().frame(egui::Frame::new().fill(Color32::from_rgb(240,245,252)).inner_margin(22)).show(ctx,|ui|{
            egui::ScrollArea::vertical().show(ui,|ui|{
                ui.horizontal(|ui|{
                    let (r,_)=ui.allocate_exact_size(egui::vec2(52.,52.),egui::Sense::hover());
                    for (rad,col) in [(23.,BLUE),(15.,Color32::from_rgb(41,146,217)),(7.,Color32::from_rgb(10,166,135))]{
                        ui.painter().circle_stroke(r.center(),rad,egui::Stroke::new(4_f32,col));
                    }
                    ui.vertical(|ui|{
                        ui.label(RichText::new("Orbito Link").size(25.).strong().color(INK));
                        ui.label(RichText::new("iPhone 与 iPad   /   Orbito 1.3.1  (22)").size(13.));
                    });
                });ui.add_space(4.);
                if let Some(ch)=self.verify.clone(){
                    Self::panel(ui,|ui|{
                        ui.heading("Apple 双重认证");
                        ui.label("输入受信任设备或短信中收到的 6 位验证码。");
                        ui.add(egui::TextEdit::singleline(&mut self.otp).password(true).char_limit(6));
                        ui.horizontal(|ui|{
                            if ui.add_enabled(self.otp.len()==6&&self.otp.bytes().all(|b|b.is_ascii_digit()),egui::Button::new("验证")).clicked(){
                                let _=ch.send(Reply::SubmitCode(std::mem::take(&mut self.otp)));self.verify=None;
                            }
                            if ui.button("发送到设备").clicked(){let _=ch.send(Reply::SendToDevices);self.verify=None;}
                            if ui.button("取消").clicked(){let _=ch.send(Reply::Abort);self.verify=None;}
                        });
                    });
                }else if let Some((teams,ch))=self.team.clone(){
                    Self::panel(ui,|ui|{
                        ui.heading("选择开发团队");
                        ui.label("续签请使用原来的团队，切换团队会产生不同的应用标识。");
                        for(i,name) in teams.iter().enumerate(){if ui.button(name).clicked(){let _=ch.send(i);self.team=None;}}
                        if ui.button("取消").clicked(){self.team=None;}
                    });
                }else{
                    ui.add_enabled_ui(!self.busy,|ui|self.form(ui));
                }
                ui.horizontal_wrapped(|ui|{
                    if self.busy{ui.spinner();}
                    ui.colored_label(if self.error{Color32::from_rgb(175,42,30)}else{INK},&self.status);
                });
                ui.add_space(4.);
                ui.horizontal_wrapped(|ui|{
                    ui.hyperlink_to("下载原始 IPA","https://github.com/zhangchengzezcz/Orbito/releases/tag/v1.3.1");
                    if ui.link("GPL 2.0+ 许可").clicked(){self.license(ctx);}
                });
                if ctx.data(|d|d.get_temp::<bool>("show-license".into()).unwrap_or(false)){
                    let mut open=true;
                    egui::Window::new("GNU GPL 2.0 or later").open(&mut open).default_width(440.).vscroll(true).show(ctx,|ui|{
                        ui.label("Orbito Link · isideload · idevice · apple-codesign-quick · egui");
                        ui.label(include_str!("../LICENSE"));
                    });
                    if !open{ctx.data_mut(|d|d.insert_temp("show-license".into(),false));}
                }
            });
        });
    }
}
impl Link {
    fn license(&self, ctx: &egui::Context) {
        ctx.data_mut(|d| d.insert_temp("show-license".into(), true));
    }
}
