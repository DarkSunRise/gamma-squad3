using System;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Diagnostics;
using System.Reflection;
using System.Security.Cryptography;
using System.Threading;
using System.Windows.Forms;
using System.Web.Script.Serialization;

[assembly: AssemblyTitle("Squad3")]
[assembly: AssemblyProduct("GAMMA Squad3 MT")]
[assembly: AssemblyVersion("2.0.0.10")]
[assembly: AssemblyInformationalVersion("2.0.0-beta.10")]

internal static class Backend
{
    internal static readonly string Version = FileVersionInfo.GetVersionInfo(Self).ProductVersion;
    static string Self { get { return Assembly.GetExecutingAssembly().Location; } }
    const string Game = @"build\mt\Game";
    const string GameExe = Game + @"\bin\AnomalyDX11AVX.exe";
    const string Marker = @"build\mt\launcher.version";
    const string Online = @"build\mt\Squad3-Online";
    const string OnlineExe = Online + @"\bin\AnomalyDX11AVX.exe";
    // The server's address and the player's name, one per line.
    const string Settings = @".s3\online.txt";
    const string Releases = "https://api.github.com/repos/DarkSunRise/gamma-squad3/releases?per_page=50";
    const string Assets = "https://github.com/DarkSunRise/gamma-squad3/releases/download/";
    static readonly StringComparison IgnoreCase = StringComparison.OrdinalIgnoreCase;

    static bool Valid(string path)
    {
        return !String.IsNullOrEmpty(path) && path.Length <= 48 &&
            Regex.IsMatch(path, @"\A[A-Za-z]:\\[A-Za-z0-9_\\.-]+\z") &&
            Path.GetFullPath(path).TrimEnd('\\').Equals(path, IgnoreCase) && path.Length > 3;
    }

    static bool Present(string root)
    {
        return Valid(root) && File.Exists(Path.Combine(root, GameExe)) &&
            File.Exists(Path.Combine(root, Game, @"gamedata\scripts\zcc_casual_coop.script")) &&
            File.Exists(Path.Combine(root, @"build\mt\Play-MT.cmd"));
    }

    static string LocalVersion(string root)
    {
        var file = Path.Combine(root, Marker);
        return File.Exists(file) ? File.ReadAllText(file).Trim() : "2.0.0-beta.1";
    }

    internal static bool Installed(string root) { return Present(root) && LocalVersion(root) == Version; }
    internal static bool Upgradeable(string root) { return Present(root) && LocalVersion(root) != Version; }

    internal static string DefaultRoot()
    {
        string folder = Path.GetDirectoryName(Self);
        if (Present(folder)) return folder;
        foreach (DriveInfo drive in DriveInfo.GetDrives())
            if (drive.DriveType == DriveType.Fixed && drive.IsReady &&
                drive.DriveFormat == "NTFS" && drive.AvailableFreeSpace >= (170L << 30))
                return drive.Name + "S3MT";
        return Path.GetPathRoot(Environment.SystemDirectory) + "S3MT";
    }

