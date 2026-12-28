using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace EchoDescentLauncher
{
    internal static class Program
    {
        // Replaced at build time by tools/launcher/build_launcher.ps1 -ManifestUrl.
        public const string DefaultManifestUrl = "__DEFAULT_MANIFEST_URL__";
        // Optional PRIVATE Tailscale host baked only into friend-only builds (never committed):
        // tools/launcher/build_launcher.ps1 -TailnetHost 100.x.x.x -Output dist\friends\...
        public const string DefaultTailnetHost = "__DEFAULT_TAILNET_HOST__";
        public const int DefaultTailnetPort = __DEFAULT_TAILNET_PORT__;

        [STAThread]
        private static int Main(string[] args)
        {
            LauncherOptions opt = LauncherOptions.Parse(args);
            if (opt.ShowHelp)
            {
                MessageBox.Show(
                    "Echo Descent Launcher\n\n" +
                    "Downloads, verifies and updates Echo Descent, then starts it.\n\n" +
                    "Optional overrides:\n" +
                    "  --manifest <url>     manifest.json URL or path\n" +
                    "  --state-dir <dir>    state/install folder (default %LOCALAPPDATA%\\EchoDescent)\n" +
                    "  --game-dir <dir>     install folder override\n" +
                    "  --force              reinstall even when up to date\n" +
                    "  --check              check/download only, no window, no launch\n" +
                    "  --no-launch          do not start the game\n",
                    "Echo Descent Launcher", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return 0;
            }
            if (opt.Silent)
            {
                return LauncherWorker.RunSync(opt);
            }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new LauncherForm(opt));
            return 0;
        }
    }

    internal sealed class LauncherOptions
    {
        public string ManifestUrl = "";
        public string StateDir = "";
        public string GameDir = "";
        public bool Force = false;
        public bool Silent = false;
        public bool NoLaunch = false;
        public bool ShowHelp = false;
        public string TailnetHost = "";
        public int TailnetPort = 8910;

        public static LauncherOptions Parse(string[] args)
        {
            LauncherOptions o = new LauncherOptions();
            string cliTailnetHost = "";
            int cliTailnetPort = 0;
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i];
                if (a == "--manifest" && i + 1 < args.Length) { o.ManifestUrl = args[++i]; }
                else if (a.StartsWith("--manifest=")) { o.ManifestUrl = a.Substring("--manifest=".Length); }
                else if (a == "--tailnet-host" && i + 1 < args.Length) { cliTailnetHost = args[++i]; }
                else if (a.StartsWith("--tailnet-host=")) { cliTailnetHost = a.Substring("--tailnet-host=".Length); }
                else if (a == "--tailnet-port" && i + 1 < args.Length) { int.TryParse(args[++i], out cliTailnetPort); }
                else if (a.StartsWith("--tailnet-port=")) { int.TryParse(a.Substring("--tailnet-port=".Length), out cliTailnetPort); }
                else if (a == "--state-dir" && i + 1 < args.Length) { o.StateDir = args[++i]; }
                else if (a.StartsWith("--state-dir=")) { o.StateDir = a.Substring("--state-dir=".Length); }
                else if (a == "--game-dir" && i + 1 < args.Length) { o.GameDir = args[++i]; }
                else if (a.StartsWith("--game-dir=")) { o.GameDir = a.Substring("--game-dir=".Length); }
                else if (a == "--force") { o.Force = true; }
                else if (a == "--check") { o.Silent = true; o.NoLaunch = true; }
                else if (a == "--silent") { o.Silent = true; }
                else if (a == "--no-launch") { o.NoLaunch = true; }
                else if (a == "--help" || a == "-h" || a == "/?") { o.ShowHelp = true; }
            }
            if (string.IsNullOrEmpty(o.StateDir))
            {
                o.StateDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "EchoDescent");
            }
            if (string.IsNullOrEmpty(o.GameDir))
            {
                o.GameDir = Path.Combine(o.StateDir, "game");
            }
            if (string.IsNullOrEmpty(o.ManifestUrl))
            {
                string exeDir = AppDomain.CurrentDomain.BaseDirectory;
                string cfg = Path.Combine(exeDir, "launcher_config.txt");
                if (File.Exists(cfg))
                {
                    try
                    {
                        foreach (string raw in File.ReadAllLines(cfg))
                        {
                            string line = raw.Trim();
                            if (line.StartsWith("#") || line.Length == 0) continue;
                            int eq = line.IndexOf('=');
                            if (eq <= 0) continue;
                            string k = line.Substring(0, eq).Trim().ToLowerInvariant();
                            string v = line.Substring(eq + 1).Trim();
                            if (k == "manifest" && v.Length > 0) { o.ManifestUrl = v; }
                        }
                    }
                    catch { }
                }
            }
            if (string.IsNullOrEmpty(o.ManifestUrl))
            {
                o.ManifestUrl = Program.DefaultManifestUrl;
            }
            // Private Tailscale host: baked default, overridable from the command line.
            string tHost = cliTailnetHost;
            if (string.IsNullOrEmpty(tHost)) tHost = Program.DefaultTailnetHost;
            tHost = (tHost ?? "").Trim();
            if (tHost.StartsWith("__") || tHost.StartsWith("REPLACE") || tHost.Length > 128 || !IsSafeTailnetHost(tHost))
            {
                tHost = "";
            }
            int tPort = cliTailnetPort > 0 ? cliTailnetPort : Program.DefaultTailnetPort;
            if (tPort < 1 || tPort > 65535) tPort = 8910;
            o.TailnetHost = tHost;
            o.TailnetPort = tPort;
            return o;
        }

        public static bool IsSafeTailnetHost(string h)
        {
            if (string.IsNullOrEmpty(h)) return false;
            foreach (char c in h)
            {
                bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
                          c == '.' || c == '-' || c == '_' || c == ':';
                if (!ok) return false;
            }
            return true;
        }
    }

    internal sealed class LauncherLog
    {
        private readonly string _path;
        private readonly object _lock = new object();

        public LauncherLog(string stateDir)
        {
            try
            {
                Directory.CreateDirectory(stateDir);
                _path = Path.Combine(stateDir, "launcher.log");
                if (File.Exists(_path))
                {
                    FileInfo fi = new FileInfo(_path);
                    if (fi.Length > 1024 * 1024)
                    {
                        try { File.Delete(_path + ".old"); } catch { }
                        try { File.Move(_path, _path + ".old"); } catch { }
                    }
                }
            }
            catch { _path = ""; }
        }

        public void Write(string message)
        {
            string line = string.Format("[{0:yyyy-MM-dd HH:mm:ss}] {1}", DateTime.Now, message);
            lock (_lock)
            {
                if (_path.Length == 0) return;
                try { File.AppendAllText(_path, line + Environment.NewLine, Encoding.UTF8); } catch { }
            }
        }
    }

    internal sealed class LauncherException : Exception
    {
        public LauncherException(string message) : base(message) { }
    }

    internal sealed class ManifestInfo
    {
        public string Version = "";
        public string BuildId = "";
        public string Url = "";
        public string Sha256 = "";
        public long Size = 0;
        public string Exe = "EchoDescent.exe";
        public List<string> Args = new List<string>();
        public string Notes = "";
    }

    internal sealed class InstalledState
    {
        public string Version = "";
        public string BuildId = "";
        public string Sha256 = "";
        public string Exe = "";
        public List<string> Args = new List<string>();
        public string InstalledAt = "";
    }

    internal static class LauncherWorker
    {
        public static void LogStatic(string stateDir, string message)
        {
            new LauncherLog(stateDir).Write(message);
        }

        // Callbacks: status(title, detail), progress(percent 0..100, -1 = indefinite)
        public static int RunSync(LauncherOptions opt)
        {
            LauncherLog log = new LauncherLog(opt.StateDir);
            try
            {
                LauncherCore core = new LauncherCore(opt, log, null, null);
                core.Execute();
                return 0;
            }
            catch (Exception ex)
            {
                log.Write("FAILED: " + ex.Message);
                return 1;
            }
        }
    }

    internal sealed class LauncherCore
    {
        private readonly LauncherOptions _opt;
        private readonly LauncherLog _log;
        private readonly Action<string, string> _status;
        private readonly Action<int> _progress;

        public LauncherCore(LauncherOptions opt, LauncherLog log, Action<string, string> status, Action<int> progress)
        {
            _opt = opt;
            _log = log;
            _status = status;
            _progress = progress;
        }

        private void Status(string title, string detail)
        {
            _log.Write(title + (string.IsNullOrEmpty(detail) ? "" : " | " + detail));
            if (_status != null) { try { _status(title, detail); } catch { } }
        }

        private void Progress(int percent)
        {
            if (_progress != null) { try { _progress(percent); } catch { } }
        }

        public void Execute()
        {
            string manifestUrl = (_opt.ManifestUrl ?? "").Trim();
            if (manifestUrl.Length == 0 || manifestUrl.StartsWith("REPLACE_WITH", StringComparison.OrdinalIgnoreCase))
            {
                throw new LauncherException(
                    "No update server is configured in this launcher.\n\n" +
                    "The publisher must rebuild it with tools/launcher/build_launcher.ps1 -ManifestUrl <url>, " +
                    "or place a launcher_config.txt next to the EXE containing:\nmanifest=https://your-host/manifest.json");
            }
            _log.Write("Launcher start. manifest=" + manifestUrl + " stateDir=" + _opt.StateDir + " gameDir=" + _opt.GameDir);
            Status("Checking for updates...", manifestUrl);

            ManifestInfo manifest = null;
            InstalledState current = ReadState();
            bool haveInstalled = IsInstalled(current);

            try
            {
                manifest = FetchManifest(manifestUrl);
            }
            catch (Exception ex)
            {
                _log.Write("Manifest check failed: " + ex.Message);
                if (haveInstalled && !_opt.Force)
                {
                    Status("Update server unavailable.", "Starting installed version " + current.Version + "...");
                    Progress(-1);
                    LaunchInstalled(current);
                    return;
                }
                throw new LauncherException("Could not reach the update server and no game is installed.\n\n" + ex.Message);
            }

            string wantBuild = manifest.BuildId.Length > 0 ? manifest.BuildId : manifest.Version;
            bool upToDate = haveInstalled && !_opt.Force &&
                            string.Equals(current.BuildId.Length > 0 ? current.BuildId : current.Version, wantBuild, StringComparison.OrdinalIgnoreCase) &&
                            string.Equals(current.Exe, manifest.Exe, StringComparison.OrdinalIgnoreCase);
            if (upToDate)
            {
                Status("Up to date - Echo Descent v" + manifest.Version, "Starting...");
                Progress(100);
                _log.Write("Already up to date (" + wantBuild + ").");
                LaunchInstalled(current);
                return;
            }

            string actionLabel = haveInstalled ? "Updating Echo Descent to v" + manifest.Version + "..." : "Downloading Echo Descent v" + manifest.Version + "...";
            Status(actionLabel, "0%");
            Progress(0);
            string zipPath = DownloadPackage(manifest);
            string hash = ComputeSha256(zipPath);
            if (!string.Equals(hash, manifest.Sha256, StringComparison.OrdinalIgnoreCase))
            {
                try { File.Delete(zipPath); } catch { }
                throw new LauncherException("Downloaded package failed integrity check (SHA-256 mismatch). Please try again.");
            }
            _log.Write("Package verified: " + zipPath + " sha256=" + hash);

            Status("Installing update...", "Extracting files");
            Progress(-1);
            InstallPackage(zipPath, manifest);
            try { File.Delete(zipPath); } catch { }

            InstalledState fresh = new InstalledState();
            fresh.Version = manifest.Version;
            fresh.BuildId = wantBuild;
            fresh.Sha256 = manifest.Sha256;
            fresh.Exe = manifest.Exe;
            fresh.Args = manifest.Args;
            fresh.InstalledAt = DateTime.UtcNow.ToString("o");
            WriteState(fresh);
            _log.Write("Installed build " + wantBuild + " to " + _opt.GameDir);

            Status("Update complete - Echo Descent v" + manifest.Version, "Starting...");
            Progress(100);
            LaunchInstalled(fresh);
        }

        private void LaunchInstalled(InstalledState st)
        {
            if (_opt.NoLaunch)
            {
                _log.Write("No-launch mode: not starting game.");
                return;
            }
            string exeRel = st.Exe;
            if (string.IsNullOrEmpty(exeRel)) throw new LauncherException("Installed game has no launch target.");
            string exePath = Path.GetFullPath(Path.Combine(_opt.GameDir, exeRel));
            if (!File.Exists(exePath)) throw new LauncherException("Game executable is missing: " + exePath);
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = exePath;
            psi.WorkingDirectory = _opt.GameDir;
            psi.UseShellExecute = false;
            List<string> launchArgs = new List<string>();
            if (st.Args != null) launchArgs.AddRange(st.Args);
            if (!string.IsNullOrEmpty(_opt.TailnetHost))
            {
                // Godot user args (after "--") -> NetworkManager reads --tailnet-host / --tailnet-port
                // and MainMenu prefills Join IP/port. Baked only into friend-only launcher builds.
                launchArgs.Add("--");
                launchArgs.Add("--tailnet-host=" + _opt.TailnetHost);
                launchArgs.Add("--tailnet-port=" + _opt.TailnetPort.ToString());
            }
            psi.Arguments = JoinArgs(launchArgs);
            _log.Write("Starting " + exePath + (psi.Arguments.Length > 0 ? " " + psi.Arguments : ""));
            Process.Start(psi);
        }

        private bool IsInstalled(InstalledState st)
        {
            if (st == null || string.IsNullOrEmpty(st.Exe)) return false;
            try
            {
                string exePath = Path.GetFullPath(Path.Combine(_opt.GameDir, st.Exe));
                return File.Exists(exePath);
            }
            catch { return false; }
        }

        private string StatePath { get { return Path.Combine(_opt.StateDir, "state.json"); } }

        private InstalledState ReadState()
        {
            try
            {
                if (!File.Exists(StatePath)) return null;
                JavaScriptSerializer ser = new JavaScriptSerializer();
                Dictionary<string, object> d = ser.Deserialize<Dictionary<string, object>>(File.ReadAllText(StatePath, Encoding.UTF8));
                if (d == null) return null;
                InstalledState st = new InstalledState();
                st.Version = GetStr(d, "version");
                st.BuildId = GetStr(d, "build_id");
                st.Sha256 = GetStr(d, "sha256");
                st.Exe = GetStr(d, "exe");
                st.InstalledAt = GetStr(d, "installed_at");
                st.Args = GetStrList(d, "args");
                return st;
            }
            catch (Exception ex)
            {
                _log.Write("State read failed: " + ex.Message);
                return null;
            }
        }

        private void WriteState(InstalledState st)
        {
            try
            {
                Directory.CreateDirectory(_opt.StateDir);
                JavaScriptSerializer ser = new JavaScriptSerializer();
                Dictionary<string, object> d = new Dictionary<string, object>();
                d["version"] = st.Version;
                d["build_id"] = st.BuildId;
                d["sha256"] = st.Sha256;
                d["exe"] = st.Exe;
                d["args"] = st.Args;
                d["installed_at"] = st.InstalledAt;
                d["game_dir"] = _opt.GameDir;
                string tmp = StatePath + ".tmp";
                File.WriteAllText(tmp, ser.Serialize(d), new UTF8Encoding(false));
                if (File.Exists(StatePath)) File.Delete(StatePath);
                File.Move(tmp, StatePath);
            }
            catch (Exception ex)
            {
                _log.Write("State write failed: " + ex.Message);
            }
        }

        private ManifestInfo FetchManifest(string manifestUrl)
        {
            string text = FetchText(manifestUrl);
            JavaScriptSerializer ser = new JavaScriptSerializer();
            Dictionary<string, object> d = null;
            try { d = ser.Deserialize<Dictionary<string, object>>(text); } catch { d = null; }
            if (d == null) throw new LauncherException("Update manifest is not valid JSON.");
            ManifestInfo m = new ManifestInfo();
            m.Version = GetStr(d, "version");
            m.BuildId = GetStr(d, "build_id");
            m.Url = GetStr(d, "url");
            m.Sha256 = GetStr(d, "sha256");
            m.Exe = GetStr(d, "exe");
            m.Notes = GetStr(d, "notes");
            m.Size = GetLong(d, "size");
            m.Args = GetStrList(d, "args");
            if (m.Version.Length == 0) throw new LauncherException("Update manifest is missing 'version'.");
            if (m.Url.Length == 0) throw new LauncherException("Update manifest is missing 'url'.");
            if (m.Sha256.Length != 64) throw new LauncherException("Update manifest has an invalid 'sha256'.");
            if (m.Exe.Length == 0) m.Exe = "EchoDescent.exe";
            if (m.Exe.IndexOf("..", StringComparison.Ordinal) >= 0 || Path.IsPathRooted(m.Exe) || m.Exe.IndexOf(':') >= 0)
            {
                throw new LauncherException("Update manifest has an unsafe 'exe' path.");
            }
            m.Url = ResolveRelative(manifestUrl, m.Url);
            return m;
        }

        private static string ResolveRelative(string baseUrl, string child)
        {
            if (child.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                child.StartsWith("https://", StringComparison.OrdinalIgnoreCase) ||
                child.StartsWith("file://", StringComparison.OrdinalIgnoreCase))
            {
                return child;
            }
            if (baseUrl.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                baseUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase) ||
                baseUrl.StartsWith("file://", StringComparison.OrdinalIgnoreCase))
            {
                Uri b = new Uri(baseUrl);
                if (child.StartsWith("/")) return new Uri(b, child).ToString();
                string baseDir = baseUrl.Substring(0, baseUrl.LastIndexOf('/') + 1);
                return baseDir + child;
            }
            // Local paths
            string dir = Path.GetDirectoryName(Path.GetFullPath(baseUrl));
            if (dir == null) dir = ".";
            return Path.Combine(dir, child.Replace('/', Path.DirectorySeparatorChar));
        }

        private static bool IsHttp(string url)
        {
            return url.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || url.StartsWith("https://", StringComparison.OrdinalIgnoreCase);
        }

        private static string LocalPathFromUrl(string url)
        {
            if (url.StartsWith("file://", StringComparison.OrdinalIgnoreCase))
            {
                Uri u = new Uri(url);
                return u.LocalPath;
            }
            return url;
        }

        private static void ConfigureTls()
        {
            try { ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072; } catch { }
            try { ServicePointManager.Expect100Continue = false; } catch { }
        }

        private string FetchText(string url)
        {
            if (!IsHttp(url))
            {
                string p = LocalPathFromUrl(url);
                if (!File.Exists(p)) throw new LauncherException("Manifest not found: " + p);
                return File.ReadAllText(p, Encoding.UTF8);
            }
            ConfigureTls();
            string reqUrl = url;
            reqUrl += (reqUrl.IndexOf('?') >= 0 ? "&" : "?") + "_ts=" + DateTime.UtcNow.Ticks;
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(reqUrl);
            req.Method = "GET";
            req.UserAgent = "EchoDescentLauncher/1.0";
            req.Timeout = 20000;
            req.ReadWriteTimeout = 20000;
            req.CachePolicy = new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
            using (WebResponse resp = req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (StreamReader r = new StreamReader(s, Encoding.UTF8))
            {
                return r.ReadToEnd();
            }
        }

        private string DownloadPackage(ManifestInfo m)
        {
            string downloads = Path.Combine(_opt.StateDir, "downloads");
            Directory.CreateDirectory(downloads);
            string safe = Sanitize(m.BuildId.Length > 0 ? m.BuildId : m.Version);
            string dest = Path.Combine(downloads, safe + ".zip");
            string part = dest + ".part";
            try { if (File.Exists(part)) File.Delete(part); } catch { }
            long total = m.Size;
            long lastReported = -1;
            DateTime lastTime = DateTime.MinValue;

            if (!IsHttp(m.Url))
            {
                string src = LocalPathFromUrl(m.Url);
                if (!File.Exists(src)) throw new LauncherException("Package not found: " + src);
                File.Copy(src, part, true);
                if (total <= 0) total = new FileInfo(part).Length;
                lastReported = total;
                Progress(100);
            }
            else
            {
                ConfigureTls();
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(m.Url);
                req.Method = "GET";
                req.UserAgent = "EchoDescentLauncher/1.0";
                req.Timeout = 30000;
                req.ReadWriteTimeout = 60000;
                using (WebResponse resp = req.GetResponse())
                using (Stream input = resp.GetResponseStream())
                using (FileStream output = new FileStream(part, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    if (total <= 0 && resp.ContentLength > 0) total = resp.ContentLength;
                    byte[] buffer = new byte[128 * 1024];
                    long done = 0;
                    int read;
                    while ((read = input.Read(buffer, 0, buffer.Length)) > 0)
                    {
                        output.Write(buffer, 0, read);
                        done += read;
                        DateTime now = DateTime.UtcNow;
                        if (total > 0)
                        {
                            int pct = (int)Math.Min(100, done * 100 / total);
                            if (pct != lastReported && (now - lastTime).TotalMilliseconds >= 60)
                            {
                                lastReported = pct;
                                lastTime = now;
                                if (_status != null) _status("Downloading Echo Descent v" + m.Version + "...", string.Format("{0} / {1} MB ({2}%)", done / 1048576.0, total / 1048576.0, pct));
                                Progress(pct);
                            }
                        }
                        else if ((now - lastTime).TotalMilliseconds >= 250)
                        {
                            lastTime = now;
                            if (_status != null) _status("Downloading Echo Descent v" + m.Version + "...", string.Format("{0} MB downloaded", done / 1048576.0));
                        }
                    }
                }
            }
            if (File.Exists(dest)) File.Delete(dest);
            File.Move(part, dest);
            return dest;
        }

        private void InstallPackage(string zipPath, ManifestInfo m)
        {
            string staging = Path.Combine(_opt.StateDir, "staging_" + DateTime.UtcNow.Ticks);
            string backup = Path.Combine(_opt.StateDir, "game_old_" + DateTime.UtcNow.Ticks);
            bool movedOld = false;
            bool movedNew = false;
            try
            {
                if (Directory.Exists(staging)) Directory.Delete(staging, true);
                Directory.CreateDirectory(staging);
                ZipFile.ExtractToDirectory(zipPath, staging);
                string targetExe = Path.GetFullPath(Path.Combine(staging, m.Exe));
                string stagingFull = Path.GetFullPath(staging) + Path.DirectorySeparatorChar;
                if (!targetExe.StartsWith(stagingFull, StringComparison.OrdinalIgnoreCase) || !File.Exists(targetExe))
                {
                    throw new LauncherException("Update package does not contain " + m.Exe + ".");
                }
                if (Directory.Exists(_opt.GameDir))
                {
                    try
                    {
                        Directory.Move(_opt.GameDir, backup);
                        movedOld = true;
                    }
                    catch (Exception ex)
                    {
                        throw new LauncherException("Could not replace the existing game folder (close the game if it is still running). " + ex.Message);
                    }
                }
                else
                {
                    string parent = Path.GetDirectoryName(_opt.GameDir);
                    if (!string.IsNullOrEmpty(parent)) Directory.CreateDirectory(parent);
                }
                Directory.Move(staging, _opt.GameDir);
                movedNew = true;
                if (movedOld)
                {
                    try { Directory.Delete(backup, true); } catch { }
                }
            }
            catch
            {
                if (!movedNew)
                {
                    try { if (Directory.Exists(staging)) Directory.Delete(staging, true); } catch { }
                    if (movedOld)
                    {
                        try { if (!Directory.Exists(_opt.GameDir)) Directory.Move(backup, _opt.GameDir); } catch { }
                    }
                }
                throw;
            }
        }

        private static string ComputeSha256(string path)
        {
            using (SHA256 sha = SHA256.Create())
            using (FileStream fs = File.OpenRead(path))
            {
                byte[] hash = sha.ComputeHash(fs);
                StringBuilder sb = new StringBuilder();
                for (int i = 0; i < hash.Length; i++) sb.Append(hash[i].ToString("x2"));
                return sb.ToString();
            }
        }

        private static string Sanitize(string s)
        {
            StringBuilder sb = new StringBuilder();
            foreach (char c in s)
            {
                if (char.IsLetterOrDigit(c) || c == '.' || c == '-' || c == '_') sb.Append(c);
                else sb.Append('_');
            }
            string r = sb.ToString();
            return r.Length == 0 ? "package" : r;
        }

        private static string JoinArgs(List<string> args)
        {
            if (args == null || args.Count == 0) return "";
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < args.Count; i++)
            {
                if (i > 0) sb.Append(' ');
                string a = args[i] ?? "";
                if (a.Length == 0) { sb.Append("\"\""); continue; }
                bool needsQuote = a.IndexOfAny(new char[] { ' ', '\t', '"' }) >= 0;
                if (!needsQuote) { sb.Append(a); continue; }
                sb.Append('"');
                int bs = 0;
                foreach (char c in a)
                {
                    if (c == '\\') { bs++; }
                    else if (c == '"')
                    {
                        sb.Append('\\', bs * 2 + 1);
                        sb.Append('"');
                        bs = 0;
                    }
                    else
                    {
                        if (bs > 0) { sb.Append('\\', bs); bs = 0; }
                        sb.Append(c);
                    }
                }
                if (bs > 0) sb.Append('\\', bs * 2);
                sb.Append('"');
            }
            return sb.ToString();
        }

        private static string GetStr(Dictionary<string, object> d, string key)
        {
            object v;
            if (!d.TryGetValue(key, out v) || v == null) return "";
            return Convert.ToString(v).Trim();
        }

        private static long GetLong(Dictionary<string, object> d, string key)
        {
            object v;
            if (!d.TryGetValue(key, out v) || v == null) return 0;
            try { return Convert.ToInt64(v); } catch { return 0; }
        }

        private static List<string> GetStrList(Dictionary<string, object> d, string key)
        {
            List<string> outList = new List<string>();
            object v;
            if (!d.TryGetValue(key, out v) || v == null) return outList;
            System.Collections.IEnumerable en = v as System.Collections.IEnumerable;
            if (en != null && !(v is string))
            {
                foreach (object o in en) outList.Add(o == null ? "" : Convert.ToString(o));
            }
            return outList;
        }
    }

    internal sealed class LauncherForm : Form
    {
        private readonly LauncherOptions _opt;
        private readonly LauncherLog _log;
        private readonly Label _titleLabel;
        private readonly Label _statusLabel;
        private readonly Label _detailLabel;
        private readonly Label _versionLabel;
        private readonly ProgressBar _progress;
        private readonly Button _retryButton;
        private readonly Button _exitButton;
        private Thread _thread;
        private volatile bool _running = false;

        public LauncherForm(LauncherOptions opt)
        {
            _opt = opt;
            _log = new LauncherLog(opt.StateDir);
            Text = "Echo Descent Launcher";
            ClientSize = new Size(560, 250);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(16, 20, 19);
            ForeColor = Color.FromArgb(220, 214, 192);
            Font = new Font("Segoe UI", 9.5f, FontStyle.Regular);

            _titleLabel = new Label();
            _titleLabel.Text = "ECHO DESCENT";
            _titleLabel.Font = new Font("Segoe UI", 20f, FontStyle.Bold);
            _titleLabel.ForeColor = Color.FromArgb(226, 164, 76);
            _titleLabel.AutoSize = true;
            _titleLabel.Location = new Point(26, 20);
            Controls.Add(_titleLabel);

            _versionLabel = new Label();
            _versionLabel.Text = "SURFACE COMMAND // AUTO-UPDATER";
            _versionLabel.Font = new Font("Consolas", 9f, FontStyle.Regular);
            _versionLabel.ForeColor = Color.FromArgb(130, 150, 132);
            _versionLabel.AutoSize = true;
            _versionLabel.Location = new Point(28, 60);
            Controls.Add(_versionLabel);

            _statusLabel = new Label();
            _statusLabel.Text = "Starting...";
            _statusLabel.Font = new Font("Segoe UI", 11f, FontStyle.Bold);
            _statusLabel.ForeColor = Color.FromArgb(232, 230, 214);
            _statusLabel.AutoSize = false;
            _statusLabel.Location = new Point(28, 96);
            _statusLabel.Size = new Size(504, 24);
            Controls.Add(_statusLabel);

            _detailLabel = new Label();
            _detailLabel.Text = "";
            _detailLabel.Font = new Font("Segoe UI", 9f, FontStyle.Regular);
            _detailLabel.ForeColor = Color.FromArgb(160, 168, 154);
            _detailLabel.AutoSize = false;
            _detailLabel.Location = new Point(28, 124);
            _detailLabel.Size = new Size(504, 38);
            Controls.Add(_detailLabel);

            _progress = new ProgressBar();
            _progress.Location = new Point(28, 174);
            _progress.Size = new Size(504, 18);
            _progress.Style = ProgressBarStyle.Continuous;
            _progress.Minimum = 0;
            _progress.Maximum = 100;
            Controls.Add(_progress);

            _retryButton = new Button();
            _retryButton.Text = "Retry";
            _retryButton.Location = new Point(352, 206);
            _retryButton.Size = new Size(84, 28);
            _retryButton.Visible = false;
            _retryButton.Click += RetryButton_Click;
            Controls.Add(_retryButton);

            _exitButton = new Button();
            _exitButton.Text = "Exit";
            _exitButton.Location = new Point(448, 206);
            _exitButton.Size = new Size(84, 28);
            _exitButton.Visible = false;
            _exitButton.Click += ExitButton_Click;
            Controls.Add(_exitButton);

            Shown += LauncherForm_Shown;
        }

        private void LauncherForm_Shown(object sender, EventArgs e)
        {
            StartWork();
        }

        private void StartWork()
        {
            if (_running) return;
            _running = true;
            _progress.Style = ProgressBarStyle.Continuous;
            _progress.Value = 0;
            _retryButton.Visible = false;
            _exitButton.Visible = false;
            _thread = new Thread(delegate()
            {
                try
                {
                    LauncherCore core = new LauncherCore(_opt, _log, UpdateStatus, UpdateProgress);
                    core.Execute();
                    Thread.Sleep(450);
                    CloseFromWorker();
                }
                catch (Exception ex)
                {
                    _log.Write("ERROR: " + ex.Message);
                    ShowError(ex.Message);
                }
            });
            _thread.IsBackground = true;
            _thread.Start();
        }

        private void UpdateStatus(string title, string detail)
        {
            if (IsDisposed) return;
            try
            {
                BeginInvoke((Action)delegate()
                {
                    if (IsDisposed) return;
                    _statusLabel.Text = title;
                    _detailLabel.Text = detail ?? "";
                });
            }
            catch { }
        }

        private void UpdateProgress(int percent)
        {
            if (IsDisposed) return;
            try
            {
                BeginInvoke((Action)delegate()
                {
                    if (IsDisposed) return;
                    if (percent < 0)
                    {
                        _progress.Style = ProgressBarStyle.Marquee;
                        _progress.MarqueeAnimationSpeed = 35;
                    }
                    else
                    {
                        _progress.Style = ProgressBarStyle.Continuous;
                        _progress.Value = Math.Max(0, Math.Min(100, percent));
                    }
                });
            }
            catch { }
        }

        private void CloseFromWorker()
        {
            if (IsDisposed) return;
            try { BeginInvoke((Action)delegate() { _running = false; Close(); }); } catch { }
        }

        private void ShowError(string message)
        {
            if (IsDisposed) return;
            try
            {
                BeginInvoke((Action)delegate()
                {
                    if (IsDisposed) return;
                    _running = false;
                    _progress.Style = ProgressBarStyle.Continuous;
                    _statusLabel.Text = "Update failed";
                    _detailLabel.Text = message;
                    _retryButton.Visible = true;
                    _exitButton.Visible = true;
                });
            }
            catch { }
        }

        private void RetryButton_Click(object sender, EventArgs e)
        {
            StartWork();
        }

        private void ExitButton_Click(object sender, EventArgs e)
        {
            Close();
        }
    }
}
