# Builds Fireball.exe, which runs the server and opens the site in the browser,
# and adds it to `Output`.
# The server that it runs goes in the runtime folder there.
param(
  [Parameter(Mandatory)] [string] $Output,
  [Parameter(Mandatory)] [string] $Version
)
$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true

$work = Join-Path ([IO.Path]::GetTempPath()) "fireball-windows"
Remove-Item $work -Recurse -Force -ErrorAction Ignore
New-Item -ItemType Directory $work, "$Output\runtime" -Force | Out-Null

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
  "-out:$Output\Fireball.exe" ($references | ForEach-Object { "-r:$_" }) `
  "$PSScriptRoot\*.cs" "$work\Version.cs"

