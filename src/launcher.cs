using System;
using System.IO;
using System.Diagnostics;
using System.Reflection;
using System.Windows.Forms;
using System.Drawing;
using Microsoft.Win32;

[assembly: AssemblyTitle("BloxSync")]
[assembly: AssemblyDescription("Roblox Studio Synchronization Bridge")]
[assembly: AssemblyCompany("BloxSync")]
[assembly: AssemblyProduct("BloxSync")]
[assembly: AssemblyCopyright("Copyright © 2026 BloxSync")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

namespace BloxSync
{
    static class Program
    {
        // Force IE11 rendering mode for the WebBrowser control.
        // Without this the control runs as IE7 and JavaScript barely works.
        static void SetBrowserEmulationMode()
        {
            try
            {
                string exeName = Path.GetFileName(Application.ExecutablePath);
                // 11001 = IE11 edge mode  (11000 = IE11 compat)
                const int IE11_EDGE = 11001;

                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(
                    @"SOFTWARE\Microsoft\Internet Explorer\Main\FeatureControl\FEATURE_BROWSER_EMULATION",
                    writable: true) ?? Registry.CurrentUser.CreateSubKey(
                    @"SOFTWARE\Microsoft\Internet Explorer\Main\FeatureControl\FEATURE_BROWSER_EMULATION"))
                {
                    if (key != null)
                        key.SetValue(exeName, IE11_EDGE, RegistryValueKind.DWord);
                }
            }
            catch { /* best-effort */ }
        }

        [STAThread]
        static int Main(string[] args)
        {
            // Must be called BEFORE WebBrowser is instantiated
            SetBrowserEmulationMode();

            string nodePath = FindNode();
            string binJs = FindBin();

            if (string.IsNullOrEmpty(nodePath) || string.IsNullOrEmpty(binJs))
            {
                MessageBox.Show(
                    "Node.js or BloxSync files could not be found.\nPlease ensure Node.js is installed.",
                    "BloxSync",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information
                );
                return 1;
            }

            string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            Process server = null;
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = nodePath,
                    Arguments = "\"" + binJs + "\" serve",
                    WorkingDirectory = exeDir,
                    UseShellExecute = false,
                    CreateNoWindow = true
                };
                server = Process.Start(psi);
            }
            catch (Exception ex)
            {
                MessageBox.Show("Failed to start server: " + ex.Message, "BloxSync", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }

            // Give Node a moment to bind the port
            System.Threading.Thread.Sleep(1500);

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            Form form = new Form
            {
                Text = "BloxSync - Studio & IDE Bridge",
                Width = 1100,
                Height = 740,
                StartPosition = FormStartPosition.CenterScreen,
                BackColor = Color.FromArgb(10, 12, 16),
                MinimumSize = new Size(860, 600)
            };

            try { form.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); }
            catch { }

            WebBrowser browser = new WebBrowser
            {
                Dock = DockStyle.Fill,
                IsWebBrowserContextMenuEnabled = false,
                WebBrowserShortcutsEnabled = false,
                ScriptErrorsSuppressed = true,
                AllowNavigation = true,
                AllowWebBrowserDrop = false
            };

            // Navigate with cache-bust token so stale HTML is never shown
            string url = "http://127.0.0.1:38888/?t=" + DateTime.UtcNow.Ticks;
            browser.Navigate(url);

            form.Controls.Add(browser);

            form.FormClosing += (s, e) =>
            {
                try { if (server != null && !server.HasExited) server.Kill(); }
                catch { }
            };

            Application.Run(form);

            try { if (server != null && !server.HasExited) server.Kill(); }
            catch { }

            return 0;
        }

        static string FindBin()
        {
            string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            string p1 = Path.Combine(exeDir, "bin", "bloxsync.js");
            if (File.Exists(p1)) return p1;

            DirectoryInfo parent = Directory.GetParent(exeDir);
            if (parent != null)
            {
                string p2 = Path.Combine(parent.FullName, "bin", "bloxsync.js");
                if (File.Exists(p2)) return p2;
            }
            return null;
        }

        static string FindNode()
        {
            string pathEnv = Environment.GetEnvironmentVariable("PATH");
            if (!string.IsNullOrEmpty(pathEnv))
            {
                foreach (string p in pathEnv.Split(';'))
                {
                    if (string.IsNullOrWhiteSpace(p)) continue;
                    string candidate = Path.Combine(p.Trim(), "node.exe");
                    if (File.Exists(candidate)) return candidate;
                }
            }

            string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string portable = Path.Combine(localAppData, "Programs", "node", "node-v20.18.0-win-x64", "node.exe");
            if (File.Exists(portable)) return portable;

            string progFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            string standard = Path.Combine(progFiles, "nodejs", "node.exe");
            if (File.Exists(standard)) return standard;

            return null;
        }
    }
}
