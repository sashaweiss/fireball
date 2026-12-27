using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;
using System.Windows.Forms;

/// Shows the site, or a button to open it in the browser if Windows can't show
/// it here. Closing it stops the server.
sealed class MainWindow : Form
{
    readonly Label message = new Label
    {
        Dock = DockStyle.Fill,
        TextAlign = ContentAlignment.MiddleCenter,
        Text = "Starting…",
    };
    Server server;
    /// Null until it's ready. Not typed as a `SiteView`, so that this window
    /// works even if WebView2's DLLs don't load.
    Control site;

    public MainWindow()
    {
        Text = "Fireball";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font = SystemFonts.MessageBoxFont;
        StartPosition = FormStartPosition.CenterScreen;
        var screen = Screen.PrimaryScreen.WorkingArea.Size;
        Size = new Size(Math.Min(Scaled(1280), screen.Width), Math.Min(Scaled(900), screen.Height));
        Controls.Add(message);
    }

    protected override async void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        try
        {
            server = await Server.Start();
        }
        catch (Exception error)
        {
            message.Text = error.Message;
            return;
        }
        // The window was closed in the meantime.
        if (IsDisposed)
        {
            server.Dispose();
            return;
        }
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
        view.TitleChanged += title => Text = title;
        view.Closed += () =>
        {
            site = null;
            Close();
        };
        view.Failed += () =>
        {
            site = null;
            Controls.Remove(view);
            OfferBrowser();
        };
        Controls.Add(view);
        try
        {
            await view.Open(Server.Url);
        }
        catch
        {
            Controls.Remove(view);
            throw;
        }
        site = view;
        message.Hide();
        view.Focus();
    }

    void OfferBrowser()
    {
        Text = "Fireball";
        ClientSize = new Size(Scaled(360), Scaled(160));
        message.Text = "Fireball is running.\nClosing this window stops it.";
        message.Show();
        var button = new Button
        {
            Dock = DockStyle.Bottom,
            Height = Scaled(48),
            Text = "Open in browser",
        };
        button.Click += (sender, e) => OpenInBrowser(Server.Url);
        Controls.Add(button);
        AcceptButton = button;
        OpenInBrowser(Server.Url);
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

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        base.OnFormClosed(e);
        server?.Dispose();
    }
}
