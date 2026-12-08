// Mistria Access setup: installs, updates or removes the mod in the game folder.
//
// Built by build_release.ps1 with the mod's files embedded (payload.zip), so
// the one .exe is the whole release. Shares fompatch.cs for the assets.zip work.
//
//   Install    first time: keeps the game's own assets.zip and SDL3.dll as
//              backups, patches a copy, drops in the speech DLLs
//   Update     after a game update or a new mod version: same steps, run on
//              whatever is there (new game files are backed up afresh)
//   Uninstall  puts the backups back and removes the mod's files
//
// Unattended: MistriaAccessSetup.exe /install|/update|/uninstall "<game folder>"
// (exit code 0 on success; progress goes to MistriaAccessSetup.log next to the exe).

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

static class MistriaAccessSetup
{
    public const string Version = "1.1";
    const string Marker = "FOM_ACCESS_PROXY_MARKER";
    const string ModFile = "assets/gml/scripts/Access/Access.gml";

    [STAThread]
    static int Main(string[] args)
    {
        if (args.Length >= 1 && args[0].StartsWith("/"))
        {
            string logPath = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "MistriaAccessSetup.log");
            Action<string> log = s => File.AppendAllText(logPath, s + "\r\n");
            try
            {
                string dir = args.Length >= 2 ? args[1] : FindGameDir();
                switch (args[0].ToLowerInvariant())
                {
                    case "/install":
                    case "/update": Install(dir, log); break;
                    case "/uninstall": Uninstall(dir, log); break;
                    default: log("unknown option " + args[0]); return 2;
                }
                return 0;
            }
            catch (Exception e)
            {
                log("ERROR: " + e.Message);
                return 1;
            }
        }
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new SetupForm());
        return 0;
    }

    // ------------------------------------------------------------ finding the game

    public static string FindGameDir()
    {
        var candidates = new List<string>();
        try
        {
            using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam"))
            {
                string steam = key == null ? null : key.GetValue("SteamPath") as string;
                if (!string.IsNullOrEmpty(steam))
                {
                    steam = steam.Replace('/', '\\');
                    candidates.Add(Path.Combine(steam, @"steamapps\common\Fields of Mistria"));
                    string vdf = Path.Combine(steam, @"steamapps\libraryfolders.vdf");
                    if (File.Exists(vdf))
                    {
                        foreach (string line in File.ReadAllLines(vdf))
                        {
                            string t = line.Trim();
                            if (!t.StartsWith("\"path\"")) continue;
                            int q = t.IndexOf('"', 6);
                            int q2 = q < 0 ? -1 : t.IndexOf('"', q + 1);
                            if (q < 0 || q2 < 0) continue;
                            string lib = t.Substring(q + 1, q2 - q - 1).Replace("\\\\", "\\");
                            candidates.Add(Path.Combine(lib, @"steamapps\common\Fields of Mistria"));
                        }
                    }
                }
            }
        }
        catch (Exception) { }
        candidates.Add(@"C:\Program Files (x86)\Steam\steamapps\common\Fields of Mistria");
        foreach (string c in candidates)
        {
            if (File.Exists(Path.Combine(c, "FieldsOfMistria.exe"))) return c;
        }
        return candidates[candidates.Count - 1];
    }

    static void CheckGameDir(string dir)
    {
        if (string.IsNullOrEmpty(dir) || !File.Exists(Path.Combine(dir, "FieldsOfMistria.exe")))
            throw new Exception("That folder doesn't contain FieldsOfMistria.exe. Pick the game's folder (Steam: steamapps\\common\\Fields of Mistria).");
        if (Process.GetProcessesByName("FieldsOfMistria").Length > 0)
            throw new Exception("Fields of Mistria is running. Close it, then try again.");
    }

    static bool IsProxy(string path)
    {
        if (!File.Exists(path)) return false;
        byte[] bytes = File.ReadAllBytes(path);
        return Encoding.ASCII.GetString(bytes).Contains(Marker);
    }

    // The embedded payload: mod\ (edits.txt, add\...), SDL3.dll, nvdaControllerClient.dll.
    static string ExtractPayload()
    {
        string dir = Path.Combine(Path.GetTempPath(), "MistriaAccessSetup-" + Process.GetCurrentProcess().Id);
        if (Directory.Exists(dir)) Directory.Delete(dir, true);
        Directory.CreateDirectory(dir);
        string zip = Path.Combine(dir, "payload.zip");
        using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
        {
            if (s == null) throw new Exception("This setup program is missing its files (payload.zip).");
            using (var f = File.Create(zip)) s.CopyTo(f);
        }
        ZipFile.ExtractToDirectory(zip, dir);
        return dir;
    }

    // ------------------------------------------------------------ install / update

    public static void Install(string gameDir, Action<string> log)
    {
        CheckGameDir(gameDir);
        string zip = Path.Combine(gameDir, "assets.zip");
        string backup = Path.Combine(gameDir, "assets.zip.fom-backup");
        string sdl = Path.Combine(gameDir, "SDL3.dll");
        string sdlOrig = Path.Combine(gameDir, "SDL3_orig.dll");
        if (!File.Exists(zip) || !File.Exists(sdl)) throw new Exception("assets.zip or SDL3.dll is missing from the game folder.");

        string payload = ExtractPayload();
        try
        {
            FomPatch.Log = log;

            // 1. The game's own SDL3.dll. If SDL3.dll isn't the proxy it's the game's (fresh install or a game update).
            if (!IsProxy(sdl))
            {
                File.Copy(sdl, sdlOrig, true);
                log("Kept the game's SDL3.dll as SDL3_orig.dll");
            }
            else if (!File.Exists(sdlOrig))
            {
                throw new Exception("SDL3.dll is the mod's but SDL3_orig.dll is missing. In Steam, verify the game files, then run Install again.");
            }

            // 2. assets.zip. A zip without the mod is an original: back it up. One with the mod is patched from the backup.
            bool zipHasMod = FomPatch.Has(zip, ModFile);
            if (!zipHasMod)
            {
                log("Backing up assets.zip (about 600 MB, this takes a moment)...");
                File.Copy(zip, backup, true);
            }
            else if (!File.Exists(backup))
            {
                throw new Exception("assets.zip already has the mod but the backup is missing. In Steam, verify the game files, then run Install again.");
            }

            // 3. Patch from the backup.
            log("Patching assets.zip...");
            FomPatch.Patch(backup, zip, Path.Combine(payload, "mod"));

            // 4. The speech DLLs.
            File.Copy(Path.Combine(payload, "SDL3.dll"), sdl, true);
            File.Copy(Path.Combine(payload, "nvdaControllerClient.dll"), Path.Combine(gameDir, "nvdaControllerClient.dll"), true);
            log("Mistria Access " + Version + " installed. Start the game from Steam as usual.");
        }
        finally
        {
            try { Directory.Delete(payload, true); } catch (Exception) { }
        }
    }

    // ------------------------------------------------------------ uninstall

    public static void Uninstall(string gameDir, Action<string> log)
    {
        CheckGameDir(gameDir);
        string backup = Path.Combine(gameDir, "assets.zip.fom-backup");
        string sdlOrig = Path.Combine(gameDir, "SDL3_orig.dll");
        bool any = false;
        if (File.Exists(backup))
        {
            string zip = Path.Combine(gameDir, "assets.zip");
            if (File.Exists(zip)) File.Delete(zip);
            File.Move(backup, zip);
            log("Restored assets.zip");
            any = true;
        }
        if (File.Exists(sdlOrig))
        {
            string sdl = Path.Combine(gameDir, "SDL3.dll");
            if (File.Exists(sdl)) File.Delete(sdl);
            File.Move(sdlOrig, sdl);
            log("Restored SDL3.dll");
            any = true;
        }
        foreach (string f in new[] { "nvdaControllerClient.dll", "mistria_access.log", "fom_access.log" })
        {
            string p = Path.Combine(gameDir, f);
            if (File.Exists(p)) { File.Delete(p); any = true; }
        }
        log(any ? "Mistria Access removed. The game is back to the way it was." : "Nothing to remove: Mistria Access isn't installed there.");
    }
}

