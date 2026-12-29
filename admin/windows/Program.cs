using System;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

[assembly: AssemblyTitle("Mini Business Admin")]
[assembly: AssemblyProduct("Mini Business Admin")]
[assembly: AssemblyVersion("1.0.0.0")]

namespace MiniBusiness.Admin
{
    internal sealed partial class AdminWindow : Form
    {
        // Reserved, local-only origin. Never load a mutable file or remote site.
        private const string Page = "https://admin.mbos.invalid/index.html";
        private readonly WebView2 view = new WebView2 { Dock = DockStyle.Fill };
        private readonly Label status = new Label {
            Text = "جارٍ فتح لوحة الإدارة…", Dock = DockStyle.Fill,
            ForeColor = Color.White, TextAlign = ContentAlignment.MiddleCenter
        };

        [STAThread]
        private static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new AdminWindow());
        }

        private AdminWindow()
        {
            Text = "Mini Business Admin  |  إدارة التجار والاشتراكات";
            BackColor = Color.FromArgb(11, 18, 24);
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            StartPosition = FormStartPosition.CenterScreen;
            var area = Screen.FromPoint(Cursor.Position).WorkingArea;
            using (var display = Graphics.FromHwnd(IntPtr.Zero)) {
                var scale = display.DpiX / 96f;
                MinimumSize = new Size(Math.Min((int)(720*scale), area.Width), Math.Min((int)(540*scale), area.Height));
                Size = new Size(Math.Min((int)(1280*scale), area.Width), Math.Min((int)(860*scale), area.Height));
            }
            view.DefaultBackgroundColor = BackColor;
            Controls.Add(view);
            Controls.Add(status);
            status.BringToFront();
            Shown += Start;
        }

        private async void Start(object sender, EventArgs args)
        {
            try
            {
                string folder = Path.Combine(Environment.GetFolderPath(
                    Environment.SpecialFolder.LocalApplicationData), "MiniBusinessAdmin", "WebView2");
#if ADMIN_TEST
                folder = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "test-profile");
                Opacity = 0;
                ShowInTaskbar = false;
#endif
                var env = await CoreWebView2Environment.CreateAsync(null, folder);
                var options = env.CreateCoreWebView2ControllerOptions();
                options.IsInPrivateModeEnabled = true;
                await view.EnsureCoreWebView2Async(env, options);
                var web = view.CoreWebView2;
                var settings = web.Settings;
                settings.IsPasswordAutosaveEnabled = false;
                settings.IsGeneralAutofillEnabled = false;
                settings.AreDevToolsEnabled = false;
                settings.AreDefaultContextMenusEnabled = false;
                settings.AreBrowserAcceleratorKeysEnabled = false;
                settings.AreHostObjectsAllowed = false;
                settings.IsWebMessageEnabled = false;
                settings.IsStatusBarEnabled = false;
                view.AllowExternalDrop = false;
                web.AddWebResourceRequestedFilter(Page, CoreWebView2WebResourceContext.Document,
                    CoreWebView2WebResourceRequestSourceKinds.All);
                web.WebResourceRequested += (s, e) => {
                    if (e.Request.Uri != Page) return;
                    var html = Assembly.GetExecutingAssembly().GetManifestResourceStream("admin.html");
                    e.Response = env.CreateWebResourceResponse(html, 200, "OK",
                        "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer");
                };
                web.NavigationStarting += (s, e) => { e.Cancel = e.Uri != Page; };
                web.NewWindowRequested += (s, e) => { e.Handled = true; };
                web.PermissionRequested += (s, e) => { e.State = CoreWebView2PermissionState.Deny; };
                web.DownloadStarting += (s, e) => { e.Cancel = true; };
                web.NavigationCompleted += (s, e) => {
                    if (e.IsSuccess) status.Hide();
                    else Fail("تعذّر تحميل الواجهة المحلية. أعد فتح البرنامج.");
                };
#if ADMIN_TEST
                await AttachTests(web);
#endif
                web.Navigate(Page);
            }
            catch (Exception error)
            {
                if (!IsDisposed) Fail("تعذّر تشغيل لوحة الإدارة. تأكد من تثبيت Microsoft Edge WebView2 Runtime ووجود ملفات البرنامج معًا.\n" + error.GetType().Name);
            }
        }

        private void Fail(string message)
        {
            status.Text = message;
            status.Show();
            status.BringToFront();
#if ADMIN_TEST
            File.WriteAllText("result.txt", message);
            Environment.ExitCode = 1;
            Close();
#endif
        }
    }
}
