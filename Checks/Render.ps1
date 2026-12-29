#requires -Version 5.1
# Private child process. Start Checks\Test-UI.ps1 instead of this script.
param(
    [Parameter(Mandatory)][string]$Exe,
    [Parameter(Mandatory)][string]$Sandbox,
    [Parameter(Mandatory)][string]$Desktop
)
$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'PrivateDesktop.cs')
if (![SearchTestDesktop]::IsPrivate($Desktop) -or [IO.Path]::GetFileName($Sandbox) -cne $Desktop) {
    throw 'UI checks require their own private desktop and temporary directory.'
}
$log = Join-Path $Sandbox 'results.log'
function Write-Result([string]$Text) {
    [IO.File]::AppendAllText($log,$Text+[Environment]::NewLine,[Text.UTF8Encoding]::new($true))
}
function Wait-Frame {
    $frame = [Windows.Threading.DispatcherFrame]::new()
    $timer = [Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [TimeSpan]::FromMilliseconds(100)
    $timer.add_Tick({$frame.Continue=$false; $timer.Stop()}.GetNewClosure())
    $timer.Start()
    [Windows.Threading.Dispatcher]::PushFrame($frame)
}
function Wait-Search {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        Wait-Frame
        if ($watch.ElapsedMilliseconds -gt 10000) { throw 'Search did not finish in time.' }
    } while ($viewType.GetField('building',$instance).GetValue($view) -or
             $viewType.GetField('searching',$instance).GetValue($view))
}
function Save-View($Visual,[string]$File) {
    # RTL mirroring is applied by the parent Window. Render that root so
    # the composed glyphs are captured in their real on-screen direction.
    if ($Visual -is [Windows.Controls.UserControl] -and $Visual.FlowDirection -eq 'RightToLeft') {
        $Visual = [Windows.Window]::GetWindow($Visual)
    }
    $Visual.UpdateLayout()
    $width = [int][Math]::Ceiling($Visual.ActualWidth*1.5)
    $height = [int][Math]::Ceiling($Visual.ActualHeight*1.5)
    if ($width -lt 3 -or $height -lt 3) { throw "Blank visual in $File" }
    $rt = [Windows.Media.Imaging.RenderTargetBitmap]::new($width,$height,144,144,[Windows.Media.PixelFormats]::Pbgra32)
    $rt.Render($Visual)
    $encoder = [Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rt))
    $stream = [IO.File]::Create((Join-Path $Sandbox $File))
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
}
function Find-Node($Root,[string]$Id) {
    if ($Root -isnot [Windows.DependencyObject]) { return }
    if ([Windows.Automation.AutomationProperties]::GetAutomationId($Root) -eq $Id) { return $Root }
    foreach ($child in [Windows.LogicalTreeHelper]::GetChildren($Root)) {
        $found = Find-Node $child $Id
        if ($found) { return $found }
    }
}
function Invoke-Click($Button) {
    if (!$Button -or !$Button.IsEnabled) { throw 'Missing or disabled button.' }
    $Button.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'NonPublic,Instance').Invoke($Button,$null)
}
function Send-TestKey([Windows.Input.Key]$Key) {
    # Route a WPF event to our test window only. No global input or clipboard.
    $source = [Windows.PresentationSource]::FromVisual($q)
    $e = [Windows.Input.KeyEventArgs]::new([Windows.Input.Keyboard]::PrimaryDevice,$source,[Environment]::TickCount,$Key)
    $e.RoutedEvent = [Windows.Input.Keyboard]::PreviewKeyDownEvent
    $q.RaiseEvent($e)
    if (!$e.Handled) { throw "Unhandled key $Key" }
}
function Test-Taskbar {
    $store = $link.GetNestedType('IPropertyStore',[Reflection.BindingFlags]'NonPublic')
    $arguments = [object[]]@([Windows.Interop.WindowInteropHelper]::new($window).Handle,$store.GUID,$null)
    $link.GetMethod('SHGetPropertyStoreForWindow',$static).Invoke($null,$arguments)
    $properties = $arguments[2]
    $pk = $link.GetNestedType('PropertyKey',[Reflection.BindingFlags]'NonPublic')
    $pv = $link.GetNestedType('Value',[Reflection.BindingFlags]'NonPublic')
    $expected = @{ 2 = '"'+$Exe+'" --find'; 3 = $Exe+',0'; 4 = $window.Title; 5 = 'ClicknWin.Tools.FileSearch' }
    try {
        foreach ($i in 2,3,4,5) {
            $key = [Activator]::CreateInstance($pk)
            $pk.GetField('Id',$instance).SetValue($key,[uint32]$i)
            $pk.GetField('Format',$instance).SetValue($key,[Guid]'9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3')
            $argsStore = [object[]]@($key,[Activator]::CreateInstance($pv))
            $store.GetMethod('GetValue').Invoke($properties,$argsStore)
            try {
                $text = [Runtime.InteropServices.Marshal]::PtrToStringUni($pv.GetField('Text',$instance).GetValue($argsStore[1]))
                if ($text -cne $expected[$i]) { throw "Incorrect taskbar property $i" }
            } finally { [void]$link.GetMethod('PropVariantClear',$static).Invoke($null,(,$argsStore[1])) }
        }
    } finally { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($properties) }
    $shortcuts = Join-Path $Sandbox 'Links'
    [void][IO.Directory]::CreateDirectory($shortcuts)
    $file = $link.GetMethod('Create',$static).Invoke($null,@([string]$shortcuts,[string]$Exe,[string]$storeDir))
    if ([IO.Path]::GetDirectoryName($file) -ne $shortcuts -or
        !$link.GetMethod('OurShortcut',$static).Invoke($null,@($file,'--find',$expected[5]))) {
        throw 'Incorrect temporary link.'
    }
    Write-Result 'PASS taskbar metadata and temporary shortcut'
}
function Test-Session {
    # Substitute a new channel on this assembly instance BEFORE creating any
    # Session. Never dispatch a request to an installed Search or ClickNWin.
    $session = $assembly.GetType('Clicknwin.FindLink+Session',$true)
    [Runtime.CompilerServices.RuntimeHelpers]::RunClassConstructor($session.TypeHandle)
    $channel = $session.GetField('Channel',$static)
    $privateName = 'Local\' + $Desktop
    $channel.SetValue($null,$privateName)
    if ($channel.GetValue($null) -cne $privateName) { throw 'Activation channel was not isolated.' }
    $ctor = $session.GetConstructors($instance)[0]
    $activate = [Action[bool]]{
        param($requestPin)
        if ($requestPin) { throw 'Unexpected pin request.' }
        $windowType.GetMethod('BringForward',$instance).Invoke($window,$null)
    }
    $hostSession = $ctor.Invoke([object[]]@($app,$false,$activate,$true))
    try {
        if (!$session.GetField('First',$instance).GetValue($hostSession)) { throw 'Expected a private host.' }
        $window.WindowState = 'Minimized'
        Wait-Frame
        $peer = $ctor.Invoke([object[]]@($app,$false,$null,$true))
        try {
            if ($session.GetField('First',$instance).GetValue($peer)) { throw 'Duplicate host.' }
            for ($n=0; $n -lt 20 -and $window.WindowState -ne 'Normal'; $n++) { Wait-Frame }
            if ($window.WindowState -ne 'Normal' -or $app.Windows.Count -ne 1) { throw 'Could not reactivate window.' }
        } finally { $peer.Dispose() }
    } finally { $hostSession.Dispose() }
    Write-Result 'PASS isolated reactivation without a second window'
}