// ------------------------------------------------------------ the window

class SetupForm : Form
{
    TextBox txtDir;
    Button btnBrowse, btnInstall, btnUpdate, btnUninstall, btnClose;
    TextBox txtStatus;
    bool busy;

    public SetupForm()
    {
        Text = "Mistria Access " + MistriaAccessSetup.Version + " Setup";
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        ClientSize = new Size(560, 400);
        Font = new Font("Segoe UI", 10f);

        var lblIntro = new Label
        {
            Text = "Screen reader support for Fields of Mistria, with NVDA. Choose Install the first time, "
                 + "Update after a game update or a new mod version, Uninstall to put the game back.",
            Location = new Point(12, 12),
            Size = new Size(536, 50),
        };
        var lblDir = new Label { Text = "&Game folder:", Location = new Point(12, 70), AutoSize = true };
        txtDir = new TextBox
        {
            Location = new Point(12, 92),
            Size = new Size(440, 27),
            Text = MistriaAccessSetup.FindGameDir(),
            AccessibleName = "Game folder",
        };
        btnBrowse = new Button { Text = "B&rowse...", Location = new Point(460, 90), Size = new Size(88, 30) };
        btnBrowse.Click += (s, e) => Browse();

        btnInstall = new Button { Text = "&Install", Location = new Point(12, 134), Size = new Size(120, 34) };
        btnInstall.AccessibleDescription = "Installs Mistria Access into the game folder for the first time.";
        btnInstall.Click += (s, e) => Run("Install", MistriaAccessSetup.Install);
        btnUpdate = new Button { Text = "&Update", Location = new Point(144, 134), Size = new Size(120, 34) };
        btnUpdate.AccessibleDescription = "Re-applies Mistria Access after a game update, or installs a newer version of the mod.";
        btnUpdate.Click += (s, e) => Run("Update", MistriaAccessSetup.Install);
        btnUninstall = new Button { Text = "U&ninstall", Location = new Point(276, 134), Size = new Size(120, 34) };
        btnUninstall.AccessibleDescription = "Removes Mistria Access and restores the game's original files.";
        btnUninstall.Click += (s, e) => Run("Uninstall", MistriaAccessSetup.Uninstall);
        btnClose = new Button { Text = "&Close", Location = new Point(428, 134), Size = new Size(120, 34) };
        btnClose.Click += (s, e) => Close();

        var lblStatus = new Label { Text = "&Progress:", Location = new Point(12, 182), AutoSize = true };
        txtStatus = new TextBox
        {
            Location = new Point(12, 204),
            Size = new Size(536, 184),
            Multiline = true,
            ReadOnly = true,
            ScrollBars = ScrollBars.Vertical,
            AccessibleName = "Progress",
            Text = "Ready.",
        };

        Controls.AddRange(new Control[] { lblIntro, lblDir, txtDir, btnBrowse, btnInstall, btnUpdate, btnUninstall, btnClose, lblStatus, txtStatus });
        AcceptButton = btnInstall;
        CancelButton = btnClose;
        FormClosing += (s, e) => { if (busy) e.Cancel = true; };
    }

