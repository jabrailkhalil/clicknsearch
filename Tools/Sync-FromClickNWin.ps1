#requires -Version 5.1
# Only for maintainers. Normal builds use the files already checked in.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Checkout,
    [switch]$Check
)
$ErrorActionPreference = 'Stop'
$parent = Join-Path (Resolve-Path -LiteralPath $Checkout).ProviderPath 'Source'
$source = Join-Path (Split-Path -Parent $PSScriptRoot) 'Source'
$dest = Join-Path $source 'Shared'
$manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $source 'Sources.psd1')
$utf8 = [Text.UTF8Encoding]::new($false)
$pending = [ordered]@{}
$literals = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)

function Read-SearchSource([string]$path) {
    [IO.File]::ReadAllText($path).TrimEnd().Replace([Environment]::NewLine, [string][char]10) + [char]10
}

# Pull the same working set regardless of the developer's checkout line endings.
foreach ($name in $manifest.Shared) {
    $pending["$name.cs"] = $utf8.GetBytes((Read-SearchSource (Join-Path $parent "$name.cs")))
}
$pending['Theme.xaml'] = $utf8.GetBytes((Read-SearchSource (Join-Path $parent 'Theme.xaml')))
$pending['Search.ico'] = [IO.File]::ReadAllBytes((Join-Path $parent 'Standalone\Search.ico'))
$pending['SearchEdges.ps1'] = $utf8.GetBytes((Read-SearchSource (Join-Path $parent 'Checks\SearchEdges.ps1')))

function Get-SearchDestination([string]$name) {
    if ($name -eq 'SearchEdges.ps1') { return (Join-Path (Split-Path -Parent $source) 'Checks\SearchEdges.ps1') }
    return (Join-Path $dest $name)
}

# Keep only translations referenced by Search. The first dictionary is keyed by
# Russian strings and supplies the English keys used in the second dictionary.
foreach ($name in ($manifest.Local + $manifest.Shared)) {
    $code = if ($pending.Contains("$name.cs")) {
        $utf8.GetString($pending["$name.cs"])
    } else { Read-SearchSource (Join-Path $source "$name.cs") }
    foreach ($literal in [regex]::Matches($code, '(?<!'')"((?:\\.|[^"\\\r\n])*)"')) {
        $value = $literal.Groups[1].Value.Trim()
        if ($value) {
            [void]$literals.Add($value)
            if ($value.Contains('\')) {
                try { [void]$literals.Add([regex]::Unescape($value).Trim()) } catch [ArgumentException] {}
            }
        }
    }
}
foreach ($name in 'messages','europe') {
    $lines = [Collections.Generic.List[string]]::new()
    foreach ($line in [IO.File]::ReadLines((Join-Path $parent "$name.json"))) {
        if ($line.Trim() -in '{', '}', '') { continue }
        if ($line -notmatch '^\s*"((?:\\.|[^"\\])+)"\s*:\s*(\[.*\]),?\s*$') {
            throw "Unexpected dictionary entry in $name.json. Review the sync script."
        }
        $key = [regex]::Unescape($Matches[1]).Trim()
        if ($literals.Contains($key)) {
            $values = ConvertFrom-Json -InputObject $Matches[2]
            if ($name -eq 'messages') { [void]$literals.Add($values[0].Trim()) }
            $lines.Add($line.TrimEnd().TrimEnd(','))
        }
    }
    if (!$lines.Count) { throw "No translations were matched in $name.json." }
    $lf = [string][char]10
    $pending["$name.json"] = $utf8.GetBytes("{$lf" + ($lines -join ",$lf") + "$lf}$lf")
}

$changes = foreach ($entry in $pending.GetEnumerator()) {
    $path = Get-SearchDestination $entry.Key
    if (![IO.File]::Exists($path) -or
        ![Linq.Enumerable]::SequenceEqual([IO.File]::ReadAllBytes($path), [byte[]]$entry.Value)) {
        $entry.Key
    }
}
if ($Check -and $changes) { throw "Shared files differ from checkout: $($changes -join ', ')" }
if ($changes) {
    [void][IO.Directory]::CreateDirectory($dest)
    foreach ($name in $changes) {
        [IO.File]::WriteAllBytes((Get-SearchDestination $name), $pending[$name])
        Write-Output "Updated $name"
    }
} else { Write-Output 'Shared files match the selected checkout.' }
