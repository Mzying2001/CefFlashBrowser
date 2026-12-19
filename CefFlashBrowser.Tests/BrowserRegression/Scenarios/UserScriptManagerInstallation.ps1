function Invoke-ManagerWithConfirmation($Context, $Window, [string]$Action, [hashtable]$Expected,
    [switch]$Update, [scriptblock]$Start = { $Model.SaveAsync() }, $CommandItem) {
    $model = $Window.DataContext
    $state = @{ Count = 0; Failure = $null }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(50)
    $handler = [EventHandler]({
        $dialog = @($Context.Application.Windows | Where-Object {
            $_ -is [CefFlashBrowser.Views.Dialogs.UserScriptInstallDialog] -or $_ -is [CefFlashBrowser.Views.Dialogs.JsConfirmDialog]
        }) | Select-Object -First 1
        if ($null -eq $dialog) { return }

        $state.Count++
        $timer.Stop()
        try {
            Assert-Regression ($dialog -is [CefFlashBrowser.Views.Dialogs.UserScriptInstallDialog] -and
                [object]::ReferenceEquals($dialog.Owner, $Window) -and $model.IsBusy) 'external installation opens a dedicated modal owned by the manager'
            foreach ($name in $Expected.Text.Keys) {
                $control = $dialog.FindName($name)
                $text = $Expected.Text[$name]
                Assert-Regression ($control.Text -ceq $text -and ($control.IsVisible -eq ![string]::IsNullOrWhiteSpace($text))) "installation dialog presents $name from the reviewed script"
                if ($control -is [Windows.Controls.TextBlock] -and $control.Parent -is [Windows.Controls.Grid]) {
                    $grid = $control.Parent
                    $row = [Windows.Controls.Grid]::GetRow($control)
                    $label = $grid.Children | Where-Object {
                        [Windows.Controls.Grid]::GetRow($_) -eq $row -and [Windows.Controls.Grid]::GetColumn($_) -eq 0
                    }
                    Assert-Regression ($label.Visibility -eq $control.Visibility -and
                        ($control.IsVisible -or $grid.RowDefinitions[$row].ActualHeight -eq 0)) "installation dialog hides the entire $name row when absent"
                }
            }

            $icon = $dialog.FindName('scriptIcon')
            $fallback = $icon.Template.FindName('fallbackIcon', $icon)
            Assert-Regression ($icon.FaviconUrl -eq $Expected.IconUrl) 'installation dialog resolves the reviewed icon URL'
            if ($Expected.IconReady) {
                Wait-Regression $Context {
                    $image = $icon.Template.FindName('favicon', $icon)
                    $null -ne $image.Source -and !$image.Source.IsDownloading -and !$fallback.IsVisible
                } 'declared icon loads in the installation dialog'
            } else {
                if ($Expected.IconUrl) {
                    Wait-Regression $Context { $icon.HasImageFailed } 'failed installation icon finishes loading'
                }
                Assert-Regression ($fallback.IsVisible -and (Get-ManagerIconText $icon).Text -eq $Expected.Initial) 'installation dialog shows the script name initial as the icon fallback'
            }

            $install = $dialog.FindName('installButton')
            $cancel = $dialog.FindName('cancelButton')
            $titleKey = if ($Update) { 'userScriptInstall_confirmUpdate' } else { 'userScriptManager_confirmInstall' }
            $buttonKey = if ($Update) { 'userScriptInstall_update' } else { 'userScriptInstall_install' }
            Assert-Regression ($dialog.Title -ceq $Context.LanguageService.GetString($titleKey) -and
                $install.Content -ceq $Context.LanguageService.GetString($buttonKey) -and
                $cancel.Content -ceq $Context.LanguageService.GetString('common_cancel')) 'installation dialog localizes the title and actions'
            if ($Expected.Scrolls) {
                $details = $dialog.FindName('scriptDetails')
                Assert-Regression ($details.ComputedVerticalScrollBarVisibility -eq [Windows.Visibility]::Visible -and
                    $details.ExtentWidth -le $details.ViewportWidth -and $install.IsVisible -and $cancel.IsVisible) 'long script details wrap and scroll above the action buttons'
                Assert-Regression ($dialog.Background.Color -eq $dialog.FindResource('RegionBrush').Color -and
                    $dialog.FindName('scriptDescription').Foreground.Color -eq $dialog.FindResource('PrimaryTextBrush').Color) 'installation dialog uses the active theme colors'
            }

            switch ($Action) {
                'Close' { $dialog.Close() }
                'Escape' {
                    Set-TabWindowForeground $Context $dialog
                    [RegressionKeyboard]::PressKey(0x1B)
                }
                'Enter' {
                    Set-TabWindowForeground $Context $dialog
                    Assert-Regression ($install.IsKeyboardFocused) 'installation action has initial keyboard focus'
                    [RegressionKeyboard]::PressKey(0x0D)
                }
                default {
                    $button = if ($Action -eq 'Install') { $install } else { $cancel }
                    $peer = New-Object Windows.Automation.Peers.ButtonAutomationPeer($button)
                    $peer.GetPattern([Windows.Automation.Peers.PatternInterface]::Invoke).Invoke()
                }
            }
            Wait-Regression $Context { !$dialog.IsVisible } "$Action dismisses the installation dialog"
        } catch {
            $state.Failure = $_
        } finally {
            if ($dialog.IsVisible) { $dialog.Close() }
        }
    }.GetNewClosure())
    $timer.add_Tick($handler)
    $timer.Start()
    try {
        if ($null -eq $CommandItem) {
            Complete-UserScriptTask $Context (& $Start) 'manager installation confirmation completes'
        } else {
            Invoke-BrowserCommand $CommandItem.Command $CommandItem.CommandParameter
            Wait-Regression $Context { !$model.IsBusy } 'manager update command completes'
        }
        if ($null -ne $state.Failure) { throw $state.Failure }
        Assert-Regression ($state.Count -eq 1) 'external installation opens exactly one confirmation'
    } finally {
        $timer.Stop()
        $timer.remove_Tick($handler)
    }
}

