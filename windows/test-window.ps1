# Clicks through the installer's window against a local server, and saves pictures of it.
# For a throwaway machine: it installs and uninstalls the widget.
param([Parameter(Mandatory)][string]$Shots)
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true') { throw 'This test installs and removes the widget; run it on a throwaway machine.' }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
$null = New-Item -ItemType Directory -Force -Path $Shots
$Shots = (Resolve-Path $Shots).Path
$temp = Join-Path ([IO.Path]::GetTempPath()) "t3-window-test-$(Get-Random)"
$target = Join-Path $temp 'T3 Usage Monitor Widget'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\T3CodeTest'
$null = New-Item -ItemType Directory -Force -Path "$temp\site", "$temp\web"
$null = New-Item $key -Force
Set-ItemProperty $key DisplayName 'T3 Code 1.2.3'
Set-ItemProperty $key DisplayVersion '1.2.3'

Set-Content "$temp\web\index.html" window
Compress-Archive "$temp\web\*" "$temp\site\frontend.zip"
$null = New-Item -ItemType Directory "$temp\card\files"
Copy-Item "$temp\web\index.html" "$temp\card\files"
Set-Content "$temp\card\files.txt" ((Get-FileHash "$temp\web\index.html").Hash.ToLower() + '  index.html')
& "$env:SystemRoot\System32\tar.exe" -cJf "$temp\site\card.tar.xz" -C "$temp\card" files.txt files
Set-Content "$temp\site\card.tar.xz.sha256" (Get-FileHash "$temp\site\card.tar.xz").Hash.ToLower()
$server = Start-ThreadJob {
  $listener = [Net.HttpListener]::new()
  $listener.Prefixes.Add('http://127.0.0.1:8766/')
  $listener.Start()
  while ($true) {
    $context = $listener.GetContext()
    if ($context.Request.Url.LocalPath -eq '/stop') { $context.Response.Close(); return }
    $file = Join-Path "$using:temp\site" ([IO.Path]::GetFileName($context.Request.Url.LocalPath))
    if (Test-Path -LiteralPath $file -PathType Leaf) { $context.Response.OutputStream.Write([IO.File]::ReadAllBytes($file)) }
    else { $context.Response.StatusCode = 404 }
    $context.Response.Close()
  }
}

function Wait-For([string]$What, [scriptblock]$Check) {
  for ($i = 0; $i -lt 60; $i++) { $result = & $Check; if ($result) { "ok   $What" | Out-Host; return $result }; Start-Sleep -Milliseconds 500 }
  throw "FAIL $What"
}
function Find-Element($Window, [string]$Id) {
  $Window.FindFirst('Descendants', [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::AutomationIdProperty, $Id))
}
function Open-Window([string]$Exe, [string[]]$Arguments) {
  $process = Start-Process $Exe -ArgumentList $Arguments -PassThru
  $null = Wait-For 'opens its window' { $process.Refresh(); $process.MainWindowHandle -ne 0 }
  Start-Sleep 1
  $process, [Windows.Automation.AutomationElement]::FromHandle($process.MainWindowHandle)
}
function Invoke-Button($Window, [string]$Id) {
  (Find-Element $Window $Id).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
}
function Save-Picture($Window, [string]$Name) {
  Start-Sleep 1
  $r = $Window.Current.BoundingRectangle
  $image = [Drawing.Bitmap]::new([int]$r.Width, [int]$r.Height)
  [Drawing.Graphics]::FromImage($image).CopyFromScreen([int]$r.X, [int]$r.Y, 0, 0, $image.Size)
  $image.Save("$Shots\$Name.png")
}

try {
  & "$PSScriptRoot\build.ps1" -Downloads 'http://127.0.0.1:8766' -Out "$temp\out"
  $setup, $window = Open-Window "$temp\out\T3-Usage-Monitor-Widget-Setup.exe" "`"--folder=$target`""
  Save-Picture $window 'install'
  Invoke-Button $window 'Action'
  $null = Wait-For 'says it is done' { (Find-Element $window 'Status').Current.Name -like 'Done!*' }
  $null = Wait-For 'has copied the path' { (Get-Clipboard) -eq "$target\frontend" }
  if ((Get-Content "$target\frontend\index.html") -ne 'window') { throw 'FAIL has the files' }
  Save-Picture $window 'done'
  Invoke-Button $window 'Cancel'
  $null = Wait-For 'closes' { $setup.HasExited }

  $uninstall, $window = Open-Window "$target\T3 Usage Monitor Widget.exe" '--uninstall'
  Save-Picture $window 'uninstall'
  Invoke-Button $window 'Action'
  $null = Wait-For 'says it is uninstalled' { (Find-Element $window 'Status').Current.Name -like '*was uninstalled*' }
  Invoke-Button $window 'Action'
  $null = Wait-For 'closes again' { $uninstall.HasExited }
  $null = Wait-For 'removes the folder' { -not (Test-Path $target) }
} catch {
  if ($window) {
    try { "The window says: $((Find-Element $window 'Status').Current.Name)" | Out-Host; Save-Picture $window 'failed' } catch { "No window: $_" | Out-Host }
  }
  throw
} finally {
  $null = Invoke-WebRequest http://127.0.0.1:8766/stop -TimeoutSec 5
  Remove-Item $key -Force -ErrorAction Ignore
  Remove-Item $temp -Recurse -Force -ErrorAction Ignore
}
