using System;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

/// Shows the site with WebView2, which is Edge's engine and updates with it.
sealed class SiteView : WebView2
{
    const string blank = "about:blank";

    /// Every window shares it. Null if a new one is needed.
    static Task<CoreWebView2Environment> environment;

    static SiteView()
    {
        // This fails once the loader is in use.
        CoreWebView2Environment.SetLoaderDllFolderPath(Program.Runtime);
    }

    public event Action<string> TitleChanged;
    /// The page agreed to close.
    public event Action Closed;
    public event Action Failed;
    /// Whether it can go back or forward might have changed.
    public event Action HistoryChanged;
    /// Asked to show a page of the site in another window.
    public event Action<string> WindowRequested;

    /// Throws if WebView2 isn't installed.
    public async Task Open(string url)
    {
        if (environment == null) { environment = CreateEnvironment(); }
        try
        {
            await EnsureCoreWebView2Async(await environment);
        }
        catch
        {
            environment = null;
            throw;
        }

        CoreWebView2.Settings.IsStatusBarEnabled = false;
        // It would ask Microsoft about addresses, and they're all on this computer.
        CoreWebView2.Settings.IsReputationCheckingRequired = false;
        CoreWebView2.DocumentTitleChanged += (sender, e) =>
        {
            if (CoreWebView2.Source != blank) { TitleChanged?.Invoke(CoreWebView2.DocumentTitle); }
        };
        CoreWebView2.HistoryChanged += (sender, e) => HistoryChanged?.Invoke();
        CoreWebView2.NavigationStarting += (sender, e) =>
        {
            if (e.Uri == blank || e.Uri.StartsWith(Server.Url)) { return; }
            e.Cancel = true;
            MainWindow.OpenInBrowser(e.Uri);
        };
        CoreWebView2.NewWindowRequested += (sender, e) =>
        {
            e.Handled = true;
            var page = e.Uri;
            if (page.StartsWith(Server.Url)) { Later(() => WindowRequested?.Invoke(page)); }
            else { MainWindow.OpenInBrowser(page); }
        };
        CoreWebView2.NavigationCompleted += (sender, e) =>
        {
            if (e.IsSuccess && CoreWebView2.Source == blank) { Closed?.Invoke(); }
        };
        CoreWebView2.ProcessFailed += (sender, e) =>
        {
            switch (e.ProcessFailedKind)
            {
                case CoreWebView2ProcessFailedKind.BrowserProcessExited:
                    environment = null;
                    Later(() => Failed?.Invoke());
                    break;
                case CoreWebView2ProcessFailedKind.RenderProcessExited:
                    Later(() => Failed?.Invoke());
                    break;
            }
        };
        CoreWebView2.Navigate(url);
    }

    /// Leaves the page, which first asks about any unsaved changes.
    public void RequestClose()
    {
        CoreWebView2.Navigate(blank);
    }

    /// Also gets the keys pressed in the page.
    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyData != (Keys.Control | Keys.N)) { return; }
        e.Handled = true;
        Later(() => WindowRequested?.Invoke(Server.Url));
    }

    /// WebView2 waits for its events to be handled, so they shouldn't do much.
    void Later(Action action)
    {
        BeginInvoke(action);
    }

    static Task<CoreWebView2Environment> CreateEnvironment()
    {
        var data = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "fireball",
            "WebView2");
        return CoreWebView2Environment.CreateAsync(null, data);
    }
}
