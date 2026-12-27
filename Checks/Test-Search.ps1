#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Exe,
    [string]$Work = [IO.Path]::GetTempPath()
)
$ErrorActionPreference = 'Stop'
if (!$Exe) { $Exe = Join-Path $PSScriptRoot '..\build\ClickNSearch.exe' }
if ($PSVersionTable.PSEdition -ne 'Desktop' -or ![Environment]::Is64BitProcess) {
    throw 'Use 64-bit Windows PowerShell 5.1 (powershell.exe).'
}
Add-Type -AssemblyName WindowsBase,PresentationCore,PresentationFramework,System.Xaml
$binary = (Resolve-Path -LiteralPath $Exe).ProviderPath
$assembly = [Reflection.Assembly]::LoadFrom($binary)
$static = [Reflection.BindingFlags]'Static,NonPublic,Public'
$instance = [Reflection.BindingFlags]'Instance,NonPublic,Public'
$token = [Threading.CancellationToken]::None
$find = $assembly.GetType('Clicknwin.FindIndex',$true)
$query = $find.GetMethod('Search',$static)
$poll = $find.GetMethod('Poll',$instance)
$indexes = [Array]::CreateInstance($find,1)
$workPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Work)
$root = [IO.Path]::Combine($workPath,('Search sample '+[Guid]::NewGuid().ToString('N')))
$files = @(
    'Art\photo.pdf', 'Cart\wrong.pdf', 'Part\fake.pdf', 'Art\2026\nested.pdf',
    'Art\2027\nested2.pdf', 'Art\2027\nested2.PsD', 'Art\2027\foo.bar.docx',
    'Art\2027\file.name.txt', 'My Files\Annual Report.pdf', 'My Files\Annual Report - draft.pdf',
    'Images\архив.zip', '上海\文件.txt', 'List\😀.txt', 'List\workspace.2026', 'Documents\abc.txt'
)
$script:passed = 0

function Test-Query(
    [string]$Text, [int]$Count, [int]$Kind = 1, [string]$Name = '',
    [long]$Bytes = -1, [switch]$Live
) {
    # Poll the actual file watcher. Do not rely on fixed notification latency.
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($Live) { [void]$poll.Invoke($indexes[0],@($token)) }
        $report = $query.Invoke($null,@($indexes,$Text,$Kind,$token))
        $number = $report.GetType().GetField('Total',$instance).GetValue($report)
        $hits = $report.GetType().GetField('Results',$instance).GetValue($report)
        $names = @($hits | ForEach-Object { $_.GetType().GetField('Name',$instance).GetValue($_) })
        if ($number -eq $Count -and ($Name -eq '' -or $Name -cin $names) -and
            ($Bytes -lt 0 -or ($hits.Count -eq 1 -and $hits[0].GetType().GetField('Size',$instance).GetValue($hits[0]) -eq $Bytes))) {
            $script:passed++
            return
        }
        if (!$Live -or $timer.ElapsedMilliseconds -gt 5000) {
            throw "Query '$Text' expected $Count $Name ($Bytes bytes), got $number [$($names -join ', ')]"
        }
        Start-Sleep -Milliseconds 25
    } while ($true)
}

