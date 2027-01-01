# Tests install, update, damaged download, missing build and uninstall against a local server.
$ErrorActionPreference = 'Stop'
$uninstall = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
if (Test-Path "$uninstall\T3UsageMonitorWidget") { throw 'The widget is installed here; this test would remove it.' }
$temp = Join-Path ([IO.Path]::GetTempPath()) "t3-widget-test-$(Get-Random)"
$target = Join-Path $temp 'Test map & meer'
$site = Join-Path $temp 'site'
$null = New-Item -ItemType Directory -Force -Path $site
$auto = $env:CI -eq 'true'   # only a throwaway machine gets the scheduled task

function Publish-Card([string]$Name) {
  Remove-Item "$temp\web", "$site\*" -Recurse -Force -ErrorAction Ignore
  $null = New-Item -ItemType Directory -Force -Path "$temp\web\assets"
  Set-Content "$temp\web\index.html" $Name
  Set-Content "$temp\web\assets\$Name.js" $Name
  Compress-Archive "$temp\web\*" "$site\frontend.zip"
  Set-Content "$site\frontend.zip.sha256" (Get-FileHash "$site\frontend.zip").Hash.ToLower()
}
function Assert([string]$What, [bool]$Ok) { if (-not $Ok) { throw "FAIL $What" }; "ok   $What" }
function Invoke-Widget([string]$Exe, [string[]]$Arguments) { (Start-Process $Exe -ArgumentList $Arguments -Wait -PassThru).ExitCode }

$server = Start-ThreadJob {
  $listener = [Net.HttpListener]::new()
  $listener.Prefixes.Add('http://127.0.0.1:8765/')
  $listener.Start()
  while ($true) {
    $context = $listener.GetContext()
    if ($context.Request.Url.LocalPath -eq "/stop") { $context.Response.Close(); return }
    $file = Join-Path $using:site ([IO.Path]::GetFileName($context.Request.Url.LocalPath))
    if (Test-Path -LiteralPath $file -PathType Leaf) {
      $bytes = [IO.File]::ReadAllBytes($file)
      $context.Response.ContentLength64 = $bytes.Length
      $context.Response.OutputStream.Write($bytes)
    } else { $context.Response.StatusCode = 404 }
    $context.Response.Close()
  }
}
try {
  if ($auto) {
    $null = New-Item "$uninstall\T3CodeTest" -Force
    Set-ItemProperty "$uninstall\T3CodeTest" DisplayName 'T3 Code (Beta) 1.2.3'
    Set-ItemProperty "$uninstall\T3CodeTest" DisplayVersion '1.2.3'
  }
  & "$PSScriptRoot\build.ps1" -Downloads 'http://127.0.0.1:8765' -Out "$temp\out"
  $setup = "$temp\out\T3-Usage-Monitor-Widget-Setup.exe"
  $installed = "$target\T3 Usage Monitor Widget.exe"

  Publish-Card one
  $arguments = @('--silent', "`"--folder=$target`"")
  if (-not $auto) { $arguments += '--no-auto-update' }
  Assert 'installs' ((Invoke-Widget $setup $arguments) -eq 0)
  Assert 'has the files' (Test-Path "$target\frontend\assets\one.js")
  Assert 'is listed in Windows Settings' (Test-Path "$uninstall\T3UsageMonitorWidget")
  if ($auto) {
    Publish-Card task
    Start-ScheduledTask 'T3 Usage Monitor Widget update'
    for ($i = 0; $i -lt 30 -and (Get-Content "$target\frontend\index.html") -ne 'task'; $i++) { Start-Sleep 1 }
    Assert 'updates through the scheduled task' ((Get-Content "$target\frontend\index.html") -eq 'task')
  }
  Publish-Card two
  Assert 'updates' ((Invoke-Widget $installed '--update') -eq 0)
  Assert 'has the new page' ((Get-Content "$target\frontend\index.html") -eq 'two')
  Assert 'removes old files' (-not (Test-Path "$target\frontend\assets\one.js"))
  Set-Content "$site\frontend.zip.sha256" '0000'
  Assert 'refuses a damaged download' ((Invoke-Widget $installed '--update') -eq 1)
  Assert 'keeps the working card' ((Get-Content "$target\frontend\index.html") -eq 'two')
  Remove-Item "$site\*"
  Assert 'waits for a missing build' ((Invoke-Widget $installed '--update') -eq 0)
  Assert 'leaves no temporary files' (-not (Test-Path "$target\.download"))
  Set-Content "$target\mine.txt" 'mine'
  Assert 'uninstalls' ((Invoke-Widget $installed @('--uninstall', '--silent')) -eq 0)
  for ($i = 0; $i -lt 20 -and (Test-Path $installed); $i++) { Start-Sleep 1 }
  Assert 'leaves other files alone' (((Get-ChildItem $target -Force).Name -join ',') -eq 'mine.txt')
  Assert 'is gone from Windows Settings' (-not (Test-Path "$uninstall\T3UsageMonitorWidget"))
} finally {
  # A waiting listener ignores Stop-Job, so ask it to stop.
  $null = Invoke-WebRequest http://127.0.0.1:8765/stop -TimeoutSec 5
  if ($auto) { Remove-Item "$uninstall\T3CodeTest" -Force -ErrorAction Ignore }
  Remove-Item $temp -Recurse -Force -ErrorAction Ignore
}
