// T3 Usage Monitor Widget for Windows: installer, background updater and uninstaller in one file.
// Written for the C# 5 compiler that ships with Windows, so it builds without extra tools.
using System;
using System.Collections.Generic;
using System.Diagnostics;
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
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;

[assembly: AssemblyTitle("T3 Usage Monitor Widget")]
[assembly: AssemblyProduct("T3 Usage Monitor Widget")]
[assembly: AssemblyVersion("1.3.0.0")]
[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8")]

internal sealed class WidgetException : Exception
{
    public WidgetException(string message) : base(message) { }
}

internal sealed class T3App
{
    public string Version;
    public string Resources;
}

/// Reads T3 Code's own web files: some lie loose next to its archive, the rest are inside it.
internal sealed class T3Files
{
    private const string Client = "apps/server/dist/client";
    private readonly string _archive;
    private readonly long _start;
    private readonly Dictionary<string, object> _files;

    private T3Files(string archive, long start, Dictionary<string, object> files)
    {
        _archive = archive;
        _start = start;
        _files = files;
    }

    /// Returns null when the files can't be found; the widget then downloads all of them.
    public static T3Files Open(string resources)
    {
        if (resources == null || !Directory.Exists(resources)) return null;
        foreach (string archive in Directory.GetFiles(resources, "*.asar"))
        {
            try
            {
                using (FileStream file = OpenShared(archive))
                using (var reader = new BinaryReader(file))
                {
                    reader.ReadUInt32();
                    long start = 8 + reader.ReadUInt32();
                    reader.ReadUInt32();
                    string json = Encoding.UTF8.GetString(reader.ReadBytes(reader.ReadInt32()));
                    var parser = new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 1000 };
                    var root = parser.Deserialize<Dictionary<string, object>>(json);
                    var client = Find(root, Client);
                    if (client != null) return new T3Files(archive, start, client);
                }
            }
            catch (Exception) { } // not an archive we can read: try the next one
        }
        return null;
    }

    private static FileStream OpenShared(string path)
    {
        return new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
    }

    private static Dictionary<string, object> Find(Dictionary<string, object> node, string path)
    {
        foreach (string part in path.Split('/'))
        {
            object files, next;
            if (!node.TryGetValue("files", out files) || !((Dictionary<string, object>)files).TryGetValue(part, out next)) return null;
            node = (Dictionary<string, object>)next;
        }
        return node;
    }

    /// The path of a loose file with this content, or null.
    public string Loose(string name, string hash)
    {
        string path = Path.Combine(_archive + ".unpacked", Client.Replace('/', '\\'), name.Replace('/', '\\'));
        if (!File.Exists(path)) return null;
        using (FileStream file = OpenShared(path)) return Widget.Hash(file) == hash ? path : null;
    }

    /// The content of a file inside the archive, or null when it is missing or different.
    public byte[] Packed(string name, string hash)
    {
        var entry = Find(_files, name);
        if (entry == null || !entry.ContainsKey("offset")) return null;
        var content = new byte[Convert.ToInt32(entry["size"])];
        using (FileStream file = OpenShared(_archive))
        {
            file.Position = _start + long.Parse((string)entry["offset"]);
            for (int done = 0; done < content.Length; )
            {
                int read = file.Read(content, done, content.Length - done);
                if (read == 0) return null;
                done += read;
            }
        }
        return Widget.Hash(new MemoryStream(content)) == hash ? content : null;
    }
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
    public static T3App FindApp()
    {
        T3App best = null;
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
                if (rank >= bestRank) continue;
                string icon = (app.GetValue("DisplayIcon") as string ?? "").Split(',')[0].Trim('"');
                string resources = icon.IndexOf('\\') > 0 ? Path.Combine(Path.GetDirectoryName(icon), "resources") : null;
                best = new T3App { Version = version, Resources = resources };
                bestRank = rank;
            }
        }
        return best;
    }

    /// Returns false when there is no build for this T3 Code version yet.
    public static bool Update(string folder, Action<string, int> report)
    {
        T3App app = FindApp();
        if (app == null) throw new WidgetException("T3 Code is not installed on this PC.");
        string url = Downloads + "/t3-v" + app.Version + "/";

        report("Looking for the card for T3 Code " + app.Version + "...", 0);
        string expected = DownloadHash(url + "card.tar.xz");
        if (expected == null) return false;

        string stamp = app.Version + " " + expected;
        string stampFile = Path.Combine(folder, "installed.txt");
        string frontend = Frontend(folder);
        if (File.Exists(stampFile) && File.ReadAllText(stampFile).Trim() == stamp && File.Exists(Path.Combine(frontend, "index.html")))
            return true;

        string temp = Path.Combine(folder, ".download");
        DeleteFolder(temp);
        Directory.CreateDirectory(temp);
        try
        {
            T3Files t3 = T3Files.Open(app.Resources);
            string archive = Path.Combine(temp, "card.tar.xz");
            Download(url + "card.tar.xz", archive, expected, report);

            report("Installing...", 100);
            string card = Path.Combine(temp, "card");
            string fresh = Path.Combine(temp, "new");
            Directory.CreateDirectory(card);
            bool complete = Run("tar.exe", "-xf \"" + archive + "\" -C \"" + card + "\"") == 0
                && Collect(Path.Combine(card, "files"), File.ReadAllLines(Path.Combine(card, "files.txt")), t3, fresh);
            if (!complete)
            {
                // An older Windows without xz, or a T3 Code with different files: download everything.
                DeleteFolder(fresh);
                string zip = Path.Combine(temp, "frontend.zip");
                string all = Path.Combine(temp, "all");
                Download(url + "frontend.zip", zip, DownloadHash(url + "frontend.zip"), report);
                report("Installing...", 100);
                ZipFile.ExtractToDirectory(zip, all);
                if (!Collect(all, List(all), t3, fresh)) throw new WidgetException("The download is incomplete.");
            }
            if (!File.Exists(Path.Combine(fresh, "index.html"))) throw new WidgetException("The download is incomplete.");
            Replace(fresh, frontend);
            File.WriteAllText(stampFile, stamp);
        }
        finally { DeleteFolder(temp); }
        return true;
    }

    /// Puts every listed file in "fresh". Returns false when one is neither downloaded nor part of T3 Code.
    /// T3 Code's loose files are shared with hard links, so they take no extra space.
    private static bool Collect(string downloaded, IEnumerable<string> list, T3Files t3, string fresh)
    {
        var shared = new Dictionary<string, string>();
        foreach (string line in list)
        {
            string hash = line.Substring(0, 64);
            string name = line.Substring(66);
            if (name.Contains("..") || name.Contains(":") || name.StartsWith("/")) return false;
            string target = Path.Combine(fresh, name.Replace('/', '\\'));
            string source = Path.Combine(downloaded, name.Replace('/', '\\'));
            Directory.CreateDirectory(Path.GetDirectoryName(target));

            string loose = t3 == null ? null : t3.Loose(name, hash);
            if (loose != null) { shared[target] = loose; continue; }
            if (File.Exists(source)) { File.Move(source, target); continue; }
            byte[] packed = t3 == null ? null : t3.Packed(name, hash);
            if (packed == null) return false;
            File.WriteAllBytes(target, packed);
        }
        // Before linking, so T3 Code's own files stay as they are. Without NTFS this does nothing.
        Run("compact.exe", "/c /i /q /exe:lzx \"/s:" + fresh + "\"");
        foreach (KeyValuePair<string, string> file in shared)
            if (!CreateHardLink(file.Key, file.Value, IntPtr.Zero)) File.Copy(file.Value, file.Key); // another drive
        return true;
    }

    private static IEnumerable<string> List(string folder)
    {
        foreach (string path in Directory.GetFiles(folder, "*", SearchOption.AllDirectories))
        {
            string hash;
            using (FileStream file = File.OpenRead(path)) hash = Hash(file); // closed before the file is moved
            yield return hash + "  " + path.Substring(folder.Length + 1).Replace('\\', '/');
        }
    }

    public static string Hash(Stream content)
    {
        using (SHA256 sha = SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(content)).Replace("-", "").ToLowerInvariant();
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateHardLink(string link, string existing, IntPtr security);

    /// The published SHA-256 of a download, or null when it does not exist.
    private static string DownloadHash(string url)
    {
        using (var client = new WebClient())
        {
            try { return client.DownloadString(url + ".sha256").Trim().ToLowerInvariant(); }
            catch (WebException error)
            {
                var response = error.Response as HttpWebResponse;
                if (response != null && response.StatusCode == HttpStatusCode.NotFound) return null;
                throw new WidgetException("Can't reach GitHub. Check your internet connection and try again.");
            }
        }
    }

    private static void Download(string url, string target, string expected, Action<string, int> report)
    {
        using (var client = new WebClient())
        {
            int last = -1;
            client.DownloadProgressChanged += (s, e) =>
            {
                if (Interlocked.Exchange(ref last, e.ProgressPercentage) != e.ProgressPercentage) report("Downloading...", e.ProgressPercentage);
            };
            try { client.DownloadFileTaskAsync(new Uri(url), target).GetAwaiter().GetResult(); }
            catch (WebException) { throw new WidgetException("The download failed. Check your internet connection and try again."); }
        }
        using (FileStream file = File.OpenRead(target))
            if (Hash(file) != expected) throw new WidgetException("The download is damaged. Please try again.");
    }

    /// Assets first, index.html last: T3 Code reloads its window when index.html changes.
    private static void Replace(string fresh, string frontend)
    {
        Directory.CreateDirectory(frontend);
        var wanted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string file in Directory.GetFiles(fresh, "*", SearchOption.AllDirectories))
        {
            string relative = file.Substring(fresh.Length + 1);
            wanted.Add(relative);
            if (relative == "index.html") continue;
            string target = Path.Combine(frontend, relative);
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            Move(file, target);
        }
        string index = Path.Combine(frontend, "index.html");
        Move(Path.Combine(fresh, "index.html"), index);
        File.SetLastWriteTimeUtc(index, DateTime.UtcNow);
        foreach (string file in Directory.GetFiles(frontend, "*", SearchOption.AllDirectories))
            if (!wanted.Contains(file.Substring(frontend.Length + 1)))
                try { File.Delete(file); } catch (IOException) { } // still in use: goes with the next update
    }

    /// Never writes into an existing file: it may be shared with T3 Code.
    private static void Move(string source, string target)
    {
        File.Delete(target);
        File.Move(source, target);
    }

    public static void Install(string folder, bool autoUpdate, Action<string, int> report)
    {
        try { Directory.CreateDirectory(folder); }
        catch (Exception) { throw new WidgetException("Can't write to this folder. Choose another one."); }
        if (!Update(folder, report))
            throw new WidgetException("The card isn't ready for your version of T3 Code yet. Try again in an hour.");

        string self = Program.Path;
        if (!string.Equals(self, Exe(folder), StringComparison.OrdinalIgnoreCase)) File.Copy(self, Exe(folder), true);

        using (RegistryKey key = Registry.CurrentUser.CreateSubKey(UninstallKey))
        {
            key.SetValue("DisplayName", Name);
            key.SetValue("DisplayVersion", "1.3.0");
            key.SetValue("DisplayIcon", Exe(folder));
            key.SetValue("InstallLocation", folder);
            key.SetValue("UninstallString", "\"" + Exe(folder) + "\" --uninstall");
            key.SetValue("EstimatedSize", 34000, RegistryValueKind.DWord);
            key.SetValue("NoModify", 1, RegistryValueKind.DWord);
            key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        }

        if (autoUpdate) { StartUpdates(folder); Run("schtasks.exe", "/delete /f /tn \"" + OldTaskName + "\""); }
        else Run("schtasks.exe", "/delete /f /tn \"" + TaskName + "\"");
    }

    private static void StartUpdates(string folder)
    {
        string xml = @"<?xml version=""1.0"" encoding=""UTF-16""?>
<Task version=""1.2"" xmlns=""http://schemas.microsoft.com/windows/2004/02/mit/task"">
  <RegistrationInfo><Description>Updates the T3 Usage Monitor Widget when T3 Code was updated.</Description></RegistrationInfo>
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
            if (Run("schtasks.exe", "/create /f /tn \"" + TaskName + "\" /xml \"" + file + "\"") != 0)
                throw new WidgetException("The card is installed, but automatic updates could not be turned on.");
        }
        finally { File.Delete(file); }
    }

    private static int Run(string program, string arguments)
    {
        var info = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, program), arguments)
        {
            UseShellExecute = false,
            CreateNoWindow = true
        };
        using (Process process = Process.Start(info)) { process.WaitForExit(); return process.ExitCode; }
    }

    /// Removes only what the installer put there, in case the folder holds anything else.
    public static void Uninstall(string folder)
    {
        Run("schtasks.exe", "/delete /f /tn \"" + TaskName + "\"");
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
    public static readonly string Path = Assembly.GetExecutingAssembly().Location;

    [STAThread]
    private static int Main(string[] args)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        string folder = args.Where(a => a.StartsWith("--folder=")).Select(a => a.Substring(9)).FirstOrDefault();
        string own = System.IO.Path.GetDirectoryName(Path);

        if (args.Contains("--update")) return RunUpdate(own);

        bool uninstall = args.Contains("--uninstall");
        if (args.Contains("--silent"))
        {
            try
            {
                if (uninstall) Widget.Uninstall(own);
                else Widget.Install(System.IO.Path.GetFullPath(folder ?? Widget.DefaultFolder()), !args.Contains("--no-auto-update"), (text, percent) => { });
                return 0;
            }
            catch (Exception error) { Console.Error.WriteLine(error.Message); return 1; }
        }
        var window = uninstall ? GlassWindow.Uninstall(own) : GlassWindow.Install(folder ?? Widget.DefaultFolder());
        new Application().Run(window.Window);
        return window.Done ? 0 : 1;
    }

    /// Background run: quiet, and a failure only reaches the log. The next run tries again.
    private static int RunUpdate(string folder)
    {
        string log = System.IO.Path.Combine(folder, "update.log");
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

/// The liquid-glass window, for installing and for uninstalling. Window.xaml holds its looks.
internal sealed class GlassWindow
{
    public readonly Window Window;
    public bool Done { get; private set; }

    private readonly TextBlock _folder, _status;
    private readonly Button _browse, _action, _cancel, _close;
    private readonly CheckBox _autoUpdate;
    private readonly ProgressBar _progress;
    private readonly Theme _theme = new Theme();
    private bool _running;

    private GlassWindow(string heading, string subtitle, string action)
    {
        using (var reader = new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream("Window.xaml")))
            Window = (Window)XamlReader.Parse(_theme.Apply(reader.ReadToEnd()));
        _folder = Find<TextBlock>("Folder");
        _status = Find<TextBlock>("Status");
        _browse = Find<Button>("Browse");
        _action = Find<Button>("Action");
        _cancel = Find<Button>("Cancel");
        _close = Find<Button>("Close");
        _autoUpdate = Find<CheckBox>("AutoUpdate");
        _progress = Find<ProgressBar>("Progress");

        Find<TextBlock>("Heading").Text = heading;
        Find<TextBlock>("Subtitle").Text = subtitle;
        _action.Content = action;
        using (var icon = System.Drawing.Icon.ExtractAssociatedIcon(Program.Path))
            Window.Icon = Find<Image>("Logo").Source = Imaging.CreateBitmapSourceFromHIcon(icon.Handle, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());

        _close.Click += (s, e) => Window.Close();
        _cancel.Click += (s, e) => Window.Close();
        Find<Button>("Minimize").Click += (s, e) => Window.WindowState = WindowState.Minimized;
        Window.Closing += (s, e) => e.Cancel = _running;
        Window.SourceInitialized += (s, e) => _theme.UseBackdrop(Window, Find<Grid>("Surface"));
        Window.Loaded += (s, e) => _action.Focus();

        // The light follows the pointer, as it does on the card.
        var pane = Find<Border>("Pane");
        var shine = (RadialGradientBrush)Window.FindName("Shine");
        Window.MouseMove += (s, e) => shine.Center = shine.GradientOrigin = e.GetPosition(pane);
    }

    public static GlassWindow Install(string folder)
    {
        T3App app = Widget.FindApp();
        var window = new GlassWindow(Widget.Name,
            app == null ? "T3 Code was not found. Install T3 Code first." : "Your usage and limits in the sidebar of T3 Code " + app.Version + ".",
            "Install");
        window._folder.Text = folder;
        window._folder.ToolTip = folder;
        window._status.Text = "Downloads about 11 MB and uses about 34 MB of disk space.";
        window._action.IsEnabled = app != null;
        window._browse.Click += (s, e) => window.ChooseFolder();
        window._action.Click += async (s, e) => { if (window.Done) window.CopyPath(); else await window.RunInstall(); };
        return window;
    }

    public static GlassWindow Uninstall(string folder)
    {
        var window = new GlassWindow("Uninstall the widget?", Widget.Name, "Uninstall");
        window.Find<StackPanel>("Options").Visibility = Visibility.Collapsed;
        window._progress.Visibility = Visibility.Collapsed;
        window._status.Text = "First, in T3 Code, press Alt and choose View > Restore Bundled Frontend. Then click Uninstall.";
        window._action.Click += (s, e) =>
        {
            if (window.Done) { window.Window.Close(); return; }
            try { Widget.Uninstall(folder); }
            catch (Exception error) { window.Show(error.Message, true); return; }
            window.Done = true;
            window.Show("The widget was uninstalled.", false);
            window._cancel.Visibility = Visibility.Collapsed;
            window._action.Content = "Close";
        };
        return window;
    }

    private T Find<T>(string name) where T : class { return (T)Window.FindName(name); }

    private void Show(string text, bool failed)
    {
        _status.Text = text;
        _status.Foreground = failed ? _theme.Error : Window.Foreground;
    }

    private void ChooseFolder()
    {
        using (var dialog = new System.Windows.Forms.FolderBrowserDialog { Description = "Choose where to put the folder \"" + Widget.Name + "\"." })
        {
            if (dialog.ShowDialog(new Owner(Window)) != System.Windows.Forms.DialogResult.OK) return;
            string path = dialog.SelectedPath;
            _folder.Text = Path.GetFileName(path) == Widget.Name ? path : Path.Combine(path, Widget.Name);
            _folder.ToolTip = _folder.Text;
        }
    }

    private sealed class Owner : System.Windows.Forms.IWin32Window
    {
        public Owner(Window window) { Handle = new WindowInteropHelper(window).Handle; }
        public IntPtr Handle { get; private set; }
    }

    private void CopyPath()
    {
        try { Clipboard.SetText(Widget.Frontend(_folder.Text)); _action.Content = "Copied"; }
        catch (ExternalException) { _action.Content = "Copy path"; } // another program holds the clipboard
    }

    private async Task RunInstall()
    {
        string folder = _folder.Text;
        bool autoUpdate = _autoUpdate.IsChecked == true;
        IProgress<KeyValuePair<string, int>> progress = new Progress<KeyValuePair<string, int>>(p =>
        {
            if (_running) { Show(p.Key, false); _progress.Value = p.Value; }
        });
        SetRunning(true);
        string error = null;
        try { await Task.Run(() => Widget.Install(folder, autoUpdate, (text, percent) => progress.Report(new KeyValuePair<string, int>(text, percent)))); }
        catch (WidgetException failure) { error = failure.Message; }
        catch (Exception failure) { error = "The installation failed: " + failure.Message; }
        SetRunning(false);

        if (error != null) { Show(error, true); _progress.Value = 0; return; }
        Done = true;
        _progress.Value = 100;
        _browse.IsEnabled = _autoUpdate.IsEnabled = false;
        Show("Done! One more step, in T3 Code: press Alt, choose View > Use Custom Frontend..., paste the copied path and choose Trust and Use.", false);
        _cancel.Content = "Close";
        CopyPath();
    }

    private void SetRunning(bool running)
    {
        _running = running;
        _browse.IsEnabled = _autoUpdate.IsEnabled = _action.IsEnabled = _cancel.IsEnabled = _close.IsEnabled = !running;
    }
}