try {
    Add-Type -AssemblyName WindowsBase,PresentationCore,PresentationFramework,System.Xaml,System.Windows.Forms,System.Drawing
    $assembly = [Reflection.Assembly]::LoadFrom($Exe)
    $static = [Reflection.BindingFlags]'Static,NonPublic,Public'
    $instance = [Reflection.BindingFlags]'Instance,NonPublic,Public,DeclaredOnly'
    $storeDir = Join-Path $Sandbox 'Preferences'
    [void][IO.Directory]::CreateDirectory($storeDir)
    $storeField = $assembly.GetType('Clicknwin.Platform').GetField('UserStore',$static)
    $storeField.SetValue($null,$storeDir)
    if ($storeField.GetValue($null) -cne $storeDir) { throw 'Preferences were not isolated.' }
    $app = [Windows.Application]::new()
    $app.ShutdownMode = 'OnExplicitShutdown'
    $skin = $assembly.GetType('Clicknwin.Skin',$true)
    $loc = $assembly.GetType('Clicknwin.L',$true)
    $link = $assembly.GetType('Clicknwin.FindLink',$true)
    $windowType = $assembly.GetType('Clicknwin.FindWindow',$true)
    $viewType = $assembly.GetType('Clicknwin.FindView',$true)
    $bytes = $assembly.GetManifestResourceStream('theme.xaml')
    try { $app.Resources.MergedDictionaries.Add([Windows.Markup.XamlReader]::Load($bytes)) } finally { $bytes.Dispose() }
    $test = Join-Path $Sandbox 'Studio'
    [void][IO.Directory]::CreateDirectory((Join-Path $test 'Design'))
    [void][IO.Directory]::CreateDirectory((Join-Path $test 'Briefs'))
    $files = [ordered]@{
        'Design\Identity guidelines.pdf' = 2818048
        'Briefs\Annual report.pdf' = 737280
        'Briefs\Campaign proposal.pdf' = 393216
        'Other.txt' = 1024
        'Long name for checking how very long labels and spaces fit in a narrow window.txt' = 20
    }
    foreach ($name in $files.Keys) {
        $stream = [IO.File]::Create((Join-Path $test $name))
        try { $stream.SetLength($files[$name]) } finally { $stream.Dispose() }
    }
    foreach ($lang in 'en','de','ru','fr','zh','es','rtl') {
        $dark = $lang -in 'ru','en','zh'
        $skin.GetField('Dark',$static).SetValue($null,$dark)
        [void]$skin.GetMethod('Paint',$static).Invoke($null,$null)
        [void]$loc.GetMethod('Select',$static).Invoke($null,@($lang))
        $ctor = $windowType.GetConstructors($instance) | Where-Object { $_.GetParameters().Length -eq 1 }
        $window = $ctor.Invoke([object[]]@(,$null))
        if ($lang -eq 'rtl') { $window.FlowDirection = 'RightToLeft' }
        if ($lang -in 'de','es','fr') { $window.Width=540; $window.Height=335 }
        if ($lang -in 'es','zh','rtl','de') {
            $window.WindowStartupLocation = 'Manual'
            $screen = [Windows.SystemParameters]::WorkArea
            $window.Left = if ($lang -in 'rtl','de') { $screen.Left+2 } else { $screen.Right-$window.Width-2 }
            $window.Top = if ($lang -in 'rtl','es') { $screen.Bottom-$window.Height-2 } else { $screen.Top+2 }
        }
        $app.MainWindow = $window
        $view = $window.Content
        # Never enumerate installed apps or fixed drives in a test.
        $viewType.GetField('folder',$instance).SetValue($view,$test)
        $viewType.GetField('loadingApps',$instance).SetValue($view,$true)
        [Threading.SynchronizationContext]::SetSynchronizationContext([Windows.Threading.DispatcherSynchronizationContext]::new($window.Dispatcher))
        $window.Show()
        Wait-Search
        Save-View $view "$lang-empty.png"
        if (!$window.ShowInTaskbar -or !$window.Icon -or $window.Title -cne "Click’n’Search") { throw 'Missing branding.' }
        $more = Find-Node $view 'find-more'
        $q = Find-Node $view 'find-query'
        $results = Find-Node $view 'find-results'
        if ($q.MaxLength -lt 32767 -or $q.FlowDirection -ne 'LeftToRight') { throw 'Long or mirrored file query.' }
        if (!$more -or !(Find-Node $view 'find-shortcut') -or !(Find-Node $view 'find-pin')) { throw 'Missing shortcut actions.' }
        $q.Text = '*.pdf'
        Wait-Search
        if ($results.Items.Count -ne 3) { throw 'Expected 3 synthetic hits.' }
        Save-View $view "$lang-full.png"
        Invoke-Click $more
        Wait-Frame
        $menu = $more.ContextMenu
        if (!$menu.IsOpen) { throw 'Menu did not open.' }
        foreach ($action in 'find-desktop-action','find-pin-action','find-menu-open','find-menu-copy') {
            if (!($menu.Items | Where-Object { [Windows.Automation.AutomationProperties]::GetAutomationId($_) -eq $action })) {
                throw "Missing menu action $action"
            }
        }
        Save-View $menu "$lang-menu.png"
        $from = $menu.PointToScreen([Windows.Point]::new(0,0))
        $to = $menu.PointToScreen([Windows.Point]::new($menu.ActualWidth,$menu.ActualHeight))
        $bounds = [Windows.Forms.Screen]::FromPoint([Drawing.Point]::new([int]$from.X,[int]$from.Y)).WorkingArea
        if ([Math]::Min($from.X,$to.X) -lt $bounds.Left-1 -or [Math]::Max($from.X,$to.X) -gt $bounds.Right+1 -or
            [Math]::Min($from.Y,$to.Y) -lt $bounds.Top-1 -or [Math]::Max($from.Y,$to.Y) -gt $bounds.Bottom+1) {
            throw "Menu outside the screen in $lang"
        }
        $menu.IsOpen = $false
        Wait-Frame
        if ($lang -eq 'en') {
            Test-Taskbar
            Test-Session
            $pin = Find-Node $view 'find-pin'
            Invoke-Click $pin
            if (!$window.Topmost) { throw 'Keep on top did not activate.' }
            Invoke-Click $pin
            if ($window.Topmost) { throw 'Keep on top did not deactivate.' }
            $filters = Find-Node $view 'find-filters'
            Invoke-Click $filters
            Wait-Frame
            Wait-Frame
            if ((Find-Node $view 'find-kind-1').IsVisible -or $results.Items.Count -ne 3) {
                throw 'Compact mode lost the results or kept the toolbar visible.'
            }
            Save-View $view 'en-compact.png'
            Invoke-Click $filters
            Wait-Frame
            Wait-Frame
            if (!(Find-Node $view 'find-kind-1').IsVisible) { throw 'Filters did not return.' }
            Write-Result 'PASS compact mode, filters and keep on top'
            Send-TestKey Down
            if ($results.SelectedIndex -ne 1) { throw 'Down key did not move selection.' }
            Send-TestKey Up
            if ($results.SelectedIndex -ne 0) { throw 'Up key did not return to first result.' }
            $q.SelectionLength = 0
            $q.CaretIndex = $q.Text.Length
            $skin.GetField('Dark',$static).SetValue($null,$false)
            [void]$skin.GetMethod('Paint',$static).Invoke($null,$null)
            Wait-Frame
            Save-View $view 'en-light.png'
            Send-TestKey Escape
            if ($q.Text.Length -ne 0 -or !$window.IsVisible) { throw 'Escape did not clear the query.' }
            Invoke-Click (Find-Node $view 'find-kind-1')
            Wait-Search
            if (!(Find-Node $view 'find-example-pdf').IsVisible) { throw 'Missing file type examples.' }
            Invoke-Click (Find-Node $view 'find-example-pdf')
            Wait-Search
            if ($results.Items.Count -ne 3 -or $q.Text -ne '*.pdf') { throw 'PDF quick filter failed.' }
            Write-Result 'PASS arrows, Escape, theme switching and file type shortcut'
        }
        if ($lang -eq 'ru') {
            $apps = $viewType.GetField('programs',$instance).GetValue($view)
            $hitType = $assembly.GetType('Clicknwin.FindIndex+Hit',$true)
            foreach ($i in 1..8) {
                $hit = [Activator]::CreateInstance($hitType,$true)
                $hitType.GetField('Name',$instance).SetValue($hit,"Project Viewer $i")
                $hitType.GetField('Path',$instance).SetValue($hit,"SyntheticApp.$i")
                $hitType.GetField('Root',$instance).SetValue($hit,'')
                $hitType.GetField('App',$instance).SetValue($hit,$true)
                $hitType.GetField('Tried',$instance).SetValue($hit,$true)
                $apps.Add($hit)
            }
            # Use All for the query only. Keep the existing fixture index and never rescan here.
            $viewType.GetField('folder',$instance).SetValue($view,$null)
            $q.Text = 'project'
            Wait-Search
            if ($results.Items.Count -ne 8) { throw 'Missing app results.' }
            $q.Text = '"Project Viewer" !8'
            Wait-Search
            if ($results.Items.Count -ne 7) { throw 'App terms and exclusions.' }
            Invoke-Click (Find-Node $view 'find-kind-3')
            Wait-Search
            if ($results.Items.Count -ne 7) { throw 'App filter mismatch.' }
            Save-View $view 'applications.png'
            $viewType.GetField('folder',$instance).SetValue($view,$test)
            Invoke-Click (Find-Node $view 'find-kind-1')
            $q.Text='*.none'; $q.Text='*.txt'; $q.Text='*.pdf'
            Wait-Search
            if ($results.Items.Count -ne 3) { throw 'An old query overwrote new data.' }
            $q.Text = 'does-not-exist'
            Wait-Search
            if ($results.Items.Count -ne 0) { throw 'Stale results at empty set.' }
            Save-View $view 'nothing.png'
            Write-Result 'PASS synthetic apps, quotes, exclusions and rapid input'
        }
        $q.Text = '*.txt'
        Wait-Search
        if ($results.Items.Count -ne 2) { throw 'Missing text results.' }
        Save-View $view "$lang-long.png"
        $window.Close()
        Wait-Frame
        Write-Result "PASS $lang"
    }
    $app.Shutdown()
    Write-Result 'PASS UI'
} catch {
    Write-Result $_.Exception.ToString()
    Write-Result $_.ScriptStackTrace
    exit 2
}
