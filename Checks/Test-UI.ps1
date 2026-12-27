#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Exe,
    [string]$Work = [IO.Path]::GetTempPath()
)
$ErrorActionPreference = 'Stop'
if (!$Exe) { $Exe = Join-Path $PSScriptRoot '..\build\ClickNSearch.exe' }
if (![Environment]::Is64BitProcess -or !$env:WINDIR) {
    throw 'Use a 64-bit PowerShell session on Windows.'
}
$binary = (Resolve-Path -LiteralPath $Exe).ProviderPath
$workPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Work)
$id = 'ClickNSearchQA' + [Guid]::NewGuid().ToString('N')
$sandbox = Join-Path $workPath $id
if (Test-Path -LiteralPath $sandbox) { throw 'Output folder already exists.' }
[void][IO.Directory]::CreateDirectory($sandbox)
$shell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$test = Join-Path $PSScriptRoot 'Render.ps1'
$cmd = '"{0}" -NoProfile -NonInteractive -STA -File "{1}" -Exe "{2}" -Sandbox "{3}" -Desktop "{4}"' -f $shell,$test,$binary,$sandbox,$id
if (!('SearchTestDesktop' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'PrivateDesktop.cs') }
Write-Output "UI artifacts in $sandbox"
$code = [SearchTestDesktop]::Run($id,$shell,$cmd,$sandbox)
$log = Join-Path $sandbox 'results.log'
if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }
if ($code -ne 0 -or !(Test-Path -LiteralPath $log) -or
    (Get-Content -LiteralPath $log -Tail 1) -ne 'PASS UI') {
    throw "UI checks did not complete successfully (exit $code)."
}
