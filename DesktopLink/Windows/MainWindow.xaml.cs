// SPDX-License-Identifier: GPL-2.0-or-later
using System;
using System.Diagnostics;
using System.Text.Json;
using System.Text;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Threading.Tasks;
using Microsoft.Win32;

namespace Link;
public partial class App : Application {}
public partial class MainWindow : Window
{
    static readonly string Root = AppContext.BaseDirectory;
    string ipa = Path.Combine(Root, "Androvia.ipa");
    string[] ids = [];
    Process? worker;
    bool verifying;
    public MainWindow()
    {
        InitializeComponent();
        RefreshIcon();
        Activated += (_,_) => RefreshIcon();
        Loaded += async (_,_) => {
            ShowFile();
            await Run(false);
            if (Array.IndexOf(Environment.GetCommandLineArgs(),"--smoke") >= 0)
                Application.Current.Shutdown(protocolReceived ? 0 : 1);
            else await UpdateLink(true);
        };
        Closing += (_, e) => { if (worker != null) e.Cancel = true; };
    }
    async void CheckForUpdate(object sender, RoutedEventArgs args) => await UpdateLink(false);

    static async Task<JsonElement> UpdateRequest(string? version = null) {
        var start = new ProcessStartInfo(Path.Combine(Root, "androvia-engine.exe")) {
            RedirectStandardOutput = true, StandardOutputEncoding = Encoding.UTF8,
            UseShellExecute = false, CreateNoWindow = true
        };
        start.ArgumentList.Add("--update");
        if (version != null) start.ArgumentList.Add(version);
        using var process = Process.Start(start) ?? throw new IOException();
        var response = await process.StandardOutput.ReadToEndAsync();
        await process.WaitForExitAsync();
        return JsonSerializer.Deserialize<JsonElement>(response);
    }

    async Task UpdateLink(bool automatic) {
        if (worker != null || !CheckLinkUpdate.IsEnabled) return;
        CheckLinkUpdate.IsEnabled = false;
        bool installing = false;
        try {
            var reply = await UpdateRequest();
            if (!IsVisible || worker != null) return;
            if (!reply.TryGetProperty("version", out var value)) {
                if (!automatic) Status.Text = reply.TryGetProperty("done", out var done)
                    ? done.GetString() : reply.GetProperty("error").GetString();
                return;
            }
            var version = value.GetString() ?? throw new IOException();
            var notes = reply.GetProperty("notes").GetString();
            if (MessageBox.Show(this, notes + "\n\n下载并校验安装包，然后退出 Link 启动安装程序？",
                "Androvia Link " + version, MessageBoxButton.YesNo, MessageBoxImage.Information) != MessageBoxResult.Yes) return;
            installing = true;
            Form.IsEnabled = false;
            Status.Text = "正在下载并校验更新…";
            reply = await UpdateRequest(version);
            if (!IsVisible) return;
            if (!reply.TryGetProperty("installer", out var file)) {
                Status.Text = reply.GetProperty("error").GetString();
                return;
            }
            var path = file.GetString() ?? throw new IOException();
            if (Path.GetFileName(path) != $"Androvia-Link-{version}-Windows-x64.exe") throw new IOException();
            if (Process.Start(new ProcessStartInfo(path) { UseShellExecute = true }) == null) throw new IOException();
            Application.Current.Shutdown();
        } catch {
            if ((!automatic || installing) && worker == null) Status.Text = "更新失败，请稍后重试。";
        } finally {
            CheckLinkUpdate.IsEnabled = true;
            if (installing) Form.IsEnabled = true;
        }
    }

