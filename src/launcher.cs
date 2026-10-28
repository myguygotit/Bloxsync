using System;
using System.IO;
using System.Diagnostics;
using System.Reflection;

namespace BloxSync
{
    class Program
    {
        static int Main(string[] args)
        {
            Console.Title = "BloxSync";

            string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            string binJs = Path.Combine(exeDir, "bin", "bloxsync.js");

            if (!File.Exists(binJs))
            {
                DirectoryInfo parent = Directory.GetParent(exeDir);
                if (parent != null)
                {
                    string parentBin = Path.Combine(parent.FullName, "bin", "bloxsync.js");
                    if (File.Exists(parentBin))
                    {
                        binJs = parentBin;
                    }
                }
            }

            string nodePath = FindNodeExecutable();
            if (string.IsNullOrEmpty(nodePath))
            {
                Console.ForegroundColor = ConsoleColor.Red;
                Console.WriteLine("[BloxSync Error] Node.js runtime not found.");
                Console.ResetColor();
                Console.WriteLine("Please ensure Node.js is installed or located in LocalAppData.");
                Console.WriteLine("Press any key to exit...");
                Console.ReadKey();
                return 1;
            }

            string commandArgs = "";
            if (args.Length == 0)
            {
                commandArgs = string.Format("\"{0}\" serve", binJs);
            }
            else
            {
                commandArgs = string.Format("\"{0}\"", binJs);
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
            }

            var startInfo = new ProcessStartInfo
            {
                FileName = nodePath,
                Arguments = commandArgs,
                WorkingDirectory = Environment.CurrentDirectory,
                UseShellExecute = false,
                RedirectStandardInput = false,
                RedirectStandardOutput = false,
                RedirectStandardError = false
            };

            if (args.Length == 0)
            {
                System.Threading.ThreadPool.QueueUserWorkItem(delegate
                {
                    System.Threading.Thread.Sleep(1500);
                    try
                    {
                        Process.Start(new ProcessStartInfo("http://localhost:38888") { UseShellExecute = true });
                    }
                    catch { }
                });
            }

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
                Console.ForegroundColor = ConsoleColor.Red;
                Console.WriteLine("[BloxSync Process Error] " + ex.Message);
                Console.ResetColor();
                return 1;
            }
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
