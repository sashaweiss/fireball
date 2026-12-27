using System;
using System.IO;
using System.Threading.Tasks;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

/// Shows the site with WebView2, which is Edge's engine and updates with it.
sealed class SiteView : WebView2
{
    const string blank = "about:blank";

    public event Action<string> TitleChanged;
    /// The page agreed to close.
    public event Action Closed;
    public event Action Failed;

    /// Throws if WebView2 isn't installed.
    public async Task Open(string url)
    {
        CoreWebView2Environment.SetLoaderDllFolderPath(Program.Runtime);
        var data = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "fireball",
            "WebView2");
        await EnsureCoreWebView2Async(await CoreWebView2Environment.CreateAsync(null, data));

        CoreWebView2.Settings.IsStatusBarEnabled = false;
        // It would ask Microsoft about addresses, and they're all on this computer.
        CoreWebView2.Settings.IsReputationCheckingRequired = false;
        CoreWebView2.DocumentTitleChanged += (sender, e) =>
        {
            if (CoreWebView2.Source != blank) { TitleChanged?.Invoke(CoreWebView2.DocumentTitle); }
        };
        CoreWebView2.NavigationStarting += (sender, e) =>
        {
            if (e.Uri == blank || e.Uri.StartsWith(url)) { return; }
            e.Cancel = true;
            MainWindow.OpenInBrowser(e.Uri);
        };
        CoreWebView2.NewWindowRequested += (sender, e) =>
        {
            e.Handled = true;
            MainWindow.OpenInBrowser(e.Uri);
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
                case CoreWebView2ProcessFailedKind.RenderProcessExited:
                    Failed?.Invoke();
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
}
