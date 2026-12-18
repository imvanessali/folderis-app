using System;
using System.IO;
using System.IO.Compression;
using System.Threading;
using System.Reflection;
using System.Runtime.InteropServices;

// Folderis Windows 安装器（无 UI 框架，系统 API 弹窗）：
// 解压内嵌 payload 到用户目录 → 建快捷方式 → 启动。免管理员。
static class Setup
{
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int MessageBoxW(nint hwnd, string text, string caption, uint type);

    static readonly string LogPath = Path.Combine(
        Path.GetTempPath(), "Folderis-Setup.log");

    static void Log(string message)
    {
        try
        {
            File.AppendAllText(LogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss.fff}] {message}{Environment.NewLine}");
        }
        catch { }
    }

    [STAThread]
    static void Main()
    {
        string appName = "Folderis";
        string installDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Programs", appName);
        string stagingDir = installDir + $".installing-{Guid.NewGuid():N}";
        string backup = installDir + $".previous-{Guid.NewGuid():N}";

        Log($"Starting {appName} setup. Version={Assembly.GetExecutingAssembly().GetName().Version}; " +
            $"OS={Environment.OSVersion}; x64={Environment.Is64BitOperatingSystem}; target={installDir}");

        MessageBoxW(0,
            $"正在安装 {appName}。点击确定后请稍候，Windows 安全扫描可能需要一分钟。\n\n" +
            $"Installing {appName}. Click OK and wait; Windows security scanning may take up to a minute.\n\n" +
            $"安装日志 / Setup log:\n{LogPath}",
            appName, 0x40);

        try
        {
            if (!OperatingSystem.IsWindowsVersionAtLeast(10) || !Environment.Is64BitOperatingSystem)
                throw new PlatformNotSupportedException("Folderis requires Windows 10/11 x64.");
            if (Mutex.TryOpenExisting("Folderis.Sider.Full.Single", out var running))
            {
                running.Dispose();
                throw new InvalidOperationException("请先从系统托盘退出 Folderis。 / Quit Folderis from the system tray first.");
            }
            Directory.CreateDirectory(stagingDir);

            using var res = Assembly.GetExecutingAssembly()
                .GetManifestResourceStream("payload.zip")
                ?? throw new InvalidDataException("安装包缺少 payload.zip / payload.zip is missing");
            Log($"Extracting embedded payload ({res.Length} bytes) to {stagingDir}");
            using (var zip = new ZipArchive(res, ZipArchiveMode.Read))
                zip.ExtractToDirectory(stagingDir);

            foreach (string file in new[] { "Folderis.exe", "Folderis.dll", "coreclr.dll",
                         @"runtime\python\python.exe", @"runtime\skills\skills.py", @"runtime\SKILLS_VERSION" })
            {
                if (!File.Exists(Path.Combine(stagingDir, file)))
                    throw new InvalidDataException("安装包缺少文件 / Missing payload file: " + file);
            }
            if (Directory.Exists(installDir))
            {
                if (!File.Exists(Path.Combine(installDir, "Folderis.exe")))
                    throw new IOException("安装目录已被占用 / Installation directory is occupied: " + installDir);
                Directory.Move(installDir, backup);
                Log($"Previous installation retained at {backup}");
            }
            try { Directory.Move(stagingDir, installDir); }
            catch
            {
                if (Directory.Exists(backup) && !Directory.Exists(installDir))
                    Directory.Move(backup, installDir);
                throw;
            }

            var exe = Path.Combine(installDir, "Folderis.exe");
            if (!File.Exists(exe))
                throw new FileNotFoundException("安装完成后找不到主程序 / Installed app is missing", exe);
            var exeDir = Path.GetDirectoryName(exe)!;

            string desktop = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.Desktop), appName + ".lnk");
            string startMenu = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.StartMenu),
                "Programs", appName + ".lnk");
            MakeShortcut(desktop, exe, exeDir);
            MakeShortcut(startMenu, exe, exeDir);

            Log($"Launching {exe}");
            using var launched = System.Diagnostics.Process.Start(
                new System.Diagnostics.ProcessStartInfo(exe)
                { WorkingDirectory = exeDir, UseShellExecute = true })
                ?? throw new InvalidOperationException("Windows 未能启动 Folderis / Windows did not start Folderis");
            if (launched.WaitForExit(2500))
                throw new InvalidOperationException(
                    $"Folderis 启动后立即退出，代码 {launched.ExitCode}。" +
                    $"请查看 %LOCALAPPDATA%\\Sider\\error.log 和 startup.log / " +
                    $"Folderis exited immediately with code {launched.ExitCode}.");
            Log($"Folderis is still running after startup check. pid={launched.Id}");

            MessageBoxW(0,
                $"{appName} 安装完成，已启动。\n安装位置：{installDir}\n桌面与开始菜单已创建快捷方式。\n\n" +
                $"Installed and launched. Shortcuts created.\n\n安装日志 / Setup log:\n{LogPath}",
                appName, 0x40);
        }
        catch (Exception ex)
        {
            Environment.ExitCode = 1;
            Log("FAILED: " + ex);
            MessageBoxW(0,
                "安装失败 / Install failed:\n\n" + ex.Message +
                "\n\n请把这个日志发给我 / Send this log:\n" + LogPath,
                appName, 0x10);
        }
        finally
        {
            try
            {
                if (Directory.Exists(stagingDir))
                    Directory.Delete(stagingDir, recursive: true);
            }
            catch (Exception ex) { Log("Could not clean staging directory: " + ex.Message); }
        }
    }

    static void MakeShortcut(string lnk, string target, string workDir)
    {
        // PowerShell 建 .lnk：避免引入 COM interop/dynamic（可裁剪、体积小）
        static string PsQuote(string value) => value.Replace("'", "''");
        var script =
            $"$s=(New-Object -ComObject WScript.Shell).CreateShortcut('{PsQuote(lnk)}');" +
            $"$s.TargetPath='{PsQuote(target)}';$s.WorkingDirectory='{PsQuote(workDir)}';$s.Save()";
        var psi = new System.Diagnostics.ProcessStartInfo("powershell.exe")
        { CreateNoWindow = true, UseShellExecute = false };
        psi.ArgumentList.Add("-NoProfile");
        psi.ArgumentList.Add("-NonInteractive");
        psi.ArgumentList.Add("-WindowStyle");
        psi.ArgumentList.Add("Hidden");
        psi.ArgumentList.Add("-Command");
        psi.ArgumentList.Add(script);
        try
        {
            using var process = System.Diagnostics.Process.Start(psi);
            if (process is null || !process.WaitForExit(8000) || process.ExitCode != 0)
                Log($"Shortcut creation did not complete successfully: {lnk}");
            else
                Log($"Shortcut created: {lnk}");
        }
        catch (Exception ex) { Log($"Shortcut creation failed ({lnk}): {ex.Message}"); }
    }
}
