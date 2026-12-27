using System;
using System.IO;
using System.Reflection;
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
        new App().Run(args);
    }
}

/// Opening Fireball again shows the window that's already open.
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
}