if (Test-Path -LiteralPath $root) { throw 'Fixture already exists.' }
[void][IO.Directory]::CreateDirectory($root)
try {
    foreach ($name in $files) {
        $path = Join-Path $root $name
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        [IO.File]::WriteAllText($path,'test')
    }
    $indexes[0] = $find.GetMethod('Open',$static).Invoke($null,@($root,$null,$token,$true,$false))
    if (!$find.GetProperty('Live',$instance).GetValue($indexes[0],$null)) { throw 'Folder notifications unavailable.' }
    Test-Query 'Art\photo' 1 1 'photo.pdf'
    Test-Query 'Art\wrong' 0
    Test-Query 'art\fake.pdf' 0
    Test-Query 'Art\*.pdf' 3
    Test-Query 'art\20??\*.pdf' 2
    Test-Query ('"'+$root+'\Art\2027\*.pdf"') 1 1 'nested2.pdf'
    Test-Query ($root+'\My Files\Annual Report.pdf') 1 1 'Annual Report.pdf'
    Test-Query ($root+'\My Files\*.pdf !draft') 1 1 'Annual Report.pdf'
    Test-Query ($root+'\Art\2027\ ext:pdf;docx') 2
    Test-Query 'ext:pdf;docx !draft !*.bar.docx' 6
    Test-Query 'ext:.PDF' 7
    Test-Query '*.p?f' 7
    Test-Query '*nest*2*.p??' 2
    Test-Query 'АрХИв' 1 1 'архив.zip'
    Test-Query '上海/文' 1 1 '文件.txt'
    Test-Query '😀' 1 1 '😀.txt'
    Test-Query '*.BAR.DOCX' 1
    Test-Query '"Annual Report" !draft' 1
    Test-Query '2027' 1 2
    Test-Query 'no-such' 0
    Test-Query '*.pdf' 0 2
    Test-Query '' 0
    Test-Query '*' $files.Count
    Test-Query 'Art\*' 6
    Test-Query 'Art\2027\' 4
    Test-Query 'ext:docx !Art\2027\' 0
    $cancel = [Threading.CancellationTokenSource]::new()
    try {
        $cancel.Cancel()
        try {
            [void]$query.Invoke($null,@($indexes,'*.txt',1,$cancel.Token))
            throw 'Query ignored cancellation.'
        } catch {
            if ($_.Exception.GetBaseException() -isnot [OperationCanceledException]) { throw }
            $script:passed++
        }
    } finally { $cancel.Dispose() }

    $original = Join-Path $root 'live change.txt'
    $renamed = Join-Path $root 'Documents\updated.txt'
    [IO.File]::WriteAllText($original,'test')
    Test-Query 'live change' 1 -Live -Bytes 4
    [IO.File]::AppendAllText($original,' larger')
    Test-Query 'live change' 1 -Live -Bytes 11
    [IO.File]::Move($original,$renamed)
    Test-Query 'Documents\updated.txt' 1 -Live -Bytes 11
    Test-Query 'live change' 0 -Live
    [IO.File]::Delete($renamed)
    Test-Query 'updated.txt' 0 -Live
    $project = Join-Path $root 'Project'
    $archive = Join-Path $root 'Archive'
    [void][IO.Directory]::CreateDirectory((Join-Path $project 'Parts'))
    [IO.File]::WriteAllText((Join-Path $project 'Parts\Notes.txt'),'notes')
    Test-Query 'Project\Parts\Notes' 1 -Live -Bytes 5
    [IO.Directory]::Move($project,$archive)
    Test-Query 'Archive\Parts\Notes' 1 -Live -Bytes 5
    Test-Query 'Project\Parts\Notes' 0 -Live
    [IO.File]::Delete((Join-Path $archive 'Parts\Notes.txt'))
    [IO.Directory]::Delete((Join-Path $archive 'Parts'))
    [IO.Directory]::Delete($archive)
    Test-Query 'Notes.txt' 0 -Live
    Test-Query '*' $files.Count
    Write-Output "PASS $script:passed search, cancellation and live-update assertions"
} finally {
    if ($indexes[0]) { $indexes[0].Dispose() }
    # Only remove files made by this run and directories that are now empty.
    $owned = $files + @('live change.txt','Documents\updated.txt','Project\Parts\Notes.txt','Archive\Parts\Notes.txt')
    foreach ($name in $owned) {
        $path = Join-Path $root $name
        if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
    }
    foreach ($name in 'Art\2026','Art\2027','Art','Cart','Part','My Files','Images','上海','List',
                      'Documents','Archive\Parts','Archive','Project\Parts','Project') {
        $path = Join-Path $root $name
        if ([IO.Directory]::Exists($path)) { [IO.Directory]::Delete($path) }
    }
    [IO.Directory]::Delete($root)
}

Add-Type -Path (Join-Path $PSScriptRoot 'EngineTests.cs')
[EngineTests]::Run($binary)
& (Join-Path $PSScriptRoot 'SearchEdges.ps1') -Exe $binary -Work $workPath
