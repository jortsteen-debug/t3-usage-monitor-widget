// T3 Usage Monitor Widget for Windows: installer, background updater and uninstaller in one file.
// Written for the C# 5 compiler that ships with Windows, so it builds without extra tools.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("T3 Usage Monitor Widget")]
[assembly: AssemblyProduct("T3 Usage Monitor Widget")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8")]

internal sealed class WidgetException : Exception
{
    public WidgetException(string message) : base(message) { }
}

internal static class Widget
{
    public const string Name = "T3 Usage Monitor Widget";
    private const string Downloads = "@@DOWNLOADS@@";
    private const string TaskName = "T3 Usage Monitor Widget update";
    private const string OldTaskName = "T3 Usage Card update";
    private const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\T3UsageMonitorWidget";

    public static string DefaultFolder()
    {
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), Name);
    }

    public static string Exe(string folder) { return Path.Combine(folder, Name + ".exe"); }
    public static string Frontend(string folder) { return Path.Combine(folder, "frontend"); }

    /// Nightly first, then Beta, then stable, when several are installed.
    public static string FindVersion()
    {
        string best = null;
        int bestRank = int.MaxValue;
        foreach (RegistryKey root in new[] { Registry.CurrentUser, Registry.LocalMachine })
        using (RegistryKey list = root.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall"))
        {
            if (list == null) continue;
            foreach (string id in list.GetSubKeyNames())
            using (RegistryKey app = list.OpenSubKey(id))
            {
                if (app == null) continue;
                string version = app.GetValue("DisplayVersion") as string;
                Match name = Regex.Match(app.GetValue("DisplayName") as string ?? "", @"^T3 Code( \((Nightly|Beta)\))?( \d|$)");
                if (!name.Success || version == null || !Regex.IsMatch(version, @"^[0-9A-Za-z.\-]+$")) continue;
                int rank = name.Groups[2].Value == "Nightly" ? 0 : name.Groups[2].Value == "Beta" ? 1 : 2;
                if (rank < bestRank) { best = version; bestRank = rank; }
            }
        }
        return best;
    }

    /// Returns false when there is no build for this T3 Code version yet.
    public static bool Update(string folder, Action<string, int> report)
    {
        string version = FindVersion();
        if (version == null) throw new WidgetException("T3 Code is niet geïnstalleerd op deze pc.");
        string url = Downloads + "/t3-v" + version + "/frontend.zip";

        report("Kaart voor T3 Code " + version + " zoeken...", 0);
        string expected;
        using (var client = new WebClient())
        {
            try { expected = client.DownloadString(url + ".sha256").Trim().ToLowerInvariant(); }
            catch (WebException error)
            {
                var response = error.Response as HttpWebResponse;
                if (response != null && response.StatusCode == HttpStatusCode.NotFound) return false;
                throw new WidgetException("Geen verbinding met GitHub. Controleer je internet en probeer het opnieuw.");
            }
        }

        string stamp = version + " " + expected;
        string stampFile = Path.Combine(folder, "installed.txt");
        string frontend = Frontend(folder);
        if (File.Exists(stampFile) && File.ReadAllText(stampFile).Trim() == stamp && File.Exists(Path.Combine(frontend, "index.html")))
            return true;

        string temp = Path.Combine(folder, ".download");
        DeleteFolder(temp);
        Directory.CreateDirectory(temp);
        try
        {
            string zip = Path.Combine(temp, "frontend.zip");
            Download(url, zip, percent => report("Downloaden...", percent));
            using (SHA256 sha = SHA256.Create())
            using (FileStream file = File.OpenRead(zip))
            {
                string actual = BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "").ToLowerInvariant();
                if (actual != expected) throw new WidgetException("De download is beschadigd. Probeer het opnieuw.");
            }

            report("Installeren...", 100);
            string fresh = Path.Combine(temp, "new");
            ZipFile.ExtractToDirectory(zip, fresh);
            if (!File.Exists(Path.Combine(fresh, "index.html"))) throw new WidgetException("De download is onvolledig.");
            Replace(fresh, frontend);
            File.WriteAllText(stampFile, stamp);
        }
        finally { DeleteFolder(temp); }
        return true;
    }

    private static void Download(string url, string target, Action<int> progress)
    {
        using (var client = new WebClient())
        {
            int last = -1;
            client.DownloadProgressChanged += (s, e) =>
            {
                if (Interlocked.Exchange(ref last, e.ProgressPercentage) != e.ProgressPercentage) progress(e.ProgressPercentage);
            };
            try { client.DownloadFileTaskAsync(new Uri(url), target).GetAwaiter().GetResult(); }
            catch (WebException) { throw new WidgetException("Downloaden is mislukt. Controleer je internet en probeer het opnieuw."); }
        }
    }

    /// Assets first, index.html last: T3 Code reloads its window when index.html changes.
    private static void Replace(string fresh, string frontend)
    {
        var wanted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string file in Directory.GetFiles(fresh, "*", SearchOption.AllDirectories))
        {
            string relative = file.Substring(fresh.Length + 1);
            wanted.Add(relative);
            if (relative == "index.html") continue;
            string target = Path.Combine(frontend, relative);
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            File.Copy(file, target, true);
        }
        string index = Path.Combine(frontend, "index.html");
        File.Copy(Path.Combine(fresh, "index.html"), index, true);
        File.SetLastWriteTimeUtc(index, DateTime.UtcNow);
        foreach (string file in Directory.GetFiles(frontend, "*", SearchOption.AllDirectories))
            if (!wanted.Contains(file.Substring(frontend.Length + 1)))
                try { File.Delete(file); } catch (IOException) { } // still in use: goes with the next update
    }

    public static void Install(string folder, bool autoUpdate, Action<string, int> report)
    {
        try { Directory.CreateDirectory(folder); }
        catch (Exception) { throw new WidgetException("In deze map kan niet worden geschreven. Kies een andere map."); }
        if (!Update(folder, report))
            throw new WidgetException("Voor jouw versie van T3 Code is de kaart nog niet klaar. Probeer het over een uur opnieuw.");

        string self = Application.ExecutablePath;
        if (!string.Equals(self, Exe(folder), StringComparison.OrdinalIgnoreCase)) File.Copy(self, Exe(folder), true);

        using (RegistryKey key = Registry.CurrentUser.CreateSubKey(UninstallKey))
        {
            key.SetValue("DisplayName", Name);
            key.SetValue("DisplayVersion", "1.0.0");
            key.SetValue("DisplayIcon", Exe(folder));
            key.SetValue("InstallLocation", folder);
            key.SetValue("UninstallString", "\"" + Exe(folder) + "\" --uninstall");
            key.SetValue("EstimatedSize", 160000, RegistryValueKind.DWord);
            key.SetValue("NoModify", 1, RegistryValueKind.DWord);
            key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        }

        if (autoUpdate) { StartUpdates(folder); Schtasks("/delete /f /tn \"" + OldTaskName + "\""); }
        else Schtasks("/delete /f /tn \"" + TaskName + "\"");
    }

    private static void StartUpdates(string folder)
    {
        string xml = @"<?xml version=""1.0"" encoding=""UTF-16""?>
<Task version=""1.2"" xmlns=""http://schemas.microsoft.com/windows/2004/02/mit/task"">
  <RegistrationInfo><Description>Werkt de T3 Usage Monitor Widget bij wanneer T3 Code is bijgewerkt.</Description></RegistrationInfo>
  <Triggers><TimeTrigger>
    <Repetition><Interval>PT15M</Interval></Repetition>
    <StartBoundary>" + DateTime.Now.AddMinutes(15).ToString("s") + @"</StartBoundary>
  </TimeTrigger></Triggers>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>true</RunOnlyIfNetworkAvailable>
    <ExecutionTimeLimit>PT30M</ExecutionTimeLimit>
  </Settings>
  <Actions><Exec>
    <Command>" + SecurityElement.Escape(Exe(folder)) + @"</Command>
    <Arguments>--update</Arguments>
  </Exec></Actions>
</Task>";
        string file = Path.Combine(folder, ".task.xml");
        File.WriteAllText(file, xml, Encoding.Unicode);
        try
        {
            if (Schtasks("/create /f /tn \"" + TaskName + "\" /xml \"" + file + "\"") != 0)
                throw new WidgetException("De kaart is geïnstalleerd, maar automatisch bijwerken kon niet worden aangezet.");
        }
        finally { File.Delete(file); }
    }

    private static int Schtasks(string arguments)
    {
        var info = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "schtasks.exe"), arguments)
        {
            UseShellExecute = false,
            CreateNoWindow = true
        };
        using (Process process = Process.Start(info)) { process.WaitForExit(); return process.ExitCode; }
    }

    /// Removes only what the installer put there, in case the folder holds anything else.
    public static void Uninstall(string folder)
    {
        Schtasks("/delete /f /tn \"" + TaskName + "\"");
        DeleteFolder(Frontend(folder));
        DeleteFolder(Path.Combine(folder, ".download"));
        foreach (string name in new[] { "installed.txt", "update.log" }) File.Delete(Path.Combine(folder, name));
        Registry.CurrentUser.DeleteSubKeyTree(UninstallKey, false);

        // A running program can't delete itself, so cmd does it a moment later.
        Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "cmd.exe"),
            "/d /c ping -n 3 127.0.0.1 >nul & del /f /q \"" + Exe(folder) + "\" & rmdir \"" + folder + "\"")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WorkingDirectory = Path.GetTempPath()
        });
    }

    private static void DeleteFolder(string path)
    {
        if (Directory.Exists(path)) Directory.Delete(path, true);
    }
}

