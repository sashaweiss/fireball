using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;
using System.Windows.Forms;

/// Shows the site, or a button to open it in the browser if Windows can't show
/// it here.
sealed class MainWindow : Form
{
    readonly Label message = new Label
    {
        Dock = DockStyle.Fill,
        TextAlign = ContentAlignment.MiddleCenter,
        Text = "Starting…",
    };
    readonly string url;
    /// Null until it's ready. Not typed as a `SiteView`, so that this window
    /// works even if WebView2's DLLs don't load.
    Control site;

    public MainWindow(string url)
    {
        this.url = url;
        Text = "Fireball";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font = SystemFonts.MessageBoxFont;
        var other = ActiveForm ?? Application.OpenForms.Cast<Form>().LastOrDefault();
        var screen = (other == null ? Screen.PrimaryScreen : Screen.FromControl(other)).WorkingArea;
        Size = new Size(Math.Min(Scaled(1280), screen.Width), Math.Min(Scaled(900), screen.Height));
        if (other == null)
        {
            StartPosition = FormStartPosition.CenterScreen;
        }
        else
        {
            StartPosition = FormStartPosition.Manual;
            Location = Beside(other, screen);
        }
        Controls.Add(message);
    }

    /// Down and to the right, as far as fits, or back in the corner.
    Point Beside(Form other, Rectangle screen)
    {
        var isNormal = other.WindowState == FormWindowState.Normal;
        var bounds = isNormal ? other.Bounds : other.RestoreBounds;
        var step = SystemInformation.CaptionHeight;
        var location = new Point(
            Math.Max(screen.X, Math.Min(bounds.X + step, screen.Right - Width)),
            Math.Max(screen.Y, Math.Min(bounds.Y + step, screen.Bottom - Height)));
        return location == bounds.Location ? screen.Location : location;
    }

    protected override async void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        try
        {
            await App.StartServer();
        }
        catch (Exception error)
        {
            message.Text = error.Message;
            return;
        }
        // The window was closed in the meantime.
        if (IsDisposed) { return; }
        try
        {
            await ShowSite();
        }
        catch (Exception error)
        {
            Log(error);
            if (!IsDisposed) { OfferBrowser(); }
        }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    async Task ShowSite()
    {
        var view = new SiteView { Dock = DockStyle.Fill };
        var toolbar = HistoryToolbar(view);
        view.TitleChanged += title => Text = title;
        view.WindowRequested += page => new MainWindow(page).Show();
        view.Closed += () =>
        {
            site = null;
            Close();
        };
        view.Failed += () =>
        {
            site = null;
            view.Dispose();
            toolbar.Dispose();
            OfferBrowser();
        };
        Controls.Add(view);
        try
        {
            await view.Open(url);
        }
        catch
        {
            view.Dispose();
            toolbar.Dispose();
            throw;
        }
        site = view;
        Controls.Add(toolbar);
        message.Hide();
        // Focusing it would also bring this window forward.
        if (ActiveForm == this) { view.Focus(); }
    }

    /// Back and forward buttons.
    static ToolStrip HistoryToolbar(SiteView view)
    {
        var icons = new Font("Segoe MDL2 Assets", 10);
        var back = new ToolStripButton("\uE72B", null, (sender, e) => view.GoBack())
        {
            AccessibleName = "Back",
            Enabled = false,
            Font = icons,
            ToolTipText = "Back",
        };
        var forward = new ToolStripButton("\uE72A", null, (sender, e) => view.GoForward())
        {
            AccessibleName = "Forward",
            Enabled = false,
            Font = icons,
            ToolTipText = "Forward",
        };
        view.HistoryChanged += () =>
        {
            back.Enabled = view.CanGoBack;
            forward.Enabled = view.CanGoForward;
        };
        var toolbar = new ToolStrip
        {
            GripStyle = ToolStripGripStyle.Hidden,
            RenderMode = ToolStripRenderMode.System,
        };
        toolbar.Items.Add(back);
        toolbar.Items.Add(forward);
        return toolbar;
    }

    void OfferBrowser()
    {
        Text = "Fireball";
        ClientSize = new Size(Scaled(360), Scaled(160));
        message.Text = "Fireball is running.\nKeep this window open while you use it.";
        message.Show();
        var button = new Button
        {
            Dock = DockStyle.Bottom,
            Height = Scaled(48),
            Text = "Open in browser",
        };
        button.Click += (sender, e) => OpenInBrowser(url);
        Controls.Add(button);
        AcceptButton = button;
        OpenInBrowser(url);
    }

    static void Log(Exception error)
    {
        try
        {
            Directory.CreateDirectory(Server.LogFolder);
            File.WriteAllText(Path.Combine(Server.LogFolder, "window.log"), error.ToString());
        }
        catch (Exception) { } // It's only to help find out why.
    }

    /// `LogicalToDeviceUnits` doesn't scale without an app.config.
    static int Scaled(int size)
    {
        using (var graphics = Graphics.FromHwnd(IntPtr.Zero))
        {
            return (int)(size * graphics.DpiX / 96);
        }
    }

    public static void OpenInBrowser(string url)
    {
        // Anything else could open other apps.
        if (!url.StartsWith("http://") && !url.StartsWith("https://")) { return; }
        Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        base.OnFormClosing(e);
        // The page might have unsaved changes to ask about.
        if (site != null && e.CloseReason != CloseReason.WindowsShutDown)
        {
            e.Cancel = true;
            CloseSite();
        }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    void CloseSite()
    {
        ((SiteView)site).RequestClose();
    }
}
