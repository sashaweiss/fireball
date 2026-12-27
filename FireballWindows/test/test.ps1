# Runs the app like a player would, and takes screenshots. Every check runs even
# if others fail.
param([Parameter(Mandatory)] [string] $App, [Parameter(Mandatory)] [string] $Shots)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
New-Item -ItemType Directory $Shots -Force | Out-Null
$exe = (Resolve-Path "$App\Fireball.exe").Path
$example = (Resolve-Path "$PSScriptRoot\..\..\examples\fighter.json").Path
$driver = "$PSScriptRoot\page.mjs"
$debugPort = 9222
$failed = @()

function Shot($name) {
  $area = [Windows.Forms.SystemInformation]::VirtualScreen
  $image = New-Object Drawing.Bitmap $area.Width, $area.Height
  $graphics = [Drawing.Graphics]::FromImage($image)
  $graphics.CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size)
  $image.Save("$Shots\$name.png")
  $graphics.Dispose(); $image.Dispose()
}
function Page { node $driver $debugPort @args; if ($LASTEXITCODE) { throw "page $args failed" } }
function Servers { @(Get-Process fireball -ErrorAction Ignore | Where-Object Path -Like "*\runtime\fireball.exe") }
function Apps { @(Get-Process Fireball -ErrorAction Ignore | Where-Object Path -EQ $exe) }
# `Start-Process` could stop to ask about running a downloaded file.
function Start-App { [Diagnostics.Process]::Start($exe) }
function Close-App($process) {
  $process.Refresh()
  if (-not $process.CloseMainWindow()) { throw "The app has no window to close" }
}
function Wait-For($what, $check, $seconds = 30) {
  $end = (Get-Date).AddSeconds($seconds)
  while (-not (& $check)) {
    if ((Get-Date) -gt $end) { throw "Timed out waiting for: $what" }
    Start-Sleep -Milliseconds 200
  }
}
function Clean-Up {
  Remove-Item Env:WEBVIEW2_BROWSER_EXECUTABLE_FOLDER -ErrorAction Ignore
  Apps | Stop-Process -Force -ErrorAction Ignore
  Servers | Stop-Process -Force -ErrorAction Ignore
  Stop-Process -Name msedgewebview2, msedge, chrome -Force -ErrorAction Ignore
  Start-Sleep 1
}
function Check($name, $body) {
  Write-Host "::group::$name"
  $clock = [Diagnostics.Stopwatch]::StartNew()
  try { & $body; $result = "passed" }
  catch {
    $result = "FAILED: $_"
    $script:failed += $name
    try { Shot "failed $name" } catch { Write-Host "no screenshot: $_" }
  }
  try { Clean-Up } catch { Write-Host "cleaning up: $_" }
  Write-Host "::endgroup::"
  Write-Host ("{0} ({1:n1} s): {2}" -f $name, $clock.Elapsed.TotalSeconds, $result)
}

# As if they came from a downloaded zip.
Get-ChildItem $App -Recurse -File | ForEach-Object {
  Set-Content -Path $_.FullName -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3"
}
$env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = "--remote-debugging-port=$debugPort"

Check "shows the site" {
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $window = Start-App
  Page ready
  Write-Host "Ready after $($clock.Elapsed.TotalSeconds) s"
  Start-Sleep 1; Shot "1 characters"
  Page import $example
  Page sheet
  Start-Sleep 1; Shot "2 sheet"
  $window.Refresh(); Write-Host "Window title: $($window.MainWindowTitle)"
  if ($window.MainWindowTitle -notmatch "Brunna") { throw "The window's title is $($window.MainWindowTitle)" }
  $loaded = (Servers)[0].Modules.FileName | Where-Object { $_ -match "\\(vcruntime|msvcp)140[^\\]*$" }
  $loaded
  if ($loaded -notmatch "\\runtime\\") { throw "The server didn't use its own Visual C++ DLLs" }
  Close-App $window
  Wait-For "the app and server to stop" { -not (Apps) -and -not (Servers) }
}

Check "exports" {
  $window = Start-App
  Page export
  Shot "3 export"
  Get-ChildItem "$HOME\Downloads" | Format-Table Name, Length
  if (-not (Test-Path "$HOME\Downloads\Brunna Ironvow.json")) { throw "Nothing was downloaded" }
}

Check "opening it again shows the same window" {
  $window = Start-App
  Page ready
  $second = Start-App
  if (-not $second.WaitForExit(15000)) { throw "The second one is still running" }
  if ((Apps).Count -ne 1 -or (Servers).Count -ne 1) { throw "$((Apps).Count) apps, $((Servers).Count) servers" }
}

Check "asks about unsaved changes" {
  $window = Start-App
  Page edit
  foreach ($answer in "no", "yes") {
    $job = Start-Job { param($d, $p, $a) node $d $p leave $a } -ArgumentList $driver, $debugPort, $answer
    Start-Sleep 3
    Close-App $window
    Start-Sleep 1; Shot "4 leave $answer"
    Wait-Job $job -Timeout 50 | Out-Null
    Receive-Job $job
    Start-Sleep 2
    Write-Host "After answering ${answer}: $((Apps).Count) apps, $((Servers).Count) servers"
    if ($answer -eq "no" -and -not (Apps)) { throw "It closed anyway" }
  }
  Wait-For "the app and server to stop" { -not (Apps) -and -not (Servers) } 10
}

Check "opens other sites in the browser" {
  $window = Start-App
  Page open "https://example.com/"
  Shot "5 other site"
}

Check "stops the server if it crashes" {
  $window = Start-App
  Page ready
  Stop-Process $window -Force
  Wait-For "the server to stop" { -not (Servers) } 10
}

Check "leaves a server that was already running" {
  $server = [Diagnostics.Process]::Start("$(Split-Path $exe)\runtime\fireball.exe", "start")
  Start-Sleep 3
  $window = Start-App
  Page ready
  Close-App $window
  Wait-For "the app to stop" { -not (Apps) }
  if ($server.HasExited) { throw "It stopped the server" }
}

Check "offers the browser without WebView2" {
  $env:WEBVIEW2_BROWSER_EXECUTABLE_FOLDER = "C:\missing"
  $window = Start-App
  Wait-For "the server" { Servers }
  Start-Sleep 5; Shot "6 no WebView2, with the browser"
  if (Get-Process msedgewebview2 -ErrorAction Ignore) { throw "WebView2 started anyway" }
  Stop-Process -Name msedge, chrome -Force -ErrorAction Ignore
  Start-Sleep 1; Shot "6 no WebView2"
  Close-App $window
  Wait-For "the app and server to stop" { -not (Apps) -and -not (Servers) }
}

Check "says so if the server can't start" {
  $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 4634)
  $listener.Start()
  try {
    $window = Start-App
    Start-Sleep 12; Shot "7 no server"
    if (Servers) { throw "The server is still running" }
    Close-App $window
    Wait-For "the app to stop" { -not (Apps) }
  } finally { $listener.Stop() }
}

foreach ($log in "fireball.log", "window.log") {
  Write-Host "${log}:"
  Get-Content "$env:APPDATA\fireball\$log" -ErrorAction Ignore | Select-Object -Last 30
}
if ($failed) { throw "Failed: $($failed -join ', ')" }
