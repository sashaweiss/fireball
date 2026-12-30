using System;
using System.Diagnostics;
using System.Drawing;
using System.Windows.Forms;

/// Starts the server, opens the site in the browser, and stops the server when
/// it closes.
sealed class MainWindow : Form
{
    readonly Label message = new Label
    {
        Dock = DockStyle.Fill,
        TextAlign = ContentAlignment.MiddleCenter,
        Text = "Starting…",
    };
    readonly Button open = new Button
    {
        Dock = DockStyle.Bottom,
        Enabled = false,
        Text = "Open in browser",
    };
    /// Null until it's running.
    Server server;

    public MainWindow()
    {
        Text = "Fireball";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font = SystemFonts.MessageBoxFont;
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(Scaled(360), Scaled(160));
        open.Height = Scaled(48);
        open.Click += (sender, e) => OpenSite();
        AcceptButton = open;
        Controls.Add(message);
        Controls.Add(open);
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
            open.Hide();
            return;
        }
        // The window was closed in the meantime.
        if (IsDisposed)
        {
            server.Dispose();
            return;
        }
        message.Text = "Fireball is running.\nKeep this window open while you use it.";
        open.Enabled = true;
        open.Focus();
        OpenSite();
    }

    public void OpenSite()
    {
        if (server == null) { return; }
        Process.Start(new ProcessStartInfo(Server.Url) { UseShellExecute = true });
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        server?.Dispose();
        base.OnFormClosed(e);
    }

    /// `LogicalToDeviceUnits` doesn't scale without an app.config.
    static int Scaled(int size)
    {
        using (var graphics = Graphics.FromHwnd(IntPtr.Zero))
        {
            return (int)(size * graphics.DpiX / 96);
        }
    }
}
