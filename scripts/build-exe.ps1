# Builds the Windows desktop version, dist\ShatterCity.exe: one file of about 2 MB that opens the game in a window.
# Run it through "npm run build:exe" (which first makes dist\shatter-city.html).
# Needs nothing beyond Windows 10/11 itself: it compiles exe\Program.cs with the C# compiler that ships with the
# .NET Framework, and downloads the WebView2 SDK from NuGet once (cached in node_modules\.cache).
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$version = (Get-Content (Join-Path $root 'package.json') -Raw -Encoding UTF8 | ConvertFrom-Json).version
$html = Join-Path $root 'dist\shatter-city.html'
if (-not (Test-Path $html)) { throw 'dist\shatter-city.html is missing: run "npm run build" first' }

$sdk = '1.0.4370.26'
$cache = Join-Path $root "node_modules\.cache\webview2-$sdk"
$lib = Join-Path $cache 'lib\net462'
if (-not (Test-Path (Join-Path $lib 'Microsoft.Web.WebView2.Core.dll'))) {
  Write-Host "downloading WebView2 SDK $sdk from NuGet"
  New-Item -ItemType Directory -Force $cache | Out-Null
  $pkg = Join-Path $cache 'webview2.zip'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Invoke-WebRequest -UseBasicParsing -Uri "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$sdk/microsoft.web.webview2.$sdk.nupkg" -OutFile $pkg
  Expand-Archive -Path $pkg -DestinationPath $cache -Force
}
$loader = Join-Path $cache 'runtimes\win-x64\native\WebView2Loader.dll'

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "C# compiler not found at $csc (.NET Framework 4.x)" }

# version stamp from package.json; the exe's file properties show it
$parts = @($version.Split('.') | ForEach-Object { [int]$_ }) + @(0, 0, 0)
$v4 = '{0}.{1}.{2}.0' -f $parts[0], $parts[1], $parts[2]
$utf8 = New-Object Text.UTF8Encoding($true)
$versionCs = Join-Path $cache 'Version.cs'
[IO.File]::WriteAllText($versionCs, @"
using System.Reflection;
[assembly: AssemblyVersion("$v4")]
[assembly: AssemblyFileVersion("$v4")]
[assembly: AssemblyInformationalVersion("$version")]
"@, $utf8)

# everything goes through a response file, so paths with spaces or non-ASCII characters survive
$out = Join-Path $root 'dist\ShatterCity.exe'
$q = { param($p) '"' + $p + '"' }
$rsp = @(
  '/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/codepage:65001',
  ('/out:' + (& $q $out)),
  ('/win32icon:' + (& $q (Join-Path $root 'exe\icon.ico'))),
  ('/win32manifest:' + (& $q (Join-Path $root 'exe\app.manifest'))),
  ('/reference:' + (& $q (Join-Path $lib 'Microsoft.Web.WebView2.Core.dll'))),
  ('/reference:' + (& $q (Join-Path $lib 'Microsoft.Web.WebView2.WinForms.dll'))),
  '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll',
  ('/resource:' + (& $q (Join-Path $lib 'Microsoft.Web.WebView2.Core.dll')) + ',Microsoft.Web.WebView2.Core.dll'),
  ('/resource:' + (& $q (Join-Path $lib 'Microsoft.Web.WebView2.WinForms.dll')) + ',Microsoft.Web.WebView2.WinForms.dll'),
  ('/resource:' + (& $q $loader) + ',WebView2Loader.dll'),
  ('/resource:' + (& $q $html) + ',shatter-city.html'),
  ('/resource:' + (& $q (Join-Path $root 'exe\icon.ico')) + ',icon.ico'),
  (& $q (Join-Path $root 'exe\Program.cs')),
  (& $q $versionCs)
)
$rspFile = Join-Path $cache 'build.rsp'
[IO.File]::WriteAllLines($rspFile, $rsp, $utf8)
& $csc "@$rspFile"
if ($LASTEXITCODE -ne 0) { throw "csc failed with exit code $LASTEXITCODE" }
Write-Host ('dist\ShatterCity.exe  {0:N0} KB  (v{1})' -f ((Get-Item $out).Length / 1KB), $version)
