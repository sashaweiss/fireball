# Builds Fireball.exe, which shows the site in a window, and puts it in `Output`
# with the server that it runs. `Server` is a folder with fireball.exe and its
# runtime folder.
param(
  [Parameter(Mandatory)] [string] $Server,
  [Parameter(Mandatory)] [string] $Output,
  [Parameter(Mandatory)] [string] $Version
)
$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true

$webViewVersion = "1.0.4443.33"
$webViewHash = "a570cb0767db31c525040c4f889aa32cedbd71ff92d5fc2e0e98b85f9530d44b"
$work = Join-Path ([IO.Path]::GetTempPath()) "fireball-windows"
Remove-Item $work, $Output -Recurse -Force -ErrorAction Ignore
New-Item -ItemType Directory $work, "$Output\runtime" | Out-Null

$package = "$work\webview2.zip"
curl.exe -sSfL --retry 3 -o $package `
  "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$webViewVersion/microsoft.web.webview2.$webViewVersion.nupkg"
if ((Get-FileHash $package -Algorithm SHA256).Hash -ne $webViewHash) {
  throw "The WebView2 package doesn't match its checksum"
}
Expand-Archive $package "$work\webview2"
$webView = "$work\webview2\lib\net462\Microsoft.Web.WebView2.Core.dll",
  "$work\webview2\lib\net462\Microsoft.Web.WebView2.WinForms.dll"

@"
[assembly: System.Reflection.AssemblyTitle("Fireball")]
[assembly: System.Reflection.AssemblyProduct("Fireball")]
[assembly: System.Reflection.AssemblyVersion("$Version")]
[assembly: System.Reflection.AssemblyFileVersion("$Version")]
"@ | Set-Content "$work\Version.cs"

$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" `
  -latest -products * -property installationPath
$framework = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$references = "mscorlib", "System", "System.Core", "System.Drawing", "System.Windows.Forms",
  "System.Net.Http", "System.Runtime", "Microsoft.VisualBasic" | ForEach-Object { "$framework\$_.dll" }
& "$vs\MSBuild\Current\Bin\Roslyn\csc.exe" -nologo -noconfig -nostdlib -target:winexe `
  -platform:x64 -optimize -warnaserror `
  "-win32icon:$PSScriptRoot\Fireball.ico" "-win32manifest:$PSScriptRoot\app.manifest" `
  "-out:$Output\Fireball.exe" ($references + $webView | ForEach-Object { "-r:$_" }) `
  "$PSScriptRoot\*.cs" "$work\Version.cs"

Copy-Item $webView "$Output\runtime"
Copy-Item "$work\webview2\runtimes\win-x64\native\WebView2Loader.dll" "$Output\runtime"
# Its license asks for this.
Copy-Item "$work\webview2\LICENSE.txt" "$Output\runtime\WebView2 license.txt"
Copy-Item "$Server\fireball.exe", "$Server\runtime\*" "$Output\runtime"
