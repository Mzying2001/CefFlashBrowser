function Invoke-BatchUpdateConfirmation($Context, $Window, $Command, $Parameter, [Type]$DialogType,
    [string]$ButtonName, [string]$ExpectedWarning, [scriptblock]$Check) {
    $state = @{ Count = 0; Failure = $null }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(25)
    $handler = [EventHandler]({
        $dialog = $Context.Application.Windows | Where-Object { $_.IsVisible -and $_.Owner -eq $Window } | Select-Object -First 1
        if ($null -eq $dialog) { return }
        try {
            $state.Count++
            Assert-Regression ($dialog.GetType() -eq $DialogType) 'update confirmation is owned by the batch window'
            & $Check $dialog $ExpectedWarning
            $peer = New-Object Windows.Automation.Peers.ButtonAutomationPeer($dialog.FindName($ButtonName))
            $peer.GetPattern([Windows.Automation.Peers.PatternInterface]::Invoke).Invoke()
            Wait-Regression $Context { !$dialog.IsVisible } 'update confirmation dismisses'
        } catch {
            $state.Failure = $_
            $dialog.Close()
        }
    }.GetNewClosure())
    $timer.add_Tick($handler)
    $timer.Start()
    try {
        Invoke-BrowserCommand $Command $Parameter
        Wait-Regression $Context { !$Window.DataContext.IsBusy } 'batch update action completes'
        if ($null -ne $state.Failure) { throw $state.Failure }
        Assert-Regression ($state.Count -eq 1) 'the update action shows exactly one confirmation'
    } finally {
        $timer.Stop()
        $timer.remove_Tick($handler)
    }
}