/// Colors for dark, light and high contrast, and Windows 11's own glass behind the window.
internal sealed class Theme
{
    private readonly bool _dark = Read(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) == 0;
    private readonly bool _transparent = Read(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "EnableTransparency", 1) == 1;

    public Brush Error { get { return new SolidColorBrush(_dark ? Color.FromRgb(255, 140, 130) : Color.FromRgb(178, 32, 32)); } }

    public string Apply(string xaml)
    {
        // Longer names first: "@Glass" would also match "@GlassTop".
        foreach (KeyValuePair<string, string> color in Colors().OrderByDescending(c => c.Key.Length))
            xaml = xaml.Replace("@" + color.Key, color.Value);
        return xaml;
    }

    private Dictionary<string, string> Colors()
    {
        if (SystemParameters.HighContrast)
        {
            string window = SystemColors.WindowColor.ToString(), text = SystemColors.WindowTextColor.ToString();
            return new Dictionary<string, string>
            {
                { "Base", window }, { "Text", text }, { "Muted", text }, { "RimLit", text }, { "RimDim", text },
                { "GlassTop", window }, { "GlassBottom", window }, { "Track", window }, { "Hover", "#33808080" },
                { "Shine", "#00FFFFFF" }, { "GlowWarm", "#00D97757" }, { "GlowCool", "#004285F4" }
            };
        }
        return _dark
            ? new Dictionary<string, string>
            {
                { "Base", "#FF101014" }, { "Text", "#FFF7F7F8" }, { "Muted", "#C8F7F7F8" }, { "RimLit", "#8CFFFFFF" }, { "RimDim", "#1CFFFFFF" },
                { "GlassTop", "#24FFFFFF" }, { "GlassBottom", "#0FFFFFFF" }, { "Track", "#40000000" }, { "Hover", "#1FFFFFFF" },
                { "Shine", "#24FFFFFF" }, { "GlowWarm", "#80D97757" }, { "GlowCool", "#804285F4" }
            }
            : new Dictionary<string, string>
            {
                { "Base", "#FFF3F3F6" }, { "Text", "#FF1B1B1F" }, { "Muted", "#CC1B1B1F" }, { "RimLit", "#F2FFFFFF" }, { "RimDim", "#1F000000" },
                { "GlassTop", "#B8FFFFFF" }, { "GlassBottom", "#70FFFFFF" }, { "Track", "#14000000" }, { "Hover", "#66FFFFFF" },
                { "Shine", "#99FFFFFF" }, { "GlowWarm", "#70D97757" }, { "GlowCool", "#704285F4" }
            };
    }

