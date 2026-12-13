// 碎城 Shatter City: Windows desktop shell (ShatterCity.exe), built by scripts/build-exe.ps1 with the C# compiler
// that ships with the .NET Framework (C# 5).
//
// The game is the offline page dist/shatter-city.html, embedded in the exe together with the WebView2 .NET libraries
// and WebView2's small native loader. On start the page and the loader are written to %LOCALAPPDATA%\ShatterCity and
// the page opens in WebView2 (the Edge engine that Windows 10/11 already has) under a fixed https host name, so the
// game's saved progress (localStorage) is kept between runs.
//
// F11 or Alt+Enter toggles borderless fullscreen (Esc stays with the game: it pauses). --debug-port=N opens
// Chromium's remote debugging port and DevTools, for testing.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

// shown in the exe's file properties and in Task Manager (the version numbers come from package.json at build time)
[assembly: AssemblyTitle("碎城 Shatter City")]
[assembly: AssemblyDescription("碎城：第一人称城市破坏游戏（Windows 桌面版）")]
[assembly: AssemblyProduct("碎城 Shatter City")]
[assembly: AssemblyCompany("zouyichen2002-droid")]
[assembly: AssemblyCopyright("Copyright (c) 2026 zouyichen2002-droid, MIT License")]

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        // the WebView2 .NET libraries travel inside this exe as resources
        AppDomain.CurrentDomain.AssemblyResolve += (s, e) =>
        {
            byte[] bytes = Resource(new AssemblyName(e.Name).Name + ".dll");
            return bytes == null ? null : Assembly.Load(bytes);
        };
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Run(args);
    }

    // kept out of Main so that nothing touches a WebView2 type before the resolver above is in place
    [MethodImpl(MethodImplOptions.NoInlining)]
    static void Run(string[] args)
    {
        Application.Run(new GameForm(args));
    }

    public static byte[] Resource(string name)
    {
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        {
            if (s == null) return null;
            byte[] b = new byte[s.Length];
            int n = 0;
            while (n < b.Length)
            {
                int r = s.Read(b, n, b.Length - n);
                if (r <= 0) break;
                n += r;
            }
            return b;
        }
    }
}

class GameForm : Form
{
    const string Host = "shatter-city.game";
    readonly string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ShatterCity");
    readonly WebView2 web;
    readonly int debugPort;
    bool full;
    DateTime lastToggle;
    FormWindowState savedState;
    Rectangle savedBounds;

    // F11 / Alt+Enter: the page sees these keys first, so it asks the window to toggle fullscreen
    const string KeysScript = "addEventListener('keydown', function (e) { if (e.repeat) return;"
        + " if (e.key === 'F11' || (e.key === 'Enter' && e.altKey)) { e.preventDefault(); e.stopImmediatePropagation(); chrome.webview.postMessage('fullscreen'); } }, true);";

    public GameForm(string[] args)
    {
        foreach (string a in args)
            if (a.StartsWith("--debug-port=")) int.TryParse(a.Substring("--debug-port=".Length), out debugPort);
        Text = "碎城";
        BackColor = Color.FromArgb(11, 11, 13);
        ClientSize = new Size(1280, 720);
        MinimumSize = new Size(640, 400);
        StartPosition = FormStartPosition.CenterScreen;
        WindowState = FormWindowState.Maximized;
        byte[] ico = Program.Resource("icon.ico");
        if (ico != null) Icon = new Icon(new MemoryStream(ico));
        web = new WebView2();
        web.Dock = DockStyle.Fill;
        web.DefaultBackgroundColor = BackColor;
        Controls.Add(web);
        Load += async (s, e) => await Start();
    }