function Test-ManagerBatchUpdate($Context, $Window) {
    $manager = $Window.DataContext
    $source = @'
// ==UserScript==
// @name Batch regression NAME
// @namespace CefFlashBrowser.Regression
// @version 1.0
// @match https://example.invalid/*
// @downloadURL UPDATE_URL
// ==/UserScript==
'@
    $slowPath = '/slow-install.user.js'
    $names = @('A', ('B ' + ('A long script title ' * 12).TrimEnd()), 'C', 'D', 'E', 'F', 'G', 'H')
    $fixtures = @($names | ForEach-Object { New-Object UserScriptHttpFixture })
    $menu = $Window.FindName('batchUpdateMenuItem')
    $scriptMenu = [Windows.Controls.ItemsControl]::ItemsControlFromItemContainer($menu)
    Assert-Regression ($scriptMenu.Items[0] -eq $menu -and $scriptMenu.Items[1] -is [Windows.Controls.Separator] -and
        $menu.Header -eq $Context.LanguageService.GetString('userScriptBatchUpdate_menu')) 'batch update is the first Script menu item and is followed by a separator'

    try {
        for ($i = 0; $i -lt $fixtures.Count; $i++) {
            $fixture = $fixtures[$i]
            $path = if ($i -eq 0) { $slowPath } else { '/manager.user.js' }
            $original = $source.Replace('NAME', $names[$i]).Replace('UPDATE_URL', ($fixture.BaseUrl + $path))
            if ($i -eq 1) {
                $original = $original.Replace('// ==/UserScript==', "// @icon $($fixture.BaseUrl)/blocked.png`n// ==/UserScript==")
            }
            $fixture.ScriptSource = $original.Replace('1.0', '2.0')
            Complete-UserScriptTask $Context ($Context.UserScriptService.Repository.InstallAsync($original, $null, ($i -eq 0),
                [Threading.CancellationToken]::None)) 'install a batch update fixture' | Out-Null
        }
        Wait-Regression $Context { @($manager.Scripts | Where-Object Name -like 'Batch regression *').Count -eq $names.Count } 'manager observes all batch fixtures'
        $edited = $manager.Scripts | Where-Object Name -eq 'Batch regression A'
        $manager.SelectedScript = $edited
        $edited.Source += "`n// pending editor change"
        $editedSource = $edited.Source
        $warn = $Context.LanguageService.GetString('userScriptBatchUpdate_overwriteEdits')
        $state = @{ Failure = $null; Opened = $false }
        $timer = New-Object Windows.Threading.DispatcherTimer
        $timer.Interval = [TimeSpan]::FromMilliseconds(25)
        $handler = [EventHandler]({
            $batch = $Context.Application.Windows | Where-Object {
                $_.IsVisible -and $_ -is [CefFlashBrowser.Views.Dialogs.UserScriptBatchUpdateDialog]
            } | Select-Object -First 1
            if ($null -eq $batch) { return }
            $timer.Stop()
            $state.Opened = $true
            try {
                Assert-Regression ($batch.Owner -eq $Window -and
                    $batch.Title -eq $Context.LanguageService.GetString('userScriptBatchUpdate_title')) 'batch update opens a localized window owned by the manager'
                $list = $batch.FindName('scriptList')
                $filter = $batch.FindName('scriptFilter')
                $searchIcon = $batch.FindName('filterSearchIcon')
                $emptyMessage = $batch.FindName('scriptListEmptyMessage')
                $check = $batch.FindName('checkAllButton')
                $update = $batch.FindName('updateAllButton')
                Assert-Regression ($list.Items.Count -eq @($manager.Scripts | Where-Object IsInstalled).Count -and
                    $check.IsEnabled -and !$update.IsEnabled) 'batch lists installed scripts and waits for a check before enabling Update All'
                Assert-Regression ($searchIcon.IsVisible -and $searchIcon.UriSource -eq $Window.FindResource('SearchIconUri') -and
                    !$searchIcon.IsHitTestVisible -and $filter.Padding.Left -eq 28) 'batch filter uses the manager search icon and inset'
                Assert-Regression ([Windows.Automation.AutomationProperties]::GetName($filter) -ceq 'ScriptFilter') 'batch filter uses the fixed ScriptFilter automation name'
                $filter.Text = 'Batch regression'
                Set-TabWindowForeground $Context $batch
                [void]$batch.FindName('closeButton').Focus()
                $filter.Select(0, 0)
                [void]$filter.Focus()
                Assert-Regression ($filter.IsKeyboardFocused -and $filter.SelectedText -ceq $filter.Text) 'focusing the batch filter selects the entire query'
                $filter.Text = 'no matching scripts'
                $batch.UpdateLayout()
                $messageOrigin = $emptyMessage.TranslatePoint([Windows.Point]::new(0, 0), $list)
                $headerOffset = ($emptyMessage.Margin.Top - $emptyMessage.Margin.Bottom) / 2
                Assert-Regression ($list.Items.Count -eq 0 -and $emptyMessage.IsVisible -and
                    $emptyMessage.Text -ceq $Context.LanguageService.GetString('userScriptManager_noMatchingScripts') -and
                    [Math]::Abs($messageOrigin.X + ($emptyMessage.ActualWidth - $list.ActualWidth) / 2) -lt 1 -and
                    [Math]::Abs($messageOrigin.Y + ($emptyMessage.ActualHeight - $list.ActualHeight) / 2 - $headerOffset) -lt 1) 'batch centers the localized message beneath the column headers'
                $filter.Text = 'Batch regression B'
                $batch.UpdateLayout()
                $iconRow = $list.ItemContainerGenerator.ContainerFromItem($list.Items[0])
                $declaredIcon = @(Find-FaviconElements $iconRow ([CefFlashBrowser.Views.Custom.BrowserIcon]))[0]
                Assert-Regression (!$emptyMessage.IsVisible -and $declaredIcon.IsVisible -and $declaredIcon.ActualWidth -eq 16 -and
                    $declaredIcon.ActualHeight -eq 16 -and $declaredIcon.FaviconUrl -eq ($fixtures[1].BaseUrl + '/blocked.png')) 'batch shows a declared script icon at 16 by 16'
                $filter.Text = 'Batch regression A'
                $batch.UpdateLayout()
                Assert-Regression ($list.Items.Count -eq 1) 'batch filter matches the script name'
                $row = $list.Items[0]
                $container = $list.ItemContainerGenerator.ContainerFromItem($row)
                $fallbackIcon = @(Find-FaviconElements $container ([CefFlashBrowser.Views.Custom.BrowserIcon]))[0]
                Assert-Regression ($fallbackIcon.Width -eq 16 -and $fallbackIcon.Height -eq 16 -and
                    (Get-ManagerIconText $fallbackIcon).Text -eq 'B') 'batch uses the script initial when no icon is declared'
                $link = @(Find-FaviconElements $container ([Windows.Controls.TextBlock]) | ForEach-Object { $_.Inlines } |
                    Where-Object { $_ -is [Windows.Documents.Hyperlink] })[0]
                $rowButton = @(Find-FaviconElements $container ([Windows.Controls.Button]))[0]
                Assert-Regression ($link.IsEnabled -and !$rowButton.IsEnabled -and $row.CurrentVersion -eq '1.0' -and
                    $link.Inlines.FirstInline.Text -eq $Context.LanguageService.GetString('userScriptBatchUpdate_check')) 'a new row shows a Get Updates link and a disabled Update button'

                Invoke-BrowserCommand $link.Command $link.CommandParameter
                try {
                    Wait-Regression $Context { $fixtures[0].RequestsFor($slowPath) -eq 1 } 'version check is waiting for the script source'
                    $batch.UpdateLayout()
                    $checking = $Context.LanguageService.GetString('userScriptBatchUpdate_checking')
                    $labels = @(Find-FaviconElements $container ([Windows.Controls.TextBlock]) | Where-Object { $_.IsVisible })
                    Assert-Regression (!$link.Parent.IsVisible -and @($labels | Where-Object Text -ceq $checking).Count -eq 1) 'a pending version check shows only the checking label in place of the link'
                } finally {
                    $fixtures[0].Release($slowPath)
                }
                Wait-Regression $Context { !$batch.DataContext.IsBusy -and $link.Parent.IsVisible -and $link.Inlines.FirstInline.Text -eq '2.0' } 'the link checks its own row and displays the remote version'
                Assert-Regression ($rowButton.IsEnabled -and $update.IsEnabled -and $fixtures[1].RequestsFor('/manager.user.js') -eq 0) 'a newer version enables row and batch actions without fetching other scripts'
                $checkWarning = {
                    param($confirmation, $expectedWarning)
                    Assert-Regression ($confirmation.FindName('scriptVersion').Text -eq '2.0' -and
                        $confirmation.FindName('updateWarning').Text -eq $expectedWarning) 'the row confirmation shows the new version and warns about unsaved edits'
                }
                Invoke-BatchUpdateConfirmation $Context $batch $rowButton.Command $rowButton.CommandParameter `
                    ([CefFlashBrowser.Views.Dialogs.UserScriptInstallDialog]) 'cancelButton' $warn $checkWarning
                Assert-Regression ($edited.IsDirty -and $row.CurrentVersion -eq '1.0') 'cancelling the row update preserves the editor'

                $filter.Text = 'Batch regression'
                Invoke-BrowserCommand $check.Command $check.CommandParameter
                Wait-Regression $Context { !$batch.DataContext.IsBusy -and @($list.Items | Where-Object LatestVersion -eq '2.0').Count -eq $names.Count } 'Check for Updates checks every visible row'
                $expectedScripts = @($names | ForEach-Object { "Batch regression $_" })
                $checkBatchDialog = {
                    param($confirmation, $expectedWarning)
                    $confirmation.Width = $confirmation.MinWidth
                    $confirmation.Height = $confirmation.MinHeight
                    $confirmation.UpdateLayout()
                    $entries = $confirmation.FindName('scriptList')
                    $prompt = $confirmation.FindName('confirmationPrompt')
                    $scrollViewer = $confirmation.FindName('scriptScrollViewer')
                    $cancel = $confirmation.FindName('cancelButton')
                    $confirm = $confirmation.FindName('updateButton')
                    Assert-Regression ($prompt.Text -ceq $Context.LanguageService.GetString('userScriptBatchUpdate_confirmAll') -and
                        $confirm.Content -ceq $Context.LanguageService.GetString('userScriptInstall_update') -and
                        $cancel.Content -ceq $Context.LanguageService.GetString('common_cancel')) 'batch confirmation uses localized prompt and actions'
                    Assert-Regression ($entries.Items.Count -eq $expectedScripts.Count) "confirmation lists $($entries.Items.Count) scripts, expected $($expectedScripts.Count)"
                    $versions = "1.0 $([char]0x2192) 2.0"
                    for ($index = 0; $index -lt $expectedScripts.Count; $index++) {
                        $itemContainer = $entries.ItemContainerGenerator.ContainerFromIndex($index)
                        $labels = @(Find-FaviconElements $itemContainer ([Windows.Controls.TextBlock]))
                        $label = $labels | Where-Object Text -ceq $expectedScripts[$index]
                        Assert-Regression ($null -ne $label -and @($labels | Where-Object Text -ceq $versions).Count -eq 1 -and
                            @($labels | Where-Object { $_.Text -ceq $expectedWarning -and $_.IsVisible }).Count -eq [int]($index -eq 0)) "confirmation row $($index + 1) shows its name, versions and expected warning"
                        if ($index -eq 0) { $singleLineHeight = $label.ActualHeight }
                        if ($index -eq 1) {
                            Assert-Regression ($label.ActualHeight -gt $singleLineHeight) 'the long script name wraps'
                        }
                    }
                    $checkBoxes = @(Find-FaviconElements $entries ([Windows.Controls.CheckBox]))
                    Assert-Regression ($checkBoxes.Count -eq $expectedScripts.Count -and $confirm.IsEnabled -and
                        @($checkBoxes | Where-Object IsChecked).Count -eq $expectedScripts.Count) 'each confirmation opens with every script checked'
                    $actionPosition = $confirm.TranslatePoint([Windows.Point]::new(0, 0), $confirmation)
                    $scrollViewer.ScrollToBottom()
                    $confirmation.UpdateLayout()
                    Assert-Regression ($scrollViewer.VerticalOffset -gt 0 -and $prompt.IsVisible -and $cancel.IsVisible -and
                        $confirm.IsVisible -and $confirm.TranslatePoint([Windows.Point]::new(0, 0), $confirmation) -eq $actionPosition) 'the script list scrolls with the prompt and actions fixed'

                    $toggles = @($checkBoxes | ForEach-Object {
                        $peer = New-Object Windows.Automation.Peers.CheckBoxAutomationPeer($_)
                        $peer.GetPattern([Windows.Automation.Peers.PatternInterface]::Toggle)
                    })
                    foreach ($toggle in $toggles) { $toggle.Toggle() }
                    Assert-Regression (!$confirm.IsEnabled -and $cancel.IsEnabled) 'no selected scripts disables Update and keeps Cancel available'
                    for ($index = 1; $index -lt $toggles.Count; $index++) { $toggles[$index].Toggle() }
                    Assert-Regression ($confirm.IsEnabled -and !$checkBoxes[0].IsChecked -and
                        @($checkBoxes | Where-Object IsChecked).Count -eq ($expectedScripts.Count - 1)) 'rechecking scripts enables a partial update'
                }.GetNewClosure()
                Invoke-BatchUpdateConfirmation $Context $batch $update.Command $null `
                    ([CefFlashBrowser.Views.Dialogs.UserScriptBatchUpdateConfirmDialog]) 'cancelButton' $warn $checkBatchDialog
                Assert-Regression ($edited.IsDirty -and $update.IsEnabled -and
                    @($list.Items | Where-Object CurrentVersion -eq '1.0').Count -eq $names.Count) 'cancelling the batch preserves installed versions and unsaved edits'
                $editedRequests = $fixtures[0].RequestsFor($slowPath)
                Invoke-BatchUpdateConfirmation $Context $batch $update.Command $null `
                    ([CefFlashBrowser.Views.Dialogs.UserScriptBatchUpdateConfirmDialog]) 'updateButton' $warn $checkBatchDialog
                $selectedCount = $names.Count - 1
                Assert-Regression (@($list.Items | Where-Object { $_.CurrentVersion -eq '2.0' -and $_.LatestVersion -eq '2.0' -and !$_.HasStatus }).Count -eq $selectedCount -and
                    $update.IsEnabled -and $row.CurrentVersion -eq '1.0' -and $row.LatestVersion -eq '2.0' -and
                    $batch.FindName('summaryText').Text -eq ($Context.LanguageService.GetString('userScriptBatchUpdate_summary') -f $selectedCount, 0)) 'only selected scripts are updated and counted in the summary'
                Assert-Regression ($fixtures[0].RequestsFor($slowPath) -eq $editedRequests -and $edited.IsDirty -and
                    $edited.Source -ceq $editedSource -and $Window.FindName('sourceEditor').Text -ceq $editedSource) 'the unchecked script keeps its draft and makes no update request'
            } catch {
                $state.Failure = $_
            } finally {
                $batch.Close()
            }
        }.GetNewClosure())
        $timer.add_Tick($handler)
        $timer.Start()
        try {
            Invoke-BrowserCommand $menu.Command $menu.CommandParameter
            if ($null -ne $state.Failure) { throw $state.Failure }
            Assert-Regression ($state.Opened) 'the batch dialog opens from the Script menu'
        } finally {
            $timer.Stop()
            $timer.remove_Tick($handler)
        }
    } finally {
        foreach ($fixture in $fixtures) { $fixture.Dispose() }
    }
}