internal static class Program
{
    [DllImport("user32.dll")]
    private static extern bool SetProcessDPIAware();

    [STAThread]
    private static int Main(string[] args)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        string folder = args.Where(a => a.StartsWith("--folder=")).Select(a => a.Substring(9)).FirstOrDefault();
        string own = Path.GetDirectoryName(Application.ExecutablePath);

        if (args.Contains("--update")) return RunUpdate(own);

        SetProcessDPIAware();
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        bool silent = args.Contains("--silent");

        if (args.Contains("--uninstall"))
        {
            if (!silent && MessageBox.Show(
                "Kies eerst in T3 Code: Alt > View > Restore Bundled Frontend.\n\nDaarna op OK klikken om de widget te verwijderen.",
                Widget.Name + " verwijderen", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return 1;
            try { Widget.Uninstall(own); return 0; }
            catch (Exception error) { return Report(error, silent); }
        }
        if (silent)
        {
            try
            {
                Widget.Install(Path.GetFullPath(folder ?? Widget.DefaultFolder()), !args.Contains("--no-auto-update"), (text, percent) => { });
                return 0;
            }
            catch (Exception error) { return Report(error, true); }
        }
        Application.Run(new SetupForm(folder ?? Widget.DefaultFolder()));
        return 0;
    }

    private static int Report(Exception error, bool silent)
    {
        if (silent) Console.Error.WriteLine(error.Message);
        else MessageBox.Show(error.Message, Widget.Name, MessageBoxButtons.OK, MessageBoxIcon.Error);
        return 1;
    }

    /// Background run: quiet, and a failure only reaches the log. The next run tries again.
    private static int RunUpdate(string folder)
    {
        string log = Path.Combine(folder, "update.log");
        try
        {
            Widget.Update(folder, (text, percent) => { });
            File.Delete(log);
            return 0;
        }
        catch (Exception error)
        {
            File.WriteAllText(log, DateTime.Now.ToString("s") + " " + error.Message);
            return 1;
        }
    }
}

internal sealed class SetupForm : Form
{
    private readonly TextBox _folder = new TextBox();
    private readonly Button _browse = new Button();
    private readonly CheckBox _autoUpdate = new CheckBox();
    private readonly Label _status = new Label();
    private readonly ProgressBar _progress = new ProgressBar();
    private readonly Button _install = new Button();
    private readonly Button _close = new Button();
    private bool _running;
    private bool _done;