    void Browse()
    {
        using (var d = new FolderBrowserDialog { Description = "Pick the Fields of Mistria game folder", SelectedPath = txtDir.Text })
        {
            if (d.ShowDialog(this) == DialogResult.OK) txtDir.Text = d.SelectedPath;
        }
    }

    void Status(string line)
    {
        if (InvokeRequired) { BeginInvoke(new Action<string>(Status), line); return; }
        txtStatus.AppendText(line + Environment.NewLine);
    }

    void SetBusy(bool on)
    {
        busy = on;
        foreach (var b in new[] { btnBrowse, btnInstall, btnUpdate, btnUninstall, btnClose }) b.Enabled = !on;
        txtDir.Enabled = !on;
        UseWaitCursor = on;
    }

    void Run(string what, Action<string, Action<string>> action)
    {
        string dir = txtDir.Text.Trim();
        txtStatus.Text = what + "..." + Environment.NewLine;
        SetBusy(true);
        var t = new Thread(() =>
        {
            string result;
            bool ok;
            try
            {
                action(dir, Status);
                ok = true;
                result = what == "Uninstall"
                    ? "Done. Mistria Access has been removed."
                    : "Done. Mistria Access " + MistriaAccessSetup.Version + " is installed. Start the game from Steam as usual; it says \"Mistria Access\" when it starts.";
            }
            catch (Exception e)
            {
                ok = false;
                result = what + " failed: " + e.Message;
                Status("ERROR: " + e.Message);
            }
            BeginInvoke(new Action(() =>
            {
                SetBusy(false);
                MessageBox.Show(this, result, "Mistria Access Setup", MessageBoxButtons.OK, ok ? MessageBoxIcon.Information : MessageBoxIcon.Error);
                btnClose.Focus();
            }));
        });
        t.IsBackground = true;
        t.Start();
    }
}
