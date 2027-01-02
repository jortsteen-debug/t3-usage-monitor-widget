# Compiles the Windows installer: build.ps1 -Downloads <release download URL> -Out <folder>
param([Parameter(Mandatory)][string]$Downloads, [Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$build = Join-Path $PSScriptRoot '../.build/windows'
$null = New-Item -ItemType Directory -Force -Path $build, $Out
$source = Join-Path $build 'Setup.cs'
$code = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Setup.cs') -Raw).Replace('@@DOWNLOADS@@', $Downloads)
[IO.File]::WriteAllText($source, $code, [Text.UTF8Encoding]::new($true))
$exe = Join-Path (Resolve-Path $Out) 'T3-Usage-Monitor-Widget-Setup.exe'
$references = 'System', 'System.Core', 'System.Drawing', 'System.Windows.Forms', 'System.Web.Extensions', 'System.IO.Compression', 'System.IO.Compression.FileSystem' | ForEach-Object { "/r:$_.dll" }
$references += 'PresentationFramework', 'PresentationCore', 'WindowsBase', 'System.Xaml' | ForEach-Object { "/r:$_.dll" }
$framework = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319"
& "$framework\csc.exe" /nologo "/lib:$framework\WPF" "/resource:$(Join-Path $PSScriptRoot 'Window.xaml'),Window.xaml" /target:winexe /optimize+ "/win32icon:$(Join-Path $PSScriptRoot 'icon.ico')" "/out:$exe" @references $source
if ($LASTEXITCODE -ne 0) { throw 'Compiling failed.' }
"$exe ($([math]::Round((Get-Item $exe).Length / 1KB)) KB)"