function Invoke-WebScriptNavigation($Context, $Window, [scriptblock]$Navigate, [string]$ExpectedOrigin,
    [string]$Action, [string]$ResultKey, [switch]$Update) {
    $state = @{ Reviews = 0; Results = 0; Failure = $null }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(25)
    $handler = [EventHandler]({
        $dialog = $Context.Application.Windows | Where-Object {
            $_.IsVisible -and ($_ -is [CefFlashBrowser.Views.Dialogs.UserScriptInstallDialog] -or
                $_ -is [CefFlashBrowser.Views.Dialogs.JsAlertDialog])
        } | Select-Object -First 1
        if ($null -eq $dialog) { return }

        try {
            Assert-Regression ([object]::ReferenceEquals($dialog.Owner, $Window)) 'web installation dialog belongs to the originating browser window'
            if ($dialog -is [CefFlashBrowser.Views.Dialogs.UserScriptInstallDialog]) {
                $state.Reviews++
                Assert-Regression ($Action -and $state.Reviews -eq 1) 'web navigation presents exactly one confirmation'
                $titleKey = if ($Update) { 'userScriptInstall_confirmUpdate' } else { 'userScriptManager_confirmInstall' }
                $buttonKey = if ($Update) { 'userScriptInstall_update' } else { 'userScriptInstall_install' }
                $install = $dialog.FindName('installButton')
                Assert-Regression ($dialog.Title -ceq $Context.LanguageService.GetString($titleKey) -and
                    $install.Content -ceq $Context.LanguageService.GetString($buttonKey) -and
                    $dialog.FindName('scriptName').Text -ceq 'Web installation fixture' -and
                    $dialog.FindName('scriptOrigin').Text -ceq $ExpectedOrigin) 'browser confirmation shows the reviewed source and the localized action'
                $button = if ($Action -eq 'Confirm') { $install } else { $dialog.FindName('cancelButton') }
                Invoke-BrowserCommand $button.Command $button.CommandParameter
            } else {
                $state.Results++
                Assert-Regression ($ResultKey -and $state.Results -eq 1 -and
                    $dialog.Message -ceq $Context.LanguageService.GetString($ResultKey)) "web navigation shows the expected result $ResultKey"
                $dialog.Close()
            }
        } catch {
            $state.Failure = $_
            if ($dialog.IsVisible) { $dialog.Close() }
        }
    }.GetNewClosure())
    $timer.add_Tick($handler)
    $timer.Start()
    try {
        & $Navigate
        Wait-Regression $Context {
            $null -ne $state.Failure -or (($state.Reviews -eq [int][bool]$Action) -and ($state.Results -eq [int][bool]$ResultKey))
        } 'web script navigation completes'
        if ($null -ne $state.Failure) { throw $state.Failure }
    } finally {
        $timer.Stop()
        $timer.remove_Tick($handler)
    }
}

