using System;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.VisualBasic.ApplicationServices;

static class Program
{
    /// The server, and the DLLs that it and this app need.
    public static readonly string Runtime =
        Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "runtime");

    [STAThread]
    static void Main(string[] args)
    {
        AppDomain.CurrentDomain.AssemblyResolve += (sender, e) =>
        {
            var file = Path.Combine(Runtime, new AssemblyName(e.Name).Name + ".dll");
            // `LoadFrom` refuses files that came from a downloaded zip.
            return File.Exists(file) ? Assembly.UnsafeLoadFrom(file) : null;
        };
        // If Fireball is already running, lets it put its new window in front.
        AllowSetForegroundWindow(anyProcess);
        new App().Run(args);
    }

    const int anyProcess = -1;

    [DllImport("user32.dll")]
    static extern bool AllowSetForegroundWindow(int process);
}

/// Owns the server, which stops when the last window closes. Opening Fireball
/// again opens another window.
sealed class App : WindowsFormsApplicationBase
{
    static Task<Server> server;

    public App()
    {
        IsSingleInstance = true;
        EnableVisualStyles = true;
        ShutdownStyle = ShutdownMode.AfterAllFormsClose;
    }

    /// Every window shares it.
    public static Task<Server> StartServer()
    {
        if (server == null || server.IsFaulted) { server = Server.Start(); }
        return server;
    }

    protected override void OnCreateMainForm()
    {
        MainForm = new MainWindow(Server.Url);
    }

    protected override void OnStartupNextInstance(StartupNextInstanceEventArgs e)
    {
        var window = new MainWindow(Server.Url);
        window.Show();
        window.Activate();
    }

    protected override void OnShutdown()
    {
        if (server?.Status == TaskStatus.RanToCompletion) { server.Result.Dispose(); }
        base.OnShutdown();
    }
}