    /// Lets the blurred desktop shine through. Older Windows versions keep the solid color.
    public void UseBackdrop(Window window, Grid surface)
    {
        IntPtr handle = new WindowInteropHelper(window).Handle;
        int dark = _dark ? 1 : 0, acrylic = 3;
        SetWindowLong(handle, -16, GetWindowLong(handle, -16) & ~0x80000); // Windows' own buttons would show through
        DwmSetWindowAttribute(handle, 20, ref dark, 4);
        if (SystemParameters.HighContrast || !_transparent || DwmSetWindowAttribute(handle, 38, ref acrylic, 4) != 0) return;
        HwndSource.FromHwnd(handle).CompositionTarget.BackgroundColor = System.Windows.Media.Colors.Transparent;
        surface.Background = new SolidColorBrush(_dark ? Color.FromArgb(120, 16, 16, 20) : Color.FromArgb(110, 243, 243, 246));
    }

    [DllImport("user32.dll")]
    private static extern int GetWindowLong(IntPtr window, int index);

    [DllImport("user32.dll")]
    private static extern int SetWindowLong(IntPtr window, int index, int value);

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

    private static int Read(string key, string name, int fallback)
    {
        object value = Registry.GetValue(@"HKEY_CURRENT_USER\" + key, name, fallback);
        return value is int ? (int)value : fallback;
    }
}
