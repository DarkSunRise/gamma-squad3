using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;

internal sealed class MainForm : Form
{
    public bool AutoInstall;

    static readonly Color Ink = Color.FromArgb(16, 23, 24);
    static readonly Color Card = Color.FromArgb(31, 43, 43);
    static readonly Color Field = Color.FromArgb(20, 30, 30);
    static readonly Color Slate = Color.FromArgb(52, 72, 70);
    static readonly Color White = Color.FromArgb(241, 245, 237);
    static readonly Color Muted = Color.FromArgb(176, 195, 188);
    static readonly Color Lime = Color.FromArgb(183, 230, 134);
    static readonly Color Amber = Color.FromArgb(255, 190, 118);

    readonly TextBox path, gamma, journal, server, nick;
    readonly Label disk, hint, status;
    readonly Button primary, coop, update, vpn, browse, browseGamma;
    readonly CheckBox local;
    readonly Panel source, network, online, bar;
    readonly Label download, space, infoTitle, infoBody, nameHint;
    readonly Timer pulse = new Timer { Interval = 100 };
    readonly Queue<string> messages = new Queue<string>();
    bool installed, upgradeable, busy, installing;
    int step, completed, total;
    string shownRoot;
    readonly string invitation = Backend.Invitation();

    public MainForm(string root)
    {
        SuspendLayout();
        Text = "Squad3  /  GAMMA MT";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font = new Font("Segoe UI", 10);
        BackColor = Ink;
        ForeColor = White;
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(700, 528);

        Panel mark = Box(this, 24, 19, 50, 50, Ink);
        mark.Paint += DrawSignal;
        Caption(this, 86, 11, 360, 40, "SQUAD 3", 21, White, true);
        Caption(this, 88, 47, 405, 22, "GAMMA MT    /    онлайн и кооп    /    v" + Backend.Version, 9.5f, Muted, false);
        vpn = Command(this, 522, 25, 154, 38, "Radmin VPN  ↗", false);

        Panel card = Box(this, 24, 86, 652, 276, Card);
        Caption(card, 18, 12, 225, 24, "Папка игры", 11, White, true);
        disk = Caption(card, 250, 12, 384, 24, "", 9.5f, Muted, false);
        disk.TextAlign = ContentAlignment.MiddleRight;
        path = PathBox(card, 44);
        browse = Command(card, 526, 44, 106, 36, "Выбрать", false);
        hint = Caption(card, 18, 82, 616, 23, "", 9.25f, Muted, false);

        source = Box(card, 0, 110, 652, 99, Card);
        local = new CheckBox {
            Text = "Использовать установленную GAMMA 0.9.5.1",
            ForeColor = White, FlatStyle = FlatStyle.Flat, Cursor = Cursors.Hand
        };
        Place(source, local, 20, 1, 520, 25);
        gamma = PathBox(source, 32);
        browseGamma = Command(source, 526, 32, 106, 36, "Выбрать", false);
        space = Caption(source, 18, 70, 616, 24, "Нужно 8 ГиБ на том же диске NTFS или ReFS, на другом диске — 87 ГиБ.", 9.25f, Muted, false);
        download = Caption(source, 18, 30, 616, 58, "Для загрузки GAMMA с нуля нужно 170 ГиБ свободного места.\r\nПервая установка может занять несколько часов.", 10, Muted, false);

        network = Box(card, 0, 110, 652, 99, Card);
        infoTitle = Caption(network, 18, 3, 616, 25, "", 11, Lime, true);
        infoBody = Caption(network, 18, 31, 616, 61, "", 10, Muted, false);
        primary = Command(card, 20, 210, 300, 46, "Установить", true);
        coop = Command(card, 332, 210, 144, 46, "Обычный кооп", false);
        update = Command(card, 332, 210, 300, 46, "Проверить обновления", false);
        ToolTip tip = new ToolTip();
        tip.SetToolTip(coop, "Мир загружает один из вас, до пяти игроков.\r\nВойдите в одну сеть, выберите «Подключиться к сессии» и введите IP хоста. Порт 27015.");
        tip.SetToolTip(vpn, "Нужен только для обычного коопа");

        online = Box(card, 0, 110, 652, 99, Card);
        Caption(online, 18, 0, 200, 22, "Имя в Зоне", 9.25f, Muted, false);
        Caption(online, 250, 0, 380, 22, "Адрес сервера", 9.25f, Muted, false);
        nick = PathBox(online, 24, 20, 216);
        server = PathBox(online, 24, 252, 380);
        nick.MaxLength = 20;
        nick.AccessibleName = "Имя в Зоне";
        server.AccessibleName = "Адрес сервера";
        nameHint = Caption(online, 18, 66, 616, 24, "", 9.25f, Muted, false);

        bar = Box(this, 24, 362, 652, 4, Slate);
        bar.Paint += delegate(object sender, PaintEventArgs e) {
            if (!busy) return;
            int width = total == 0 ? bar.Width / 4 : bar.Width * completed / total;
            using (Brush brush = new SolidBrush(Lime))
                e.Graphics.FillRectangle(brush, total == 0 ? (bar.Width + width) * step / 40 - width : 0, 0, width, bar.Height);
        };
        status = Caption(this, 24, 375, 652, 30, "Готово", 10.5f, Lime, true);
        Panel logBox = Box(this, 24, 412, 652, 94, Field);
        journal = new TextBox {
            Multiline = true, ReadOnly = true, BorderStyle = BorderStyle.None,
            BackColor = Field, ForeColor = Muted, Font = new Font("Consolas", 9.5f),
            ScrollBars = ScrollBars.Vertical, WordWrap = true, TabStop = false,
            AccessibleName = "Журнал"
        };
        Place(logBox, journal, 10, 8, 634, 78);

        path.AccessibleName = "Папка игры";
        gamma.AccessibleName = "Папка GAMMA с Anomaly и MO2";
        try { path.Text = String.IsNullOrWhiteSpace(root) ? Backend.DefaultRoot() : root; }
        catch (Exception ex) { path.Text = @"C:\S3MT"; Log(ex.Message); }
        path.TextChanged += delegate { RefreshPath(); };
        local.CheckedChanged += delegate { RefreshSource(); if (local.Checked) gamma.Focus(); };
        browse.Click += delegate { Choose(path, "Выберите папку Squad3 MT"); };
        browseGamma.Click += delegate { Choose(gamma, "Выберите папку GAMMA с Anomaly и MO2"); };
        primary.Click += delegate { if (installed) StartOnline(); else StartGameOrInstall(); };
        coop.Click += delegate { StartGameOrInstall(); };
        update.Click += delegate { CheckUpdate(); };
        vpn.Click += delegate {
            Run("Открываем Radmin VPN…", "Запущен Radmin VPN или открыта страница загрузки",
                delegate { Backend.Vpn(); return false; }, false);
        };
        pulse.Tick += delegate { step = (step + 1) % 40; bar.Invalidate(); FlushLog(); };
        FormClosed += delegate { pulse.Dispose(); };
        FormClosing += delegate(object sender, FormClosingEventArgs e) {
            if (!installing) return;
            e.Cancel = true;
            Notice("Идёт установка. Окно можно свернуть, пока она не завершится.", Amber);
        };
        RefreshPath();
        Shown += delegate {
            if (AutoInstall) StartGameOrInstall(true);
            else CheckUpdate();
        };
        ResumeLayout(true);
    }