function Test-WebUserScriptInstallation($Context, $Window, $ManagerWindow, $Fixture) {
    $Manager = $ManagerWindow.DataContext
    $model = $Window.ViewModel.CurrentBrowser
    $browser = $model.Browser
    $service = $Context.UserScriptService
    $repository = $service.Repository
    $token = [Threading.CancellationToken]::None
    $settings = [CefFlashBrowser.Data.GlobalData]::Settings
    $page = $Fixture.BaseUrl + '/web-install'
    $origin = $Fixture.BaseUrl + '/redirect-install.USER.JS?channel=stable'
    $source = @"
// ==UserScript==
// @name Web installation fixture
// @namespace browser-regression
// @version 1.0.0
// @downloadURL $origin
// @match $page
// @sandbox DOM
// @grant none
// @run-at document-end
// ==/UserScript==
document.documentElement.setAttribute('data-web-install', 'ready');
"@
    $Fixture.ScriptSource = $source
    $model.Address = $page
    Wait-Regression $Context { $browser.Title -eq 'Web install fixture' -and !$browser.IsLoading } 'web install fixture is ready'
    $history = Invoke-JavaScript $Context $browser 'history.length'
    $tabCount = $Window.ViewModel.Browsers.Count
    $priorFetches = $Fixture.RequestsFor('/manager.user.js')

    Invoke-WebScriptNavigation $Context $Window {
        [void](Invoke-JavaScript $Context $browser "document.getElementById('install').click()")
    } -ExpectedOrigin $origin -Action Cancel
    Assert-Regression (@($Manager.Scripts | Where-Object { $_.IsInstalled -and $_.Origin -ceq $origin }).Count -eq 0 -and
        $browser.Address -ceq $page -and $Fixture.RequestsFor('/manager.user.js') -eq ($priorFetches + 1)) 'cancelling a same-page link preserves the original page and repository'

    Invoke-WebScriptNavigation $Context $Window {
        [void](Invoke-JavaScript $Context $browser "document.getElementById('new-tab-install').click()")
    } -ExpectedOrigin $origin -Action Confirm -ResultKey userScriptManager_refreshPage
    Wait-Regression $Context {
        @($Manager.Scripts | Where-Object { $_.IsInstalled -and $_.Origin -ceq $origin }).Count -eq 1
    } 'open script manager observes the web installation'
    $item = $Manager.Scripts | Where-Object { $_.IsInstalled -and $_.Origin -ceq $origin }
    $key = $item.Installation.ScriptKey
    Assert-Regression ($item.IsEnabled -and $item.Installation.Definition.Source -ceq $source -and
        $Window.ViewModel.Browsers.Count -eq $tabCount -and (Invoke-JavaScript $Context $browser 'history.length') -eq $history -and
        $browser.Address -ceq $page -and $Fixture.RequestsFor('/manager.user.js') -eq ($priorFetches + 2)) 'new-tab install commits the fetched source once and creates no tab or navigation entry'
    Invoke-BrowserCommand $browser.ReloadCommand
    Wait-Regression $Context {
        (Invoke-JavaScript $Context $browser "document.documentElement && document.documentElement.getAttribute('data-web-install')") -eq 'ready'
    } 'browser-installed script executes on page refresh'

    Complete-UserScriptTask $Context ($repository.SetEnabledAsync($key, $false, $token)) 'disable the web script before update' | Out-Null
    $value = [Mzying2001.MonkeySharp.Core.Storage.UserScriptValue]::FromJson('42')
    Complete-UserScriptTask $Context ($service.ValueStore.SetAsync($key.ToString(), 'web-install', $value, $token)) 'save userscript data before update' | Out-Null
    $updated = $source.Replace('1.0.0', '2.0.0')
    $Fixture.ScriptSource = $updated
    Invoke-WebScriptNavigation $Context $Window {
        Invoke-BrowserCommand $browser.LoadUrlCommand ($origin + '#address-bar')
    } -ExpectedOrigin $origin -Action Confirm -ResultKey userScriptManager_refreshPage -Update
    Wait-Regression $Context { $item.Installation.Definition.Source -ceq $updated } 'open script manager observes the web update'
    $saved = Complete-UserScriptTask $Context ($service.ValueStore.GetAsync($key.ToString(), 'web-install', $token)) 'read preserved userscript data'
    Assert-Regression (@($Manager.Scripts | Where-Object { $_.IsInstalled -and $_.Origin -ceq $origin }).Count -eq 1 -and
        $item.Installation.ScriptKey.Equals($key) -and !$item.IsEnabled -and $saved.Value.EncodedValue -ceq $value.EncodedValue -and
        $model.Address -ceq $page -and $Window.FindName('addressTextBox').Text -ceq $page -and
        $Fixture.RequestsFor('/manager.user.js') -eq ($priorFetches + 3)) 'address-bar update preserves the script key, enabled state, data, and current page address'

    $duplicate = Complete-UserScriptTask $Context ($repository.InstallAsync($source, ($origin + '#old-import'), $true, $token)) 'create a historical duplicate'
    Invoke-WebScriptNavigation $Context $Window {
        Invoke-BrowserCommand $browser.LoadUrlCommand $origin
    } -ResultKey userScriptInstall_conflict
    $unmodified = Complete-UserScriptTask $Context ($repository.GetAsync($duplicate.ScriptKey, $token)) 'read untouched historical duplicate'
    Assert-Regression ($unmodified.Definition.Source -ceq $source -and $item.Installation.Definition.Source -ceq $updated) 'conflicting historical installs remain unchanged'
    Complete-UserScriptTask $Context ($repository.RemoveAsync($duplicate.ScriptKey, $token)) 'remove the historical duplicate' | Out-Null

    Invoke-WebScriptNavigation $Context $Window {
        Invoke-BrowserCommand $browser.LoadUrlCommand ($Fixture.BaseUrl + '/invalid-install.user.js')
    } -ResultKey userScriptManager_invalidMetadata
    Invoke-WebScriptNavigation $Context $Window {
        Invoke-BrowserCommand $browser.LoadUrlCommand ($Fixture.BaseUrl + '/missing-install.user.js')
    } -ResultKey userScriptInstall_downloadFailed
    Assert-Regression ($model.Address -ceq $page -and $item.Installation.Definition.Source -ceq $updated) 'invalid source and HTTP failures leave the document and script unchanged'

    $background = $Fixture.BaseUrl + '/web-install-background'
    $model.Address = $background
    Wait-Regression $Context {
        $browser.Title -eq 'Background script fixture' -and !$browser.IsLoading -and
        $Fixture.RequestsFor('/child-install.user.js') -eq 1 -and
        (Invoke-JavaScript $Context $browser 'window.ordinaryResourceRan') -eq $true
    } 'subframes and script resources with the suffix load normally'
    $normal = $Fixture.BaseUrl + '/normal.js'
    Invoke-BrowserCommand $browser.LoadUrlCommand $normal
    Wait-Regression $Context {
        $browser.Address -ceq $normal -and !$browser.IsLoading -and $Fixture.RequestsFor('/normal.js') -eq 1
    } 'ordinary JavaScript URL loads without installation'

    $enabled = $settings.EnableUserScripts
    try {
        $settings.EnableUserScripts = $false
        Invoke-BrowserCommand $browser.LoadUrlCommand ($Fixture.BaseUrl + '/invalid-install.user.js')
        Wait-Regression $Context { $browser.Title -eq 'Plain web page' } 'script links navigate normally when userscripts are off'
    } finally {
        $settings.EnableUserScripts = $enabled
    }

    $closing = New-RegressionWindow $Context
    $closingBrowser = $closing.ViewModel.CurrentBrowser.Browser
    $slow = $Fixture.BaseUrl + '/slow-install.user.js'
    $beforeDuplicate = $browser.Address
    try {
        Invoke-BrowserCommand $closingBrowser.LoadUrlCommand $slow
        Wait-Regression $Context { $Fixture.RequestsFor('/slow-install.user.js') -eq 1 } 'start a pending installation download'
        Invoke-BrowserCommand $browser.LoadUrlCommand ($slow + '#repeat')
        Wait-Regression $Context { $browser.Address -ceq $beforeDuplicate -and !$browser.IsLoading } 'intercept a simultaneous request for the same script'
        $closing.ForceCloseWindow()
        Wait-Regression $Context { $closingBrowser.IsDisposed } 'close the originating browser during download'
        Invoke-WebScriptNavigation $Context $Window {
            Invoke-BrowserCommand $browser.LoadUrlCommand ($Fixture.BaseUrl + '/invalid-install.user.js?after=close')
        } -ResultKey userScriptManager_invalidMetadata
        Assert-Regression ($Fixture.RequestsFor('/slow-install.user.js') -eq 1 -and
            @($Manager.Scripts | Where-Object { $_.Origin -ceq $slow }).Count -eq 0) 'duplicate clicks share one request and closing the source releases the next install'
    } finally {
        $closing.ForceCloseWindow()
        $Fixture.Release('/slow-install.user.js')
    }

    $Fixture.ScriptSource = $updated.Replace('2.0.0', '3.0.0')
    $item.Source += "`n// unsaved edit before update"
    $scriptCount = $Manager.Scripts.Count
    $expected = @{
        Text = @{ scriptName = 'Web installation fixture'; scriptVersion = '3.0.0'; scriptOrigin = $origin }
        Initial = 'W'
    }
    Invoke-ManagerWithConfirmation $Context $ManagerWindow 'Install' $expected -Update -Start { $Manager.ImportUrlAsync($origin) }
    $editor = $ManagerWindow.FindName('sourceEditor')
    Assert-Regression ($Manager.Scripts.Count -eq $scriptCount -and [object]::ReferenceEquals($item, $Manager.SelectedScript) -and
        !$item.IsDirty -and $editor.Text -ceq $Fixture.ScriptSource) 'loading a matching URL confirms immediately and displays the updated source'
    $saved = Complete-UserScriptTask $Context ($service.ValueStore.GetAsync($key.ToString(), 'web-install', $token)) 'read data preserved by the manager update'
    Assert-Regression (@($Manager.Scripts | Where-Object { $_.IsInstalled -and $_.Origin -ceq $origin }).Count -eq 1 -and
        $item.IsInstalled -and $item.Installation.ScriptKey.Equals($key) -and !$item.IsEnabled -and
        $item.Installation.Definition.Source -ceq $Fixture.ScriptSource -and $saved.Value.EncodedValue -ceq $value.EncodedValue) 'manager updates the web installation in place and preserves enabled state and data'

    $Fixture.ScriptSource = $updated.Replace('2.0.0', '4.0.0')
    $expected.Text.scriptVersion = '4.0.0'
    $menu = Open-ManagerContextMenu $Context $ManagerWindow $item
    $updateItem = $menu.Items[7]
    Assert-Regression ($updateItem.IsEnabled) 'update is enabled for the installed row'
    $menu.IsOpen = $false
    $priorFetches = $Fixture.RequestsFor('/manager.user.js')
    Invoke-ManagerWithConfirmation $Context $ManagerWindow 'Install' $expected -Update -CommandItem $updateItem
    Assert-Regression ($Manager.Scripts.Count -eq $scriptCount -and $item.Installation.ScriptKey.Equals($key) -and
        !$item.IsEnabled -and !$item.IsDirty -and $editor.Text -ceq $Fixture.ScriptSource -and
        $Fixture.RequestsFor('/manager.user.js') -eq ($priorFetches + 1)) 'row update applies the confirmed source in place with one fetch'

    $menu = Open-ManagerContextMenu $Context $ManagerWindow $item
    $menu.IsOpen = $false
    $state = @{ Count = 0; Failure = $null }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(25)
    $handler = [EventHandler]({
        $dialog = $Context.Application.Windows | Where-Object {
            $_.IsVisible -and ($_.Owner -eq $ManagerWindow) -and
                ($_ -is [CefFlashBrowser.Views.Dialogs.JsAlertDialog] -or $_ -is [CefFlashBrowser.Views.Dialogs.UserScriptInstallDialog])
        } | Select-Object -First 1
        if ($null -eq $dialog) { return }

        try {
            $state.Count++
            $message = $Context.LanguageService.GetString('userScriptManager_upToDate') -f $item.Name
            Assert-Regression ($dialog -is [CefFlashBrowser.Views.Dialogs.JsAlertDialog] -and
                $dialog.Message -ceq $message -and $dialog.Message.Contains($item.Name)) 'the up-to-date alert includes the script name'
        } catch {
            $state.Failure = $_
        } finally {
            $dialog.Close()
        }
    }.GetNewClosure())
    $timer.add_Tick($handler)
    $timer.Start()
    try {
        $revision = $item.Installation.RevisionId
        Invoke-BrowserCommand $menu.Items[7].Command $menu.Items[7].CommandParameter
        Wait-Regression $Context { !$Manager.IsBusy } 'up-to-date check completes'
        if ($null -ne $state.Failure) { throw $state.Failure }
        Assert-Regression ($state.Count -eq 1 -and $item.Installation.RevisionId -eq $revision) 'an up-to-date check only shows the result alert'
    } finally {
        $timer.Stop()
        $timer.remove_Tick($handler)
    }
}