    public SetupForm(string folder)
    {
        string version = Widget.FindVersion();
        SuspendLayout(); // scale once, after every control is in place
        Text = Widget.Name;
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font = new Font("Segoe UI", 9.5f);
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(520, 316);
        BackColor = Color.White;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;

        Controls.Add(new Label { Text = Widget.Name, Font = new Font("Segoe UI Semibold", 15f), Location = new Point(21, 18), AutoSize = true });
        Controls.Add(new Label
        {
            Text = version == null ? "T3 Code is niet gevonden. Installeer eerst T3 Code." : "Je verbruik en limieten in de zijbalk van T3 Code " + version + ".",
            ForeColor = version == null ? Color.Firebrick : Color.DimGray,
            Location = new Point(23, 52),
            AutoSize = true
        });

        Controls.Add(new Label { Text = "Installeren in", Location = new Point(23, 92), AutoSize = true });
        _folder.Text = folder;
        _folder.ReadOnly = true;
        _folder.BackColor = Color.White;
        _folder.SetBounds(26, 114, 366, 25);
        _browse.Text = "Wijzigen...";
        _browse.SetBounds(400, 112, 96, 29);
        _browse.Click += (s, e) => ChooseFolder();

        _autoUpdate.Text = "Automatisch bijwerken als T3 Code wordt bijgewerkt";
        _autoUpdate.Checked = true;
        _autoUpdate.SetBounds(26, 152, 470, 24);

        _status.Text = "Downloadt ongeveer 80 MB en gebruikt 160 MB schijfruimte.";
        _status.ForeColor = Color.DimGray;
        _status.SetBounds(23, 188, 474, 42);
        _progress.SetBounds(26, 232, 470, 8);

        _install.Text = "Installeren";
        _install.Enabled = version != null;
        _install.SetBounds(282, 266, 110, 32);
        _install.Click += async (s, e) => { if (_done) CopyPath(); else await Install(); };
        _close.Text = "Annuleren";
        _close.SetBounds(400, 266, 96, 32);
        _close.Click += (s, e) => Close();

        Controls.AddRange(new Control[] { _folder, _browse, _autoUpdate, _status, _progress, _install, _close });
        AcceptButton = _install;
        CancelButton = _close;
        ActiveControl = _install;
        ResumeLayout(false);
        PerformLayout();
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (_running) e.Cancel = true;
        base.OnFormClosing(e);
    }

