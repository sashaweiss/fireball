using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.VisualBasic.ApplicationServices;

static class Program
{
    /// The server, and the DLLs that it needs.
    public static readonly string Runtime =
        Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "runtime");

    [STAThread]
    static void Main(string[] args)
    {
        // If Fireball is already running, lets it put its window in front.
        AllowSetForegroundWindow(anyProcess);
        new App().Run(args);
    }

    const int anyProcess = -1;

    [DllImport("user32.dll")]
    static extern bool AllowSetForegroundWindow(int process);
}

/// Keeps one window, which owns the server. Opening Fireball again brings it
/// forward and opens the site.
sealed class App : WindowsFormsApplicationBase
{
    public App()
    {
        IsSingleInstance = true;
        EnableVisualStyles = true;
    }

    protected override void OnCreateMainForm()
    {
        MainForm = new MainWindow();
    }

    protected override void OnStartupNextInstance(StartupNextInstanceEventArgs e)
    {
        var window = (MainWindow)MainForm;
        if (window.WindowState == FormWindowState.Minimized)
        {
            window.WindowState = FormWindowState.Normal;
        }
        window.Activate();
        window.OpenSite();
    }
}