function Invoke-ManagerFileDragEvent($Target, [string[]]$Paths, [Windows.RoutedEvent]$Event) {
    $data = [Windows.DataObject]::new([Windows.DataFormats]::FileDrop, $Paths)
    Invoke-RegressionDragEvent $Target $data ([Windows.Point]::new(0, 0)) $Event ([Windows.DragDropEffects]::Copy)
}

function Import-ManagerFileByDrop($Context, $Window, [string]$Path, [string]$Source) {
    $model = $Window.DataContext
    $list = $Window.FindName('scriptList')
    $editor = $Window.FindName('sourceEditor')
    $enter = [Windows.DragDrop]::PreviewDragEnterEvent
    $over = [Windows.DragDrop]::PreviewDragOverEvent
    $drop = [Windows.DragDrop]::PreviewDropEvent
    $copy = [Windows.DragDropEffects]::Copy
    $none = [Windows.DragDropEffects]::None
    $userScript = Join-Path $Context.TemporaryPath 'manager-drag.user.js'
    $textFile = Join-Path $Context.TemporaryPath 'manager-drag.txt'
    $directory = Join-Path $Context.TemporaryPath 'manager-directory.js'
    [IO.File]::WriteAllText($userScript, $Source)
    [IO.File]::WriteAllText($textFile, $Source)
    [void][IO.Directory]::CreateDirectory($directory)

    $result = Invoke-ManagerFileDragEvent $list $userScript $enter
    Assert-Regression ($result.Handled -and $result.Effects -eq $copy) 'the script list accepts a .user.js file'
    $result = Invoke-ManagerFileDragEvent $editor.TextArea $Path $over
    Assert-Regression ($result.Handled -and $result.Effects -eq $copy) 'the editor accepts an uppercase .JS file'

    $invalidDrops = @(
        @{ Paths = @($textFile); Description = 'a non-JavaScript file' }
        @{ Paths = @($directory); Description = 'a directory with a .js suffix' }
        @{ Paths = @($Path, $userScript); Description = 'multiple script files' }
    )
    foreach ($invalid in $invalidDrops) {
        $preview = Invoke-ManagerFileDragEvent $editor.TextArea $invalid.Paths $over
        $result = Invoke-ManagerFileDragEvent $editor.TextArea $invalid.Paths $drop
        Assert-Regression ($preview.Handled -and $preview.Effects -eq $none -and
            $result.Handled -and $result.Effects -eq $none) "the manager rejects $($invalid.Description)"
    }

    $setBusy = $model.GetType().GetProperty('IsBusy').GetSetMethod($true)
    try {
        $setBusy.Invoke($model, @($true))
        $preview = Invoke-ManagerFileDragEvent $list $Path $over
        $result = Invoke-ManagerFileDragEvent $list $Path $drop
        Assert-Regression ($preview.Handled -and $preview.Effects -eq $none -and
            $result.Handled -and $result.Effects -eq $none) 'the manager rejects file drops while busy'
    } finally {
        $setBusy.Invoke($model, @($false))
    }

    $count = $model.Scripts.Count
    $result = Invoke-ManagerFileDragEvent $editor.TextArea $Path $drop
    Assert-Regression ($result.Handled -and $result.Effects -eq $copy) 'the manager accepts the file dropped on the editor'
    Wait-Regression $Context { !$model.IsBusy -and $model.SelectedScript.Origin -ceq $Path } 'load dropped script into the editor'
    Assert-Regression ($model.Scripts.Count -eq ($count + 1) -and !$model.SelectedScript.IsInstalled -and
        $model.SelectedScript.RequiresConfirmation -and $editor.Text -ceq $Source) 'a dropped file opens as an editable draft awaiting installation'
}