    async Task Start()
    {
        try
        {
            string app = Path.Combine(root, "app"), bin = Path.Combine(root, "bin");
            Directory.CreateDirectory(app);
            Directory.CreateDirectory(bin);
            WriteIfChanged(Path.Combine(app, "index.html"), Program.Resource("shatter-city.html"));
            WriteIfChanged(Path.Combine(bin, "WebView2Loader.dll"), Program.Resource("WebView2Loader.dll"));
            CoreWebView2Environment.SetLoaderDllFolderPath(bin);
            CoreWebView2EnvironmentOptions options = new CoreWebView2EnvironmentOptions(debugPort > 0 ? "--remote-debugging-port=" + debugPort : null);
            CoreWebView2Environment env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(root, "data"), options);
            await web.EnsureCoreWebView2Async(env);
            CoreWebView2 core = web.CoreWebView2;
            CoreWebView2Settings st = core.Settings;
            // a game, not a browser: no context menu (right click aims), no zoom, no reload or find shortcuts
            st.AreDefaultContextMenusEnabled = false;
            st.AreDevToolsEnabled = debugPort > 0;
            st.AreBrowserAcceleratorKeysEnabled = debugPort > 0;
            st.IsZoomControlEnabled = false;
            st.IsPinchZoomEnabled = false;
            st.IsSwipeNavigationEnabled = false;
            st.IsStatusBarEnabled = false;
            st.IsGeneralAutofillEnabled = false;
            st.IsPasswordAutosaveEnabled = false;
            core.SetVirtualHostNameToFolderMapping(Host, app, CoreWebView2HostResourceAccessKind.Deny);
            core.NewWindowRequested += (s, e) => { e.Handled = true; OpenInBrowser(e.Uri); };
            core.ContainsFullScreenElementChanged += (s, e) => SetFull(core.ContainsFullScreenElement);
            core.WebMessageReceived += (s, e) => { if (e.TryGetWebMessageAsString() == "fullscreen") ToggleFull(); };
            await core.AddScriptToExecuteOnDocumentCreatedAsync(KeysScript);
            core.Navigate("https://" + Host + "/index.html");
            web.Focus();
        }
        catch (WebView2RuntimeNotFoundException)
        {
            DialogResult r = MessageBox.Show(this,
                "碎城需要 Microsoft Edge WebView2 运行时（Windows 10 和 11 一般已经自带）。\n\n点「确定」打开微软的下载页，装好后再打开碎城。",
                "碎城", MessageBoxButtons.OKCancel, MessageBoxIcon.Information);
            if (r == DialogResult.OK) OpenInBrowser("https://go.microsoft.com/fwlink/p/?LinkId=2124703");
            Close();
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, "碎城启动失败：\n\n" + ex.Message, "碎城", MessageBoxButtons.OK, MessageBoxIcon.Error);
            Close();
        }
    }

    // a copy of the game that is already running may hold the loader dll open: skip the write when nothing changed
    static void WriteIfChanged(string path, byte[] data)
    {
        if (data == null) throw new FileNotFoundException("missing embedded resource", path);
        if (File.Exists(path))
        {
            byte[] old = File.ReadAllBytes(path);
            bool same = old.Length == data.Length;
            for (int i = 0; same && i < old.Length; i++) same = old[i] == data[i];
            if (same) return;
        }
        File.WriteAllBytes(path, data);
    }

    static void OpenInBrowser(string url)
    {
        try { Process.Start(url); } catch (Exception) { }
    }

    // the same keys while the window itself has focus (e.g. before the page has loaded)
    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (keyData == Keys.F11 || keyData == (Keys.Alt | Keys.Enter))
        {
            ToggleFull();
            return true;
        }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    // one key press can arrive by both routes: let only the first one count
    void ToggleFull()
    {
        if ((DateTime.UtcNow - lastToggle).TotalMilliseconds < 300) return;
        lastToggle = DateTime.UtcNow;
        SetFull(!full);
    }

    void SetFull(bool on)
    {
        if (on == full) return;
        full = on;
        if (on)
        {
            savedState = WindowState;
            WindowState = FormWindowState.Normal;
            savedBounds = Bounds;
            FormBorderStyle = FormBorderStyle.None;
            Bounds = Screen.FromControl(this).Bounds;
        }
        else
        {
            FormBorderStyle = FormBorderStyle.Sizable;
            Bounds = savedBounds;
            WindowState = savedState;
        }
    }
}