    static void CheckFolders(string root)
    {
        if (!Valid(root)) throw new IOException(@"Выберите короткий путь без пробелов, например D:\S3MT.");
        foreach (string part in new string[] { @"build\mt", ".s3", Game })
            for (var dir = new DirectoryInfo(Path.Combine(root, part)); dir.Parent != null; dir = dir.Parent)
                if (dir.Exists && (dir.Attributes & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("Ссылка вместо папки установки " + dir.FullName);
        if (!Present(root) && Directory.Exists(root) && !Directory.Exists(Path.Combine(root, ".s3"))) {
            foreach (string file in Directory.EnumerateFileSystemEntries(root))
                if (!file.Equals(Self, IgnoreCase))
                    throw new IOException("Для новой игры выберите пустую папку. Для обновления выберите папку Squad3 MT.");
        }
    }

    static void Put(string src, string dst)
    {
        if (src.Equals(dst, IgnoreCase)) return;
        string tmp = dst + "." + Guid.NewGuid().ToString("N");
        File.Copy(src, tmp);
        if (File.Exists(dst)) File.Replace(tmp, dst, null);
        else File.Move(tmp, dst);
    }

    static void EnsureStopped(string root, string exe = GameExe)
    {
        foreach (Process proc in Process.GetProcessesByName("AnomalyDX11AVX"))
            using (proc) {
                try {
                    if (proc.MainModule.FileName.Equals(Path.Combine(root, exe), IgnoreCase))
                        throw new IOException("Игра уже запущена. Сначала закройте её.");
                } catch (System.ComponentModel.Win32Exception) {
                    throw new IOException("Сначала закройте Anomaly.");
                }
            }
    }

    static string Unpack(string control, string resource)
    {
        string payload = Path.Combine(control, Guid.NewGuid().ToString("N").Substring(0,12));
        Directory.CreateDirectory(payload);
        using (var data = Assembly.GetExecutingAssembly().GetManifestResourceStream(resource))
        using (var zip = new ZipArchive(data, ZipArchiveMode.Read))
            zip.ExtractToDirectory(payload);
        return payload;
    }

    static void PowerShell(string control, string folder, string arguments, Action<string> log)
    {
        string command = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        var psi = new ProcessStartInfo(command);
        psi.WorkingDirectory = folder;
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.StandardOutputEncoding = psi.StandardErrorEncoding = Encoding.UTF8;
        psi.RedirectStandardOutput = psi.RedirectStandardError = true;
        psi.EnvironmentVariables.Remove("PSModulePath");
        // Do not depend on global Python, 7-Zip, Git or PATH aliases.
        psi.EnvironmentVariables["PATH"] = Environment.SystemDirectory + ";" +
            Environment.GetFolderPath(Environment.SpecialFolder.Windows) + ";" + Path.GetDirectoryName(command);
        psi.Arguments = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass " + arguments;
        using (var writer = new StreamWriter(Path.Combine(control, "setup.log"), true, Encoding.UTF8))
        using (var child = new Process { StartInfo = psi }) {
            writer.AutoFlush = true;
            string failure = "";
            DataReceivedEventHandler line = delegate(object sender, DataReceivedEventArgs e) {
                if (String.IsNullOrWhiteSpace(e.Data)) return;
                lock (writer) {
                    writer.WriteLine(e.Data);
                    if (e.Data.Contains("Установка остановлена") || e.Data.Contains("Игра не запущена")) failure = e.Data;
                    log(e.Data);
                }
            };
            child.OutputDataReceived += line;
            child.ErrorDataReceived += line;
            child.Start();
            child.BeginOutputReadLine();
            child.BeginErrorReadLine();
            child.WaitForExit();
            if (child.ExitCode != 0)
                throw new IOException(failure + " Журнал " + Path.Combine(control, "setup.log"));
        }
    }

    // Accepts an address, the invitation that the download page puts on the clipboard, or a link to that page.
    internal static string Address(string text)
    {
        Match m = Regex.Match((text ?? "").Trim(), @"\A(?:squad3:|https://\S+#)?([A-Za-z0-9.-]{1,253}(?::[0-9]{1,5})?)\z", RegexOptions.IgnoreCase);
        return m.Success ? m.Groups[1].Value : "";
    }

    internal static string Invitation()
    {
        try {
            string text = Clipboard.GetText().Trim();
            return text.StartsWith("squad3:", IgnoreCase) ? Address(text) : "";
        } catch (System.Runtime.InteropServices.ExternalException) { return ""; }
    }

    // The same rule as in the installer: the server knows a character by this name.
    internal static bool ValidName(string name)
    {
        return Regex.IsMatch(name ?? "", @"\A(?!player\z)[A-Za-z0-9_]{1,20}\z", RegexOptions.IgnoreCase);
    }

    internal static string[] OnlineSettings(string root)
    {
        string file = Path.Combine(root, Settings);
        string[] lines = File.Exists(file) ? File.ReadAllLines(file) : new string[0];
        return lines.Length == 2 ? lines : new[] { "", "" };
    }

    internal static bool HasCharacter(string root)
    {
        return File.Exists(Path.Combine(root, Online, @"appdata\s3_account.key"));
    }

    // Puts the online copy in place when it is missing or older than this launcher, then enters the world.
    internal static void PlayOnline(string root, string address, string name, Action<string> log)
    {
        if (!Installed(root)) throw new IOException("Сначала завершите установку.");
        if (Address(address) != address || address.Length == 0) throw new IOException("Введите адрес сервера.");
        if (!ValidName(name)) throw new IOException("Имя: до 20 латинских букв, цифр или _.");
        EnsureStopped(root, OnlineExe);
        try { Dns.GetHostAddresses(address.Split(':')[0]); }
        catch (System.Net.Sockets.SocketException) { throw new IOException("Сервер не найден. Проверьте адрес и интернет."); }
        string control = Path.Combine(root, ".s3"), online = Path.Combine(root, Online), marker = Path.Combine(online, "launcher.version");
        Directory.CreateDirectory(control);
        using (File.Open(Path.Combine(control, "install.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None)) {
            bool ready = File.Exists(marker) && File.ReadAllText(marker) == Version && OnlineSettings(root)[1] == name;
            if (!ready) {
                log("Готовим онлайн-мир. В первый раз это займёт минуту или две.");
                string payload = Unpack(control, "online.zip");
                try {
                    PowerShell(control, payload, "-Command \"[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false); try { & '" +
                        payload + @"\Squad3-Online\Install.ps1' -Game '" + Path.Combine(root, Game) + "' -Name '" + name +
                        "' } catch { 'Установка остановлена. ' + $_.Exception.Message; exit 1 }\"", log);
                } finally { Directory.Delete(payload, true); }
                File.WriteAllText(marker, Version);
            }
            File.WriteAllLines(Path.Combine(root, Settings), new[] { address, name });
            File.WriteAllText(Path.Combine(online, "server.txt"), address);
            PowerShell(control, online, "-Command \"[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false); try { & '" + online +
                "\\Play.ps1' } catch { 'Игра не запущена. ' + $_.Exception.Message; exit 1 }\"", log);
        }
    }

    internal static void Install(string root, string gamma, Action<string> log)
    {
        CheckFolders(root);
        EnsureStopped(root);
        if (Present(root) && Order(LocalVersion(root)) > Order(Version))
            throw new IOException("Установлена более новая версия. Откройте Squad3.exe в папке игры.");
        string launcher = Path.Combine(root, "Squad3.exe");
        if (File.Exists(launcher) && !launcher.Equals(Self, IgnoreCase) &&
            FileVersionInfo.GetVersionInfo(launcher).ProductName != "GAMMA Squad3 MT")
            throw new IOException("В папке уже есть другой Squad3.exe.");
        string control = Path.Combine(root, ".s3");
        Directory.CreateDirectory(control);
        using (File.Open(Path.Combine(control, "install.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None)) {
            string payload = Unpack(control, "player.zip");
            string arguments = "-File mt\\Install-MT.ps1 -NoLaunch -Destination " + root;
            if (!String.IsNullOrEmpty(gamma))
                arguments += " -GammaRoot \"" + Path.GetFullPath(gamma).TrimEnd('\\') + "\"";
            else arguments += " -InstallBase";
            PowerShell(control, payload, arguments, log);
            if (!Present(root)) throw new IOException("Установка не завершена. Журнал " + Path.Combine(control, "setup.log"));
            Put(Self, launcher);
            Put(Path.Combine(payload, "PLAY-MT.txt"), Path.Combine(root, "PLAY-MT.txt"));
            File.WriteAllText(Path.Combine(payload, "version"), Version);
            Put(Path.Combine(payload, "version"), Path.Combine(root, Marker));
            log("Готово  •  " + launcher);
        }
    }

    internal static void Play(string root)
    {
        if (!Installed(root)) throw new IOException("Сначала завершите установку.");
        EnsureStopped(root);
        string file = Path.Combine(root, GameExe);
        Process.Start(new ProcessStartInfo(file, "-nointro") {
            UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(file)
        });
    }

    internal static void Vpn()
    {
        foreach (var dir in new[] { Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.ProgramFiles }) {
            string exe = Path.Combine(Environment.GetFolderPath(dir), @"Radmin VPN\RvRvpnGui.exe");
            if (File.Exists(exe)) { Process.Start(exe); return; }
        }
        Process.Start("https://www.radmin-vpn.com/");
    }

    internal sealed class Release {
        public string tag_name { get; set; }
        public bool draft { get; set; }
        public bool prerelease { get; set; }
        public Asset[] assets { get; set; }
    }
    internal sealed class Asset {
        public string name { get; set; }
        public string digest { get; set; }
        public string state { get; set; }
        public string browser_download_url { get; set; }
        public long size { get; set; }
    }
    static System.Version Order(string value)
    {
        Match m = Regex.Match(value ?? "", @"\A2\.([0-9]{1,5})\.([0-9]{1,5})(?:-beta\.([1-9][0-9]{0,4}))?\z");
        if (!m.Success) return new System.Version(0,0);
        return new System.Version(2, Int32.Parse(m.Groups[1].Value), Int32.Parse(m.Groups[2].Value),
                                  m.Groups[3].Success ? Int32.Parse(m.Groups[3].Value) : Int32.MaxValue);
    }
    internal static Asset SelectAsset(string json, string current)
    {
        var order = Order(current);
        Asset result = null;
        var list = new JavaScriptSerializer { MaxJsonLength = 8388608 }.Deserialize<Release[]>(json);
        foreach (var release in list) {
            if (release.draft || release.assets == null || String.IsNullOrEmpty(release.tag_name) ||
                !release.tag_name.StartsWith("v2.", StringComparison.Ordinal)) continue;
            string v = release.tag_name.Substring(1);
            if (release.prerelease != v.Contains("-beta.") || Order(v) <= order) continue;
            foreach (var a in release.assets) {
                if (a.name != "Squad3.exe" || a.state != "uploaded" ||
                    a.browser_download_url != Assets + release.tag_name + "/Squad3.exe" ||
                    a.size <= 0 || a.size > 134217728 || !Regex.IsMatch(a.digest ?? "", @"\Asha256:[0-9a-f]{64}\z")) continue;
                order = Order(v);
                result = a;
            }
        }
        return result;
    }

    sealed class Client : WebClient {
        protected override WebRequest GetWebRequest(Uri uri)
        {
            var req = (HttpWebRequest)base.GetWebRequest(uri);
            req.Timeout = uri.Host == "api.github.com" ? 12000 : 120000;
            req.ReadWriteTimeout = req.Timeout;
            req.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            return req;
        }
    }

    internal static void Verify(string file, Asset a)
    {
        using (var sha = SHA256.Create())
        using (var stream = File.OpenRead(file)) {
            string digest = BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();
            if (stream.Length != a.size || "sha256:" + digest != a.digest)
                throw new IOException("Проверка SHA-256 обновления не прошла.");
        }
    }

    internal static bool Update(string root, Action<string> log)
    {
        using (var web = new Client()) {
            web.Headers[HttpRequestHeader.UserAgent] = "Squad3-MT/" + Version;
            web.Encoding = Encoding.UTF8;
            Asset next = SelectAsset(web.DownloadString(Releases), Version);
            if (next == null) return false;
            bool apply = Present(root);
            if (apply) EnsureStopped(root);
            string path = Path.Combine(Path.GetTempPath(), "Squad3-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(path);
            string file = Path.Combine(path, "Squad3.exe");
            log("Загружаем обновление  •  " + (next.size / 1048576.0).ToString("0.0") + " МБ");
            web.DownloadFile(next.browser_download_url, file);
            Verify(file, next);
            string args = Valid(root) ? (apply ? "--upgrade " : "--root ") + root : "";
            Process.Start(new ProcessStartInfo(file, args) { WorkingDirectory = path, UseShellExecute = false });
            return true;
        }
    }
}