    static void Place(Control parent, Control item, int x, int y, int w, int h)
    {
        item.SetBounds(x, y, w, h);
        parent.Controls.Add(item);
    }

    static Panel Box(Control parent, int x, int y, int w, int h, Color fill)
    {
        Panel p = new Panel { BackColor = fill };
        Place(parent, p, x, y, w, h);
        return p;
    }

    static Label Caption(Control parent, int x, int y, int w, int h, string text, float size, Color color, bool bold)
    {
        Label label = new Label {
            Text = text, AutoEllipsis = true, UseMnemonic = false, ForeColor = color,
            TextAlign = ContentAlignment.MiddleLeft, Font = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular)
        };
        Place(parent, label, x, y, w, h);
        return label;
    }

    static TextBox PathBox(Control parent, int y, int x = 20, int w = 496)
    {
        Panel frame = Box(parent, x, y, w, 36, Field);
        TextBox box = new TextBox { BackColor = Field, ForeColor = White, BorderStyle = BorderStyle.None };
        Place(frame, box, 10, 8, w - 20, 24);
        frame.Click += delegate { box.Focus(); };
        return box;
    }

    static Button Command(Control parent, int x, int y, int w, int h, string text, bool main)
    {
        Button button = new Button {
            Text = text, FlatStyle = FlatStyle.Flat, Cursor = Cursors.Hand,
            Font = new Font("Segoe UI", main ? 11 : 10, FontStyle.Bold),
            BackColor = main ? Lime : Slate, ForeColor = main ? Ink : White,
            UseVisualStyleBackColor = false
        };
        button.FlatAppearance.BorderSize = 0;
        button.FlatAppearance.MouseOverBackColor = main ? Color.FromArgb(205, 245, 164) : Color.FromArgb(68, 94, 90);
        Place(parent, button, x, y, w, h);
        return button;
    }

    static void DrawSignal(object sender, PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        float s = ((Control)sender).Width / 50f;
        g.ScaleTransform(s, s);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (Pen ring = new Pen(Slate, 2))
        using (Pen beam = new Pen(Lime, 2))
        using (Brush dot = new SolidBrush(Lime)) {
            g.DrawEllipse(ring, 3, 3, 44, 44);
            g.DrawEllipse(ring, 12, 12, 26, 26);
            g.DrawArc(beam, 3, 3, 44, 44, -80, 110);
            g.DrawLine(beam, 25, 25, 41, 10);
            g.FillEllipse(dot, 22, 22, 6, 6);
            g.FillEllipse(dot, 12, 14, 5, 5);
            g.FillEllipse(dot, 30, 34, 5, 5);
        }
    }

    static string ValueOf(TextBox field) { return field.Text.Trim().Trim('"'); }

    void Choose(TextBox field, string title)
    {
        using (FolderBrowserDialog dialog = new FolderBrowserDialog()) {
            dialog.Description = title;
            dialog.SelectedPath = ValueOf(field);
            dialog.ShowNewFolderButton = field == path;
            if (dialog.ShowDialog(this) == DialogResult.OK) field.Text = dialog.SelectedPath;
        }
    }

    void RefreshSource()
    {
        bool existing = local.Checked;
        gamma.Parent.Visible = browseGamma.Visible = space.Visible = existing;
        download.Visible = !existing;
    }

    void RefreshPath()
    {
        string root = ValueOf(path);
        bool valid = root.Length <= 48 && Regex.IsMatch(root, @"^[A-Za-z]:\\[A-Za-z0-9_\\.-]+$");
        installed = upgradeable = false;
        disk.Text = "";
        if (valid) {
            try {
                installed = Backend.Installed(root);
                upgradeable = !installed && Backend.Upgradeable(root);
                DriveInfo d = new DriveInfo(Path.GetPathRoot(root));
                if (d.IsReady) disk.Text = d.Name + "    " + (d.AvailableFreeSpace >> 30) + " ГиБ свободно";
            } catch (Exception ex) { disk.Text = ex.Message; }
        }
        hint.Text = (installed || upgradeable) ? "Для совместной игры нужны одинаковые версии сборки."
                                               : @"Короткий путь без пробелов и кириллицы, например D:\S3MT.";
        hint.ForeColor = valid ? Muted : Amber;
        network.Visible = upgradeable;
        online.Visible = coop.Visible = installed;
        update.SetBounds(coop.Left + (installed ? coop.Width + (coop.Left - primary.Right) : 0), coop.Top,
                         installed ? coop.Width : primary.Width, coop.Height);
        update.Text = installed ? "Обновления" : "Проверить обновления";
        if (installed) ShowOnline(root);
        source.Visible = !installed && !upgradeable;
        infoTitle.Text = "Доступно обновление игры";
        infoBody.Text = "В этой папке найдена предыдущая версия. Закройте игру и нажмите\r\n«Обновить», чтобы установить версию " + Backend.Version + ".";
        primary.Text = installed ? "Играть онлайн" : upgradeable ? "Обновить" : "Установить";
        primary.Enabled = !busy && valid;
        update.Enabled = coop.Enabled = !busy && valid;
        RefreshSource();
    }

    void ShowOnline(string root)
    {
        bool character = Backend.HasCharacter(root);
        if (shownRoot != root) {
            shownRoot = root;
            string[] saved = Backend.OnlineSettings(root);
            server.Text = invitation.Length > 0 ? invitation : saved[0];
            nick.Text = saved[1];
        }
        nick.ReadOnly = busy || character;
        server.ReadOnly = busy;
        nameHint.Text = character ? "Персонаж хранится на сервере под этим именем."
                                  : "Латинские буквы, цифры и _. После первого входа имя уже не поменять.";
    }

    void StartOnline()
    {
        string root = ValueOf(path), name = nick.Text.Trim(), address = Backend.Address(server.Text);
        if (!Backend.ValidName(name)) {
            Notice("Придумайте имя: до 20 латинских букв, цифр или _, но не Player.", Amber);
            nick.Focus();
            return;
        }
        if (address.Length == 0) {
            Notice("Вставьте адрес сервера, который вам прислали.", Amber);
            server.Focus();
            return;
        }
        nick.Text = name;
        server.Text = address;
        Run("Заходим в онлайн-мир…", "Игра запущена и подключится сама",
            delegate { Backend.PlayOnline(root, address, name, Log); return false; }, true);
    }

    void Notice(string text, Color color)
    {
        status.ForeColor = color;
        status.Text = text;
    }

    // Installation subprocesses can emit thousands of lines. Batch them on the UI timer.
    void Log(string text)
    {
        if (String.IsNullOrWhiteSpace(text)) return;
        lock (messages) {
            if (messages.Count >= 200) messages.Dequeue();
            messages.Enqueue(text.TrimEnd());
        }
    }

    void FlushLog()
    {
        StringBuilder chunk = new StringBuilder();
        lock (messages) {
            while (messages.Count > 0) chunk.AppendLine(messages.Dequeue());
        }
        if (chunk.Length == 0) return;
        if (installing) {
            var matches = Regex.Matches(chunk.ToString(), @"\[(\d{1,5})/(\d{1,5})\]");
            if (matches.Count > 0) {
                var match = matches[matches.Count - 1];
                completed = Int32.Parse(match.Groups[1].Value);
                total = Int32.Parse(match.Groups[2].Value);
                Notice(completed < total ? "GAMMA   •   " + completed + " из " + total + " компонентов" :
                       "Собираем игру и проверяем файлы…", White);
            }
        }
        if (journal.TextLength > 24000) journal.Text = journal.Text.Substring(journal.TextLength - 12000);
        journal.AppendText(chunk.ToString());
        journal.SelectionStart = journal.TextLength;
        journal.ScrollToCaret();
    }

    async void Run(string start, string done, Func<bool> job, bool installation, bool checking = false)
    {
        if (busy) return;
        busy = true;
        completed = total = 0;
        installing = installation;
        path.ReadOnly = gamma.ReadOnly = nick.ReadOnly = server.ReadOnly = true;
        primary.Enabled = coop.Enabled = update.Enabled = browse.Enabled = browseGamma.Enabled = vpn.Enabled = local.Enabled = false;
        Notice(start, White);
        Log(start);
        FlushLog();
        pulse.Start();
        bool close = false;
        try {
            close = await Task.Run(job);
            if (IsDisposed) return;
            if (close) done = "Запускаем новую версию лаунчера…";
            Notice(done, Lime);
            Log(done);
        } catch (Exception ex) {
            if (IsDisposed) return;
            Notice(checking ? (installed ? "Обновления недоступны. Можно играть без проверки." : "Не удалось проверить обновления.")
                            : ex.Message.Length <= 80 ? ex.Message.Trim() : "Не удалось выполнить действие. Подробности в журнале.", Amber);
            Log(ex.Message);
        } finally {
            busy = installing = false;
            if (!IsDisposed) {
                pulse.Stop();
                bar.Invalidate();
                FlushLog();
                path.ReadOnly = gamma.ReadOnly = false;
                browse.Enabled = browseGamma.Enabled = vpn.Enabled = local.Enabled = true;
                RefreshPath();
            }
        }
        if (close) Close();
    }

    void CheckUpdate()
    {
        string root = ValueOf(path);
        if (!update.Enabled) return;
        Run("Проверяем обновления…", upgradeable ? "Лаунчер актуален. Нажмите «Обновить» для обновления игры." : "Лаунчер актуален",
            delegate { return Backend.Update(root, Log); }, false, true);
    }

    void StartGameOrInstall(bool automatic = false)
    {
        string root = ValueOf(path);
        if (installed && !automatic) {
            Run("Запускаем игру…", "Игра запущена", delegate { Backend.Play(root); return false; }, false);
            return;
        }
        bool reuse = !automatic && !upgradeable && local.Checked;
        string basePath = reuse ? ValueOf(gamma) : "";
        if (reuse && basePath.Length == 0) {
            Notice("Выберите папку GAMMA, в которой лежат Anomaly и MO2.", Amber);
            gamma.Focus();
            return;
        }
        Run(automatic || upgradeable ? "Обновляем игру. Окно можно свернуть." : "Устанавливаем GAMMA MT. Окно можно свернуть.",
            "Готово. Введите имя и нажмите «Играть онлайн».",
            delegate { Backend.Install(root, basePath, Log); return false; }, true);
    }
}