    void RefreshIcon() {
        var mode=Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize","AppsUseLightTheme",1);
        string asset=mode is int value && value==0 ? "Dark.png" : "Light.png";
        var image=new System.Windows.Media.Imaging.BitmapImage(new Uri("pack://application:,,,/"+asset));
        Brand.Source=image;
        Icon=image;
    }
    bool protocolReceived;
    void ShowFile() {
        FileName.Text = File.Exists(ipa) ? Path.GetFileName(ipa) : "请选择 Androvia.ipa";
        FileName.ToolTip = ipa;
        UpdateButton();
    }
    void Changed(object s, RoutedEventArgs e) => UpdateButton();
    void UpdateButton() {
        if (!IsLoaded) return;
        Check.IsEnabled = File.Exists(ipa);
        Jit.IsEnabled = Devices.SelectedIndex >= 0;
        Install.IsEnabled = Devices.SelectedIndex >= 0 && File.Exists(ipa) &&
            Consent.IsChecked == true && Email.Text.Trim().Length > 0 && Password.SecurePassword.Length > 0;
    }
    void Choose(object s,RoutedEventArgs e) {
        var dlg=new OpenFileDialog{Filter="Androvia|*.ipa"};
        if (dlg.ShowDialog()==true) { ipa=dlg.FileName; ShowFile(); }
    }
    void Download(object s,RoutedEventArgs e) => Open("https://github.com/zhangchengzezcz/Androvia/releases/tag/v1.7.0");
    void License(object s,RoutedEventArgs e) => Open(Path.Combine(Root,"README.txt"));
    void Open(string path) {
        try { Process.Start(new ProcessStartInfo(path){UseShellExecute=true}); }
        catch { Status.Text="无法打开链接或文件。"; }
    }
    async void Refresh(object s,RoutedEventArgs e) => await Run(false);
    async void Sign(object s,RoutedEventArgs e) => await Run(true);
    void Send(string value) => worker!.StandardInput.WriteLine(JsonSerializer.Serialize(value));
    void Respond(string value) {
        try { Send(value); } catch { Status.Text="验证会话已结束。"; }
        Code.Clear();
        Prompt.Visibility=Visibility.Collapsed;
    }
    void Cancel(object s,RoutedEventArgs e) => Respond("");
    void Again(object s,RoutedEventArgs e) => Respond("resend");
    void Answer(object s,RoutedEventArgs e) {
        if (verifying && (Code.Password.Length!=6 || !System.Text.RegularExpressions.Regex.IsMatch(Code.Password,"^[0-9]{6}$"))) {
            Status.Text="请输入六位数字。"; return;
        }
        Respond(verifying ? Code.Password : Teams.SelectedIndex.ToString());
    }
    async void EnableJit(object s,RoutedEventArgs e) => await Run(false,true);
    async void CheckFile(object s,RoutedEventArgs e) => await Run(false,check:true);
    async Task Run(bool sign, bool jit=false, bool check=false) {
        Form.IsEnabled=false;
        Status.Text=jit ? "请在 Androvia 首页确认使用 StikDebug。" : sign || check ? "正在检查安装包…" : "正在检测设备…";
        var utf8=new UTF8Encoding(false);
        using var p=new Process {StartInfo=new ProcessStartInfo(Path.Combine(Root,"androvia-engine.exe"),check?"--check":jit?"--jit":sign?"--sign":"--devices"){
            RedirectStandardInput=true,RedirectStandardOutput=true,StandardInputEncoding=utf8,StandardOutputEncoding=utf8,
            UseShellExecute=false,CreateNoWindow=true
        }};
        if (check) {
            p.StartInfo.Arguments="";
            p.StartInfo.ArgumentList.Add("--check");
            p.StartInfo.ArgumentList.Add(ipa);
        }
        worker=p;
        if(!sign && !jit && !check) Devices.Items.Clear();
        try {
            p.Start();
            if(jit) Send(ids[Devices.SelectedIndex]);
            if(sign) {
                Send(ids[Devices.SelectedIndex]); Send(ipa); Send(Email.Text); Send(Password.Password);
            }
            bool finished=false;
            while(await p.StandardOutput.ReadLineAsync() is string line) {
                using var doc=JsonDocument.Parse(line);
                var m=doc.RootElement;
                protocolReceived=true;
                if(m.TryGetProperty("devices",out var d)) {
                    ids=d.Deserialize<string[]>()!;
                    foreach(string id in ids) Devices.Items.Add("USB  ·  "+id[^6..]);
                    if(ids.Length==1) Devices.SelectedIndex=0;
                    Status.Text=ids.Length==0?"请用 USB 连接并解锁设备，信任电脑后刷新。":"请选择目标设备。";
                    finished=true;
                } else if(m.TryGetProperty("teams",out var names)||m.TryGetProperty("verify",out _)) {
                    verifying=names.ValueKind!=JsonValueKind.Array;
                    Form.Visibility=Visibility.Collapsed;
                    Prompt.Visibility=Visibility.Visible;
                    Question.Text=verifying?"输入 Apple 六位验证码":"选择开发团队";
                    Code.Visibility=Resend.Visibility=verifying?Visibility.Visible:Visibility.Collapsed;
                    Teams.Visibility=verifying?Visibility.Collapsed:Visibility.Visible;
                    Methods.Children.Clear();
                    Continue.Visibility=Visibility.Visible;
                    if(verifying) {
                        bool choose=m.GetProperty("choose").GetBoolean();
                        bool sms=m.GetProperty("sms").GetBoolean();
                        Question.Text=choose?"选择 Apple 验证方式":sms?"输入短信六位验证码":"输入受信任设备上的六位验证码";
                        Status.Text=m.GetProperty("retry").GetBoolean()?"上次验证未通过，请重试或切换方式。":"请在三分钟内完成验证。";
                        if(choose) Code.Visibility=Resend.Visibility=Continue.Visibility=Visibility.Collapsed;
                        void Method(string label,string command) {
                            var b=new Button { Content=label, Margin=new Thickness(0,4,8,4) };
                            b.Click+=(_,_)=>Respond(command);
                            Methods.Children.Add(b);
                        }
                        if(choose||sms) Method("发送到受信任设备","devices");
                        foreach(var n in m.GetProperty("numbers").EnumerateArray())
                            Method("短信 · 尾号 "+n.GetProperty("tail").GetString(),"sms:"+n.GetProperty("id").GetUInt32());
                    }
                    if(!verifying) {Teams.ItemsSource=names.Deserialize<string[]>(); Teams.SelectedIndex=0;}
                } else {
                    finished=!m.TryGetProperty("status",out var result);
                    if(finished&&!m.TryGetProperty("done",out result)) result=m.GetProperty("error");
                    Status.Text=result.GetString();
                }
            }
            if(!finished) Status.Text="签名服务意外结束。";
        } catch { Status.Text="无法连接签名服务，请完整解压工具后重试。"; }
        finally {
            if(sign) { Password.Clear(); Consent.IsChecked=false; }
            Code.Clear(); Prompt.Visibility=Visibility.Collapsed;
            worker=null; Form.Visibility=Visibility.Visible; Form.IsEnabled=true; UpdateButton();
        }
    }
}
