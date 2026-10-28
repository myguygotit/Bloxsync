using System;
using System.IO;
using System.Diagnostics;
using System.Reflection;
using System.Windows.Forms;
using System.Drawing;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace BloxSync
{
    static class Program
    {
        [DllImport("kernel32.dll")]
        static extern IntPtr GetConsoleWindow();

        [DllImport("user32.dll")]
        static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

        const int SW_HIDE = 0;

        [STAThread]
        static int Main(string[] args)
        {
            if (args.Length > 0)
            {
                return RunCli(args);
            }

            // Hide console window when double-clicked so only the desktop GUI is visible
            IntPtr handle = GetConsoleWindow();
            if (handle != IntPtr.Zero)
            {
                ShowWindow(handle, SW_HIDE);
            }

            return RunDesktopApp();
        }

        static int RunDesktopApp()
        {
            try
            {
                string appName = Process.GetCurrentProcess().ProcessName + ".exe";
                using (RegistryKey key = Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Internet Explorer\Main\FeatureControl\FEATURE_BROWSER_EMULATION"))
                {
                    if (key != null)
                    {
                        key.SetValue(appName, 11001, RegistryValueKind.DWord);
                    }
                }
            }
            catch { }

            string nodePath = FindNodeExecutable();
            string binJs = FindBinScript();

            if (string.IsNullOrEmpty(nodePath) || string.IsNullOrEmpty(binJs))
            {
                MessageBox.Show(
                    "Could not locate Node.js or BloxSync scripts.\nPlease ensure Node.js is installed or located in LocalAppData.",
                    "BloxSync Error",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                return 1;
            }

            Process serverProcess = null;
            try
            {
                var startInfo = new ProcessStartInfo
                {
                    FileName = nodePath,
                    Arguments = string.Format("\"{0}\" serve", binJs),
                    WorkingDirectory = Environment.CurrentDirectory,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    WindowStyle = ProcessWindowStyle.Hidden
                };
                serverProcess = Process.Start(startInfo);
            }
            catch (Exception ex)
            {
                MessageBox.Show("Failed to launch BloxSync server: " + ex.Message, "BloxSync", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }

            System.Threading.Thread.Sleep(1200);

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            Form form = new Form
            {
                Text = "BloxSync - Studio & IDE Bridge",
                Width = 1060,
                Height = 720,
                StartPosition = FormStartPosition.CenterScreen,
                BackColor = Color.FromArgb(11, 13, 20),
                MinimumSize = new Size(800, 600)
            };

            WebBrowser browser = new WebBrowser
            {
                Dock = DockStyle.Fill,
                IsWebBrowserContextMenuEnabled = false,
                WebBrowserShortcutsEnabled = true,
                ScriptErrorsSuppressed = true
            };

            browser.Navigate("http://127.0.0.1:38888/");
            form.Controls.Add(browser);

            form.FormClosing += (s, e) =>
            {
                try
                {
                    if (serverProcess != null && !serverProcess.HasExited)
                    {
                        serverProcess.Kill();
                    }
                }
                catch { }
            };

            Application.Run(form);

            try
            {
                if (serverProcess != null && !serverProcess.HasExited)
                {
                    serverProcess.Kill();
                }
            }
            catch { }

            return 0;
        }

        static int RunCli(string[] args)
        {
            string nodePath = FindNodeExecutable();
            string binJs = FindBinScript();

            if (string.IsNullOrEmpty(nodePath) || string.IsNullOrEmpty(binJs))
            {
                Console.WriteLine("[BloxSync Error] Node.js or BloxSync scripts not found.");
                return 1;
            }

            string commandArgs = string.Format("\"{0}\"", binJs);
            foreach (string a in args)
            {
                if (a.Contains(" "))
                {
                    commandArgs += " \"" + a + "\"";
                }
                else
                {
                    commandArgs += " " + a;
                }
            }

            var startInfo = new ProcessStartInfo
            {
                FileName = nodePath,
                Arguments = commandArgs,
                WorkingDirectory = Environment.CurrentDirectory,
                UseShellExecute = false
            };

            try
            {
                using (Process proc = Process.Start(startInfo))
                {
                    proc.WaitForExit();
                    return proc.ExitCode;
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine("[BloxSync Error] " + ex.Message);
                return 1;
            }
        }

        static string FindBinScript()
        {
            string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            string binJs = Path.Combine(exeDir, "bin", "bloxsync.js");
            if (File.Exists(binJs)) return binJs;

            DirectoryInfo parent = Directory.GetParent(exeDir);
            if (parent != null)
            {
                string parentBin = Path.Combine(parent.FullName, "bin", "bloxsync.js");
                if (File.Exists(parentBin)) return parentBin;
            }
            return null;
        }

        static string FindNodeExecutable()
        {
            string pathEnv = Environment.GetEnvironmentVariable("PATH");
            if (!string.IsNullOrEmpty(pathEnv))
            {
                string[] paths = pathEnv.Split(';');
                foreach (string p in paths)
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