    private void ChooseFolder()
    {
        using (var dialog = new FolderBrowserDialog { Description = "Kies waar de map \"" + Widget.Name + "\" moet komen." })
            if (dialog.ShowDialog(this) == DialogResult.OK)
                _folder.Text = Path.GetFileName(dialog.SelectedPath) == Widget.Name ? dialog.SelectedPath : Path.Combine(dialog.SelectedPath, Widget.Name);
    }

    private void CopyPath()
    {
        try { Clipboard.SetText(Widget.Frontend(_folder.Text)); _install.Text = "Gekopieerd"; }
        catch (ExternalException) { _install.Text = "Pad kopiëren"; } // another program holds the clipboard
    }

    private async Task Install()
    {
        string folder = _folder.Text;
        bool autoUpdate = _autoUpdate.Checked;
        var progress = new Progress<KeyValuePair<string, int>>(p => { if (_running) { _status.Text = p.Key; _progress.Value = p.Value; } });
        SetRunning(true);
        string error = null;
        try
        {
            await Task.Run(() => Widget.Install(folder, autoUpdate,
                (text, percent) => ((IProgress<KeyValuePair<string, int>>)progress).Report(new KeyValuePair<string, int>(text, percent))));
        }
        catch (WidgetException failure) { error = failure.Message; }
        catch (Exception failure) { error = "Installeren is mislukt: " + failure.Message; }
        SetRunning(false);

        _status.ForeColor = error == null ? Color.Black : Color.Firebrick;
        if (error != null) { _status.Text = error; _progress.Value = 0; return; }
        _done = true;
        _progress.Value = 100;
        _browse.Enabled = _autoUpdate.Enabled = false;
        _status.Text = "Klaar! Nog één stap, in T3 Code: druk op Alt, kies View > Use Custom Frontend..., plak het gekopieerde pad en kies Trust and Use.";
        _close.Text = "Sluiten";
        CopyPath();
    }

    private void SetRunning(bool running)
    {
        _running = running;
        _status.ForeColor = Color.DimGray;
        _browse.Enabled = _autoUpdate.Enabled = _install.Enabled = _close.Enabled = !running;
    }
}
