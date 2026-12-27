#requires -Version 5.1
[CmdletBinding()]
param([string]$Destination)

$ErrorActionPreference = 'Stop'
if (!$Destination) { $Destination = Join-Path $PSScriptRoot 'build' }
if (-not [Environment]::Is64BitProcess -or -not $env:WINDIR) {
    throw 'Build from a 64-bit PowerShell session on Windows.'
}
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$compiler = Join-Path $framework 'csc.exe'
$source = Join-Path $PSScriptRoot 'Source'
$shared = Join-Path $source 'Shared'
$manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $source 'Sources.psd1')
$directory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
[void][IO.Directory]::CreateDirectory($directory)
$output = Join-Path $directory 'ClickNSearch.exe'

$options = @(
    '/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/warn:4', '/codepage:65001',
    "/out:$output", "/win32manifest:$source\app.manifest", "/win32icon:$shared\Search.ico",
    "/resource:$shared\messages.json,messages.json", "/resource:$shared\europe.json,europe.json",
    "/resource:$shared\Theme.xaml,theme.xaml"
)
foreach ($lib in @(
    'System.Runtime', 'System.Runtime.InteropServices.WindowsRuntime', 'Microsoft.CSharp',
    'System', 'System.Core', 'System.Xaml', 'System.Xml', 'System.Web.Extensions',
    'System.Drawing', 'System.Windows.Forms', 'WPF\WindowsBase', 'WPF\PresentationFramework',
    'WPF\PresentationCore', 'WPF\UIAutomationTypes'
)) {
    $options += "/reference:$framework\$lib.dll"
}
foreach ($api in 'Foundation','UI') {
    $options += "/reference:$env:WINDIR\System32\WinMetadata\Windows.$api.winmd"
}
foreach ($name in $manifest.Local) { $options += Join-Path $source "$name.cs" }
foreach ($name in $manifest.Shared) { $options += Join-Path $shared "$name.cs" }
& $compiler @options
if ($LASTEXITCODE -ne 0) { throw 'ClickNSearch.exe failed to build.' }
Get-Item -LiteralPath $output
