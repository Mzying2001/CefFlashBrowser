function Set-ManagerRegressionTheme($Context, $Theme) {
    # The regression harness owns a plain WPF Application, not the production App.
    $skin = $Context.Application.Resources.MergedDictionaries[1]
    $resources = $Context.Application.Resources.MergedDictionaries[2]
    $name = if ($Theme -eq [CefFlashBrowser.Models.Theme]::Dark) { 'SkinDark' } else { 'SkinDefault' }
    $skin.set_Source([Uri]("pack://application:,,,/HandyControl;component/Themes/$name.xaml"))
    $resources.set_Source($resources.get_Source())
}

function Find-ManagerToggle($Element) {
    if ($Element -is [Windows.Controls.CheckBox]) { return $Element }
    for ($index = 0; $index -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($Element); $index++) {
        $found = Find-ManagerToggle ([Windows.Media.VisualTreeHelper]::GetChild($Element, $index))
        if ($null -ne $found) { return $found }
    }
}

function Get-ManagerIconText($Icon) {
    $content = $Icon.Template.FindName('customIcon', $Icon)
    return @(Find-FaviconElements $content ([Windows.Controls.TextBlock]))[0]
}

function Send-ManagerShortcut($Context, $Window, [int]$Key) {
    Set-TabWindowForeground $Context $Window
    $editor = $Window.FindName('sourceEditor')
    Wait-Regression $Context {
        if (!$editor.TextArea.IsKeyboardFocusWithin) { [void]$editor.TextArea.Focus() }
        $editor.TextArea.IsKeyboardFocusWithin
    } 'script editor receives keyboard input'
    [RegressionKeyboard]::SetKey(0x11, $false)
    try {
        [RegressionKeyboard]::PressKey($Key)
    } finally {
        [RegressionKeyboard]::SetKey(0x11, $true)
    }
}

function Test-BrowserIconStyleReuse($Context) {
    $hostWindow = New-Object Windows.Window
    $hostWindow.Left = -10000
    $hostWindow.ShowInTaskbar = $false
    $hostWindow.ShowActivated = $false
    $panel = New-Object Windows.Controls.StackPanel
    $hostWindow.Content = $panel
    try {
        $style = $Context.Application.FindResource([CefFlashBrowser.Views.Custom.BrowserIcon]::TextFallbackStyleKey)
        $icons = @('A', '中') | ForEach-Object {
            $value = New-Object CefFlashBrowser.Views.Custom.BrowserIcon
            $value.Style = $style
            $value.DefaultIcon = $_
            [void]$panel.Children.Add($value)
            $value
        }
        $plain = New-Object CefFlashBrowser.Views.Custom.BrowserIcon
        [void]$panel.Children.Add($plain)
        $custom = New-Object CefFlashBrowser.Views.Custom.BrowserIcon
        $customText = New-Object Windows.Controls.TextBlock
        $customText.Text = 'custom'
        $custom.DefaultIcon = $customText
        [void]$panel.Children.Add($custom)
        $hostWindow.Show()
        $hostWindow.UpdateLayout()
        Assert-Regression ((Get-ManagerIconText $icons[0]).Text -eq 'A' -and
            (Get-ManagerIconText $icons[1]).Text -eq '中' -and
            ![object]::ReferenceEquals((Get-ManagerIconText $icons[0]), (Get-ManagerIconText $icons[1]))) 'shared fallback style creates independent content without a script data context'
        Assert-Regression ((Get-ManagerIconText $icons[0]).FontSize -eq 8) 'fallback text inherits its font size from the reusable style'
        $icons[0].DefaultIcon = 'B'
        $hostWindow.UpdateLayout()
        Assert-Regression ((Get-ManagerIconText $icons[0]).Text -eq 'B' -and
            (Get-ManagerIconText $icons[1]).Text -eq '中') 'changing one fallback leaves other styled icons unchanged'
        Assert-Regression ($null -eq $plain.DefaultIconTemplate -and
            $plain.Template.FindName('defaultIcon', $plain).Visibility -eq [Windows.Visibility]::Visible) 'unstyled browser icons retain their default page image'
        Assert-Regression ([object]::ReferenceEquals((Get-ManagerIconText $custom), $customText)) 'existing custom fallback elements remain supported'
    } finally {
        $hostWindow.Close()
    }
}

function Open-ManagerContextMenu($Context, $Window, $Script) {
    $list = $Window.FindName('scriptList')
    $list.ScrollIntoView($Script)
    $list.UpdateLayout()
    $container = $list.ItemContainerGenerator.ContainerFromItem($Script)
    $right = New-Object Windows.Input.MouseButtonEventArgs([Windows.Input.Mouse]::PrimaryDevice, 0, [Windows.Input.MouseButton]::Right)
    $right.RoutedEvent = [Windows.UIElement]::PreviewMouseRightButtonDownEvent
    $container.RaiseEvent($right)
    Assert-Regression ([object]::ReferenceEquals($Window.DataContext.SelectedScript, $Script)) 'right click selects the target script'
    $menu = $container.ContextMenu
    $menu.PlacementTarget = $container
    $menu.IsOpen = $true
    Wait-Regression $Context {
        $menu.Items.Count -eq 9 -and $menu.Items[4] -is [Windows.Controls.Separator] -and
            $menu.Items[5].Command -eq $Window.DataContext.DeleteCommand -and
            $menu.Items[5].Header -eq $Context.LanguageService.GetString('common_delete') -and
            $menu.Items[6] -is [Windows.Controls.Separator] -and
            $menu.Items[7].Command -eq $Window.DataContext.UpdateCommand -and
            [object]::ReferenceEquals($menu.Items[7].CommandParameter, $Script) -and
            $menu.Items[7].Header -eq $Context.LanguageService.GetString('userScriptInstall_update') -and
            $menu.Items[8].Command -eq $Window.DataContext.ShowDetailsCommand -and
            [object]::ReferenceEquals($menu.Items[8].CommandParameter, $Script) -and
            $menu.Items[8].Header -eq $Context.LanguageService.GetString('userScriptManager_showDetails')
    } 'script context menu places update directly before view details and binds both to the row'
    return $menu
}

function Send-ManagerScriptClick($List, $Script, [switch]$Right) {
    $List.ScrollIntoView($Script)
    $List.UpdateLayout()
    $row = $List.ItemContainerGenerator.ContainerFromItem($Script)
    $point = $row.PointToScreen([Windows.Point]::new($row.ActualWidth / 4, $row.ActualHeight / 2))
    [RegressionKeyboard]::ClickMouse([int]$point.X, [int]$point.Y, $Right.IsPresent)
    return $row
}

function Invoke-ManagerDetailsDialog($Context, $Window, $MenuItem, [scriptblock]$Check, [string]$Dismiss) {
    Assert-Regression ($MenuItem.IsEnabled) 'view details is enabled for a script'
    $state = @{ Count = 0; Failure = $null }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(50)
    $handler = [EventHandler]({
        $dialog = $Context.Application.Windows | Where-Object {
            $_.IsVisible -and $_ -is [CefFlashBrowser.Views.Dialogs.UserScriptDetailsDialog]
        } | Select-Object -First 1
        if ($null -eq $dialog) { return }

        $timer.Stop()
        $state.Count++
        try {
            $button = $dialog.FindName('closeButton')
            Assert-Regression ([object]::ReferenceEquals($dialog.Owner, $Window) -and
                $dialog.Title -ceq $Context.LanguageService.GetString('userScriptDetails_title') -and
                $button.Content -ceq $Context.LanguageService.GetString('common_close')) 'details dialog is owned by the manager and localized'
            & $Check $dialog
            if ($Dismiss -eq 'Button') {
                $peer = New-Object Windows.Automation.Peers.ButtonAutomationPeer($button)
                $peer.GetPattern([Windows.Automation.Peers.PatternInterface]::Invoke).Invoke()
            } else {
                Set-TabWindowForeground $Context $dialog
                if ($Dismiss -eq 'Escape') {
                    [RegressionKeyboard]::PressKey(0x1B)
                } else {
                    [RegressionKeyboard]::SetKey(0x11, $false)
                    try { [RegressionKeyboard]::PressKey(0x57) }
                    finally { [RegressionKeyboard]::SetKey(0x11, $true) }
                }
            }
            Wait-Regression $Context { !$dialog.IsVisible } "$Dismiss closes the details dialog"
        } catch {
            $state.Failure = $_
        } finally {
            if ($dialog.IsVisible) { $dialog.Close() }
        }
    }.GetNewClosure())
    $timer.add_Tick($handler)
    $timer.Start()
    try {
        [void][Windows.Controls.MenuItem].GetMethod('OnClick', [Reflection.BindingFlags]'Instance,NonPublic').Invoke($MenuItem, @())
        Wait-Regression $Context { $state.Count -gt 0 } 'view details displays its dialog'
        if ($null -ne $state.Failure) { throw $state.Failure }
        Assert-Regression ($state.Count -eq 1) 'menu item opens one details dialog'
    } finally {
        $timer.Stop()
        $timer.remove_Tick($handler)
    }
}

function Test-ManagerDetails($Context, $Window, $Item) {
    $model = $Window.DataContext
    $detailsItem = $Window.FindName('showDetailsMenuItem')
    $scriptMenu = [Windows.Controls.ItemsControl]::ItemsControlFromItemContainer($detailsItem)
    $installedSource = $Item.Source
    $language = $Context.LanguageService.CurrentLanguage
    $draft = $null
    $menu = $null
    try {
        $Context.LanguageService.SetCurrentLanguage('en-US')
        $model.SelectedScript = $null
        $scriptMenu.IsSubmenuOpen = $true
        Wait-Regression $Context { !$detailsItem.IsEnabled } 'view details is disabled without a selection'
        Assert-Regression ($detailsItem.Header -ceq $Context.LanguageService.GetString('userScriptManager_showDetails')) 'script menu localizes view details'
        $model.SelectedScript = $Item
        $previewSource = @'
// ==UserScript==
// @name Details preview
// @name:zh-CN Localized name
// @namespace CefFlashBrowser.Regression
// @version 2.0
// @description A script with long metadata
// @description:zh-CN Localized description
// @description:fr Description française
// @exclude-match https://example.com/private/*
// @match https://example.com/*
// @noframes
// @grant none
// @require https://example.com/library.js#md5=d41d8cd98f00b204e9800998ecf8427e
// @resource logo https://example.com/logo.png
// @antifeature:en-US ads Displays ads
// @webRequest {"selector":"https://example.com/ads/*","action":"cancel"}
// @custom first
// @custom second
// @custom-flag
// @custom-long LENGTH
// ==/UserScript==
'@
        $previewSource = $previewSource.Replace('LENGTH', ('x' * 900))
        $editor = $Window.FindName('sourceEditor')
        $editor.SelectAll()
        $editor.TextArea.PerformTextInput($previewSource)
        Invoke-ManagerDetailsDialog $Context $Window $detailsItem {
            param($dialog)
            Assert-Regression ($dialog.FindName('scriptName').Text -ceq 'Details preview' -and
                $dialog.FindName('scriptVersion').Text -ceq '2.0' -and
                $dialog.FindName('scriptDescription').Text -ceq 'A script with long metadata' -and
                (Get-ManagerIconText ($dialog.FindName('scriptIcon'))).Text -ceq 'D') 'details header shows the current editor text and icon fallback'
            $known = $dialog.FindName('metadataRows')
            $unknown = $dialog.FindName('unknownMetadataRows')
            $rows = @{}
            foreach ($row in $known.Items) { $rows[$row.Key] = $row.Value }
            Assert-Regression ($rows['@name:zh-CN'] -ceq 'Localized name' -and $rows['@description:zh-CN'] -ceq 'Localized description' -and
                $rows['@exclude-match'] -ceq 'https://example.com/private/*' -and $rows['@run-at'] -ceq 'document-idle' -and
                $rows.ContainsKey('@noframes') -and $rows['@grant'] -ceq 'none' -and
                $rows['@require'] -ceq 'https://example.com/library.js#md5=d41d8cd98f00b204e9800998ecf8427e' -and
                $rows['@resource'] -ceq 'logo https://example.com/logo.png' -and
                $rows['@antifeature:en-US'] -ceq 'ads Displays ads' -and
                $rows['@webRequest'] -ceq '{"selector":"https://example.com/ads/*","action":"cancel"}') 'details show normalized scalar, flag, localized and structured metadata'
            $unknownSection = $dialog.FindName('unknownMetadataSection')
            $knownSection = $dialog.FindName('metadataSection')
            $position = $unknownSection.TranslatePoint([Windows.Point]::new(0, 0), $knownSection)
            Assert-Regression ($unknownSection.IsVisible -and $position.Y -ge $knownSection.ActualHeight -and
                ($unknown.Items.Key -join ',') -ceq '@custom,@custom-flag,@custom-long' -and
                $unknown.Items[0].Value -ceq ('first' + [Environment]::NewLine + 'second') -and
                $unknown.Items[1].Value -ceq '') 'unknown fields appear last with repeated and empty values preserved'
            $values = @(Find-FaviconElements $known ([Windows.Controls.TextBox]))
            $scroll = $dialog.FindName('scriptDetails')
            Assert-Regression ($values.Count -eq $known.Items.Count -and $values[0].Text -ceq 'Details preview' -and
                @($values | Where-Object { !$_.IsReadOnly }).Count -eq 0 -and $scroll.ScrollableHeight -gt 0 -and
                $scroll.ExtentWidth -le $scroll.ViewportWidth -and $dialog.FindName('closeButton').IsVisible) 'rendered metadata is read-only and wraps in a scrolling area above Close'
        } 'Button'
        foreach ($expected in @(
            @{ Locale = 'zh-CN'; Name = 'Localized name'; Description = 'Localized description'; Initial = 'L' },
            @{ Locale = 'fr-FR'; Name = 'Details preview'; Description = 'Description française'; Initial = 'D' }
        )) {
            $Context.LanguageService.SetCurrentLanguage($expected.Locale)
            $scriptMenu.IsSubmenuOpen = $true
            Invoke-ManagerDetailsDialog $Context $Window $detailsItem ({
                param($dialog)
                Assert-Regression ($dialog.FindName('scriptName').Text -ceq $expected.Name -and
                    $dialog.FindName('scriptDescription').Text -ceq $expected.Description -and
                    (Get-ManagerIconText ($dialog.FindName('scriptIcon'))).Text -ceq $expected.Initial) "details localize the unsaved source in $($expected.Locale)"
            }.GetNewClosure()) 'Button'
        }
        Assert-Regression ($Item.IsDirty -and $Item.Source -ceq $previewSource -and
            $editor.Text -ceq $previewSource -and $Item.Installation.Definition.Source -ceq $installedSource) 'preview leaves the editor and installed source intact'

        $model.NewScript()
        $draft = $model.SelectedScript
        $draft.Source = $draft.Source -replace '(?m)^// @name[^\r\n]*', '// @name Draft preview'
        $Item.Source = $installedSource
        $model.SelectedScript = $Item
        Set-TabWindowForeground $Context $Window
        $list = $Window.FindName('scriptList')
        [void](Send-ManagerScriptClick $list $draft)
        Wait-Regression $Context { [object]::ReferenceEquals($model.SelectedScript, $draft) } 'left click selects the draft'
        $row = Send-ManagerScriptClick $list $Item -Right
        $menu = $row.ContextMenu
        Wait-Regression $Context { $menu.IsOpen -and $menu.IsVisible } 'right click opens the installed script menu for the first time'
        Assert-Regression ($Item.IsInstalled -and !$Item.IsDirty -and
            [object]::ReferenceEquals($model.SelectedScript, $Item) -and
            [object]::ReferenceEquals($menu.Items[8].CommandParameter, $Item) -and
            $menu.Items[8].IsEnabled) 'details is enabled on first open after right-clicking a different installed script'
        $menu.IsOpen = $false
        Wait-Regression $Context { !$menu.IsVisible } 'installed script menu closes'

        $menu = Open-ManagerContextMenu $Context $Window $draft
        $model.SelectedScript = $Item
        Invoke-ManagerDetailsDialog $Context $Window $menu.Items[8] {
            param($dialog)
            Assert-Regression ($dialog.FindName('scriptName').Text -ceq 'Draft preview' -and
                !$dialog.FindName('unknownMetadataSection').IsVisible) 'context details use the row draft with an empty unknown section hidden'
        } 'Escape'

        $model.SelectedScript = $draft
        $draft.Source = '// ==UserScript=='
        $draftName = $draft.Name
        $draftCheck = {
            param($dialog)
            Assert-Regression ($dialog.FindName('scriptName').Text -ceq $draftName -and
                $dialog.FindName('invalidMetadata').IsVisible -and
                !$dialog.FindName('metadataSection').IsVisible) 'an incomplete metadata block shows a draft name and a message'
        }.GetNewClosure()
        $scriptMenu.IsSubmenuOpen = $true
        Invoke-ManagerDetailsDialog $Context $Window $detailsItem $draftCheck 'Ctrl+W'
    } finally {
        $Context.LanguageService.SetCurrentLanguage($language)
        $scriptMenu.IsSubmenuOpen = $false
        if ($null -ne $menu) { $menu.IsOpen = $false }
        if ($null -ne $draft) { [void]$model.Scripts.Remove($draft) }
        $Item.Source = $installedSource
        $model.SelectedScript = $Item
    }
}

function Test-ManagerLocalizedNames($Context, $Window, $Item) {
    $model = $Window.DataContext
    $list = $Window.FindName('scriptList')
    $repository = $Context.UserScriptService.Repository
    $token = [Threading.CancellationToken]::None
    $language = $Context.LanguageService.CurrentLanguage
    $source = $Item.Source.Replace('// @name Manager workflow', "// @name Zulu fixture`n// @name:zh-CN Alpha translated")
    $installation = Complete-UserScriptTask $Context ($repository.InstallAsync($source, $null, $false, $token)) 'install localized list fixture'
    $findLocalized = { $model.Scripts | Where-Object { $_.IsInstalled -and $_.Installation.ScriptKey.Equals($installation.ScriptKey) } }
    Wait-Regression $Context { $null -ne (& $findLocalized) } 'localized list fixture appears in the manager'
    $localized = & $findLocalized
    try {
        $Context.LanguageService.SetCurrentLanguage('en-US')
        $model.IsNameSortEnabled = $true
        Assert-Regression ($list.Items.IndexOf($Item) -lt $list.Items.IndexOf($localized)) 'initial sorting uses default script titles'
        $model.SelectedScript = $localized
        $editedSource = $source + "`n// unsaved localized fixture"
        $localized.Source = $editedSource
        $Context.LanguageService.SetCurrentLanguage('zh-CN')
        Wait-Regression $Context {
            $localized.Name -ceq 'Alpha translated' -and $localized.IconInitial -ceq 'A' -and
                $list.Items.IndexOf($localized) -lt $list.Items.IndexOf($Item)
        } 'switching language updates the title and re-sorts the open manager'
        Assert-Regression ([object]::ReferenceEquals($model.SelectedScript, $localized) -and
            $localized.IsDirty -and $localized.Source -ceq $editedSource) 'localized sorting preserves the selected script and unsaved text'

        $model.FilterText = 'translated'
        Assert-Regression ($list.Items.Count -eq 1 -and $list.Items.Contains($localized)) 'manager filters by the localized title'
        $Context.LanguageService.SetCurrentLanguage('de')
        Wait-Regression $Context { $list.Items.Count -eq 0 -and $null -eq $model.SelectedScript } 'switching to a language with no translation refreshes the open filter'
    } finally {
        $model.FilterText = ''
        $model.IsNameSortEnabled = $false
        $Context.LanguageService.SetCurrentLanguage($language)
        $localized.Source = $source
        Complete-UserScriptTask $Context ($repository.RemoveAsync($installation.ScriptKey, $token)) 'remove localized list fixture' | Out-Null
        $model.SelectedScript = $Item
    }
}

function Invoke-ManagerDeleteWithConfirmation($Context, $Window, $MenuItem, [Nullable[bool]]$Accept) {
    $model = $Window.DataContext
    $expected = [string]::Format($Context.LanguageService.GetString('userScriptManager_confirmDelete'), $model.SelectedScript.Name)
    $state = @{ Count = 0; Message = ''; Busy = $false }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(50)
    $handler = [EventHandler]({
        $dialog = @($Context.Application.Windows | Where-Object { $_ -is [CefFlashBrowser.Views.Dialogs.JsConfirmDialog] }) | Select-Object -First 1
        if ($null -ne $dialog) {
            $state.Count++
            $state.Message = $dialog.Message
            $canDelete = [Windows.Input.ICommand].GetMethod('CanExecute').Invoke($model.DeleteCommand, [object[]]@($null))
            $state.Busy = $model.IsBusy -and !$canDelete
            if ($null -eq $Accept) { $dialog.Close() }
            else { [CefFlashBrowser.Utils.DialogHelper]::SetDialogResult($dialog, $Accept) }
        }
    }.GetNewClosure())
    $timer.add_Tick($handler)
    $timer.Start()
    try {
        $owner = [Windows.Controls.ItemsControl]::ItemsControlFromItemContainer($MenuItem)
        if ($owner -is [Windows.Controls.ContextMenu]) { $owner.IsOpen = $false }
        Invoke-BrowserCommand $MenuItem.Command $MenuItem.CommandParameter
        Wait-Regression $Context { !$model.IsBusy } 'reviewed script deletion'
        Assert-Regression ($state.Count -eq 1 -and $state.Message -eq $expected) 'deletion opens exactly one localized confirmation naming the target'
        Assert-Regression ($state.Busy) 'deletion stays disabled while confirmation is open'
    } finally {
        $timer.Stop()
        $timer.remove_Tick($handler)
    }
}

function Test-ManagerListFilter($Context, $Window, $Item) {
    $model = $Window.DataContext
    $list = $Window.FindName('scriptList')
    $emptyMessage = $Window.FindName('scriptListEmptyMessage')
    $filter = $Window.FindName('scriptFilter')
    $source = $Item.Source
    $drafts = @()
    try {
        $model.SelectedScript = $Item
        $filter.Text = '  wORKFLOW  '
        Assert-Regression ($list.Items.Count -eq 1 -and [object]::ReferenceEquals($list.SelectedItem, $Item)) 'filter trims its input, matches names without case sensitivity and preserves selection'
        $Item.Source += "`n// unsaved filter fixture"
        $editedSource = $Item.Source
        $filter.Text = '1.0.0'
        Assert-Regression ($list.Items.Count -eq 0 -and $null -eq $model.SelectedScript -and
            $Item.Source -ceq $editedSource) 'a version-only query hides the script and preserves its unsaved source'
        Assert-Regression ($emptyMessage.IsVisible -and $emptyMessage.Text -ceq
            $Context.LanguageService.GetString('userScriptManager_noMatchingScripts')) 'a filter with no results shows the matching-script message'
        $filter.Text = '   '
        Assert-Regression ($list.Items.Count -eq $model.Scripts.Count -and $model.IsReorderingEnabled) 'whitespace shows the complete list and permits reordering'
        Assert-Regression (!$emptyMessage.IsVisible) 'clearing the filter hides the empty-list message'
        $filter.Text = 'workflow'
        $model.SelectedScript = $Item
        $Item.Source = $source.Replace('Manager workflow', 'Renamed filter fixture')
        Assert-Regression ($list.Items.Contains($Item)) 'unsaved name changes follow the displayed name'
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'save renamed filter fixture'
        Wait-Regression $Context { !$list.Items.Contains($Item) -and $null -eq $model.SelectedScript } 'saving a non-matching name hides and deselects that script'
        $filter.Text = 'rENAMED'
        Assert-Regression ($list.Items.Contains($Item)) 'the new name is searchable'
        $filter.Text = 'workflow'
        $repository = $Context.UserScriptService.Repository
        Complete-UserScriptTask $Context ($repository.UpdateAsync($Item.Installation.ScriptKey, $source, $null,
            [Threading.CancellationToken]::None)) 'restore the workflow script name through the repository' | Out-Null
        Wait-Regression $Context { $list.Items.Contains($Item) -and $Item.Source -ceq $source } 'an external name change reveals a newly matching script'

        $draftName = $Context.LanguageService.GetString('userScriptManager_newScript')
        $filter.Text = $draftName
        Invoke-BrowserCommand $model.NewCommand
        $drafts += $model.SelectedScript
        Assert-Regression ($filter.Text -ceq $draftName -and !$model.SelectedScript.IsInstalled -and
            $list.Items.Contains($model.SelectedScript)) 'a matching new draft is selected without clearing the filter'
        $filter.Text = 'workflow'
        Invoke-BrowserCommand $model.NewCommand
        $drafts += $model.SelectedScript
        Assert-Regression ($filter.Text.Length -eq 0 -and $list.Items.Contains($model.SelectedScript) -and
            $model.SelectedScript.Name -ceq $draftName) 'a non-matching new draft is selected in the restored list'

        $path = Join-Path $Context.TemporaryPath 'manager-filter.user.js'
        [IO.File]::WriteAllText($path, $source.Replace('Manager workflow', 'Imported filter fixture'))
        foreach ($query in @('filter fixture', 'workflow')) {
            $filter.Text = $query
            Complete-UserScriptTask $Context ($model.ImportFileAsync($path)) "import draft while filtering by $query"
            $drafts += $model.SelectedScript
            $expected = if ($query -eq 'workflow') { '' } else { $query }
            Assert-Regression ($filter.Text -ceq $expected -and $model.SelectedScript.Origin -ceq $path -and
                $list.Items.Contains($model.SelectedScript)) 'import selects its draft and clears the filter only when needed'
        }
    } finally {
        $filter.Text = ''
        foreach ($draft in $drafts) {
            [void]$model.Scripts.Remove($draft)
        }
        $model.SelectedScript = $Item
    }
}

function Test-ManagerExecutionOrder($Context, $Window, $BrowserModel) {
    $repository = $Context.UserScriptService.Repository
    $model = $Window.DataContext
    $token = [Threading.CancellationToken]::None
    $scriptSource = @'
// ==UserScript==
// @name Manager order __MARK__
// @match file:///*
// @noframes
// @grant none
// @run-at document-end
// ==/UserScript==
var root = document.documentElement;
root.setAttribute('data-manager-order', (root.getAttribute('data-manager-order') || '') + '__MARK__');
'@
    $installed = @()
    $behavior = $null
    $filter = $Window.FindName('scriptFilter')
    $sort = $Window.FindName('sortScriptsByName')
    $sortProperty = [Windows.Controls.Primitives.ToggleButton]::IsCheckedProperty
    try {
        foreach ($mark in @('A', 'B')) {
            $installed += Complete-UserScriptTask $Context ($repository.InstallAsync($scriptSource.Replace('__MARK__', $mark), $null, $true, $token)) "install order fixture $mark"
        }
        Invoke-BrowserCommand $BrowserModel.Browser.ReloadCommand
        $readOrder = "document.documentElement && document.documentElement.getAttribute('data-manager-order')"
        Wait-Regression $Context {
            (Invoke-JavaScript $Context $BrowserModel.Browser $readOrder) -ceq 'AB'
        } 'same-stage scripts execute in installation order'

        $key = $installed[1].ScriptKey
        Wait-Regression $Context { @($model.Scripts | Where-Object { $_.IsInstalled -and $_.Installation.ScriptKey.Equals($key) }).Count -eq 1 } 'manager lists the order fixture'
        $item = @($model.Scripts | Where-Object { $_.IsInstalled -and $_.Installation.ScriptKey.Equals($key) })[0]
        $menu = Open-ManagerContextMenu $Context $Window $item
        $resources = @('common_moveUp', 'common_moveDown', 'common_moveToTop', 'common_moveToBottom')
        $commands = @($model.MoveUpCommand, $model.MoveDownCommand, $model.MoveToFirstCommand, $model.MoveToLastCommand)
        for ($i = 0; $i -lt $resources.Count; $i++) {
            Assert-Regression ($menu.Items[$i].Command -eq $commands[$i] -and
                $menu.Items[$i].Header -eq $Context.LanguageService.GetString($resources[$i])) "order menu item $i binds to the manager and current language"
        }
        Wait-Regression $Context {
            $menu.Items[0].IsEnabled -and !$menu.Items[1].IsEnabled -and
                $menu.Items[2].IsEnabled -and !$menu.Items[3].IsEnabled
        } 'last installed script only offers moves toward the beginning'
        $menu.IsOpen = $false
        $list = $Window.FindName('scriptList')
        $behavior = @([Microsoft.Xaml.Behaviors.Interaction]::GetBehaviors($list) | Where-Object {
            $_ -is [CefFlashBrowser.Views.Behaviors.ListReorderBehavior]
        })[0]
        Assert-Regression ($behavior.IsDragEnabled -and [object]::ReferenceEquals($behavior.ReorderCommand, $model.ReorderCommand)) 'the manager enables list reordering and binds its persistence command'
        $first = @($model.Scripts | Where-Object { $_.IsInstalled -and $_.Installation.ScriptKey.Equals($installed[0].ScriptKey) })[0]
        $editor = $Window.FindName('sourceEditor')
        $editor.TextArea.PerformTextInput('// unsaved drag edit')
        $editedSource = $item.Source
        $filter.Text = 'Manager'
        Assert-Regression ($list.Items.Count -eq $model.Scripts.Count -and !$behavior.IsDragEnabled -and
            $null -eq (Start-ListReorderDrag $behavior $item)) 'a filter matching every script also prevents starting a drag'
        $filter.Text = 'Manager order'
        $menu = Open-ManagerContextMenu $Context $Window $item
        Assert-Regression (@($menu.Items | Where-Object { $_.Visibility -eq [Windows.Visibility]::Collapsed }).Count -eq 5 -and
            $menu.Items[5].IsEnabled -and $menu.Items[6].Visibility -eq [Windows.Visibility]::Visible -and
            $menu.Items[7].IsEnabled -and $menu.Items[8].IsEnabled) 'filtering leaves delete, update and details available'
        $menu.IsOpen = $false
        Assert-Regression ($list.Items.Count -eq 2 -and [object]::ReferenceEquals($list.Items[0], $first) -and
            [object]::ReferenceEquals($list.Items[1], $item) -and $editor.Text -ceq $editedSource -and $editor.CanUndo) 'filtered rows retain their order, selection and source edits'
        $filter.Text = ''
        $menu = Open-ManagerContextMenu $Context $Window $item
        Assert-Regression (@($menu.Items | Where-Object { $_.Visibility -eq [Windows.Visibility]::Visible }).Count -eq 9 -and
            $menu.Items[0].IsEnabled -and $behavior.IsDragEnabled) 'clearing the filter restores the move items, their separator and drag reordering'
        $menu.IsOpen = $false
        Invoke-BrowserCommand $menu.Items[0].Command
        Wait-Regression $Context { !$model.IsBusy -and $model.Scripts.IndexOf($item) -lt $model.Scripts.IndexOf($first) } 'the menu moves the script after clearing the filter'
        $snapshot = Complete-UserScriptTask $Context ($repository.GetSnapshotAsync($token)) 'read the saved menu order'
        Assert-Regression ($snapshot[$model.Scripts.IndexOf($item)].ScriptKey.Equals($item.Installation.ScriptKey) -and
            $snapshot[$model.Scripts.IndexOf($first)].ScriptKey.Equals($first.Installation.ScriptKey)) 'the menu persists the restored ordering operation'
        Invoke-BrowserCommand $model.MoveDownCommand
        Wait-Regression $Context { !$model.IsBusy -and $model.Scripts.IndexOf($item) -gt $model.Scripts.IndexOf($first) } 'restore the pre-drag order'

        $flags = [Reflection.BindingFlags]'Instance,NonPublic'
        $Window.UpdateLayout()
        $sourceRow = $list.ItemContainerGenerator.ContainerFromItem($item)
        $targetRow = $list.ItemContainerGenerator.ContainerFromItem($first)
        $toggle = Find-ManagerToggle $sourceRow
        $down = [Windows.Input.MouseButtonEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice, 0, [Windows.Input.MouseButton]::Left)
        $down.RoutedEvent = [Windows.Input.Mouse]::PreviewMouseDownEvent
        $toggle.RaiseEvent($down)
        $candidate = $behavior.GetType().GetField('_dragCandidate', $flags)
        Assert-Regression ($null -eq $candidate.GetValue($behavior)) 'pressing the enable switch does not start a drag'

        $before = $targetRow.TranslatePoint([Windows.Point]::new(65, $targetRow.ActualHeight / 4), $list)
        $over = [Windows.DragDrop]::PreviewDragOverEvent
        $drop = [Windows.DragDrop]::PreviewDropEvent
        $data = Start-ListReorderDrag $behavior $item
        $result = Invoke-ListReorderDragEvent $list $data $before $over
        Assert-Regression ($result.Effects -eq [Windows.DragDropEffects]::Move -and @(Get-ListReorderAdorners $list).Count -eq 1 -and
            $model.Scripts.IndexOf($first) -lt $model.Scripts.IndexOf($item)) 'the upper half shows an insertion line without changing script order'
        [void](Invoke-ListReorderDragEvent $list $data $before ([Windows.DragDrop]::PreviewDragLeaveEvent))
        Assert-Regression (@(Get-ListReorderAdorners $list).Count -eq 0) 'leaving the list clears the insertion line'
        [void](Invoke-ListReorderDragEvent $list $data $before $over)
        Assert-Regression ((Invoke-ListReorderDragQuery $list $true) -eq [Windows.DragAction]::Cancel -and
            @(Get-ListReorderAdorners $list).Count -eq 0 -and $model.Scripts.IndexOf($first) -lt $model.Scripts.IndexOf($item)) 'Esc clears the drop preview and preserves script order'
        Invoke-ViewCallback $behavior 'EndDrag' @()

        $data = Start-ListReorderDrag $behavior $item
        $result = Invoke-ListReorderDragEvent $list $data $before $drop
        Invoke-ViewCallback $behavior 'EndDrag' @()
        Assert-Regression ($result.Effects -eq [Windows.DragDropEffects]::Move) 'the list accepts a drop from its own drag'
        Wait-Regression $Context { !$model.IsBusy -and $model.Scripts.IndexOf($item) -eq ($model.Scripts.IndexOf($first) - 1) } 'dropping in the upper half inserts before the target'
        Assert-Regression ([object]::ReferenceEquals($model.SelectedScript, $item) -and
            $item.IsDirty -and $editor.Text -ceq $editedSource -and @(Get-ListReorderAdorners $list).Count -eq 0) 'dragging preserves selection and unsaved source and clears the insertion line'
        Assert-Regression ((Invoke-JavaScript $Context $BrowserModel.Browser $readOrder) -ceq 'AB') 'reordering does not rerun scripts in the existing document'

        $sort.SetCurrentValue($sortProperty, $true)
        Assert-Regression ($model.IsNameSortEnabled -and $list.Items.IndexOf($first) -lt $list.Items.IndexOf($item) -and
            $model.Scripts.IndexOf($item) -lt $model.Scripts.IndexOf($first) -and
            [object]::ReferenceEquals($model.SelectedScript, $item) -and $editor.Text -ceq $editedSource -and $editor.CanUndo) 'name sorting changes the view and preserves custom order, selection and unsaved edits'
        $canExecute = [Windows.Input.ICommand].GetMethod('CanExecute')
        Assert-Regression (!$behavior.IsDragEnabled -and $null -eq (Start-ListReorderDrag $behavior $item) -and
            @($commands | Where-Object { $canExecute.Invoke($_, [object[]]@($null)) }).Count -eq 0) 'name sorting disables drag and move commands'
        $menu = Open-ManagerContextMenu $Context $Window $item
        Assert-Regression (@($menu.Items | Where-Object { $_.Visibility -eq [Windows.Visibility]::Collapsed }).Count -eq 5 -and
            $menu.Items[5].IsEnabled -and $menu.Items[7].IsEnabled -and $menu.Items[8].IsEnabled) 'name sorting hides the move menu items and leaves other actions available'
        $menu.IsOpen = $false

        $filter.Text = 'Manager order'
        Assert-Regression ($list.Items.Count -eq 2 -and $list.Items.IndexOf($first) -eq 0 -and
            $list.Items.IndexOf($item) -eq 1) 'name sorting also orders filtered results'
        $draft = [CefFlashBrowser.ViewModels.UserScriptItemViewModel]::new($scriptSource.Replace('__MARK__', 'AA draft'), $null, 'Manager order AA draft', $false)
        $model.Scripts.Add($draft)
        try {
            Assert-Regression ($list.Items.Count -eq 3 -and $list.Items.IndexOf($draft) -eq 1) 'matching drafts are sorted by name with installed scripts'
        } finally {
            [void]$model.Scripts.Remove($draft)
        }
        $renamedSource = $scriptSource.Replace('Manager order __MARK__', 'Manager order Z').Replace('__MARK__', 'A')
        Complete-UserScriptTask $Context ($repository.UpdateAsync($first.Installation.ScriptKey, $renamedSource, $null, $token)) 'rename the first order fixture' | Out-Null
        Wait-Regression $Context { $list.Items.Count -eq 2 -and $list.Items.IndexOf($first) -eq 1 } 'renaming a matching script repositions it while the filter is active'
        Complete-UserScriptTask $Context ($repository.UpdateAsync($first.Installation.ScriptKey, $scriptSource.Replace('__MARK__', 'A'), $null, $token)) 'restore the first order fixture name' | Out-Null
        Wait-Regression $Context { $list.Items.IndexOf($first) -eq 0 } 'restoring the name restores the sorted position'
        $sort.SetCurrentValue($sortProperty, $false)
        Assert-Regression ($filter.Text -ceq 'Manager order' -and $list.Items.Count -eq 2 -and
            $list.Items.IndexOf($item) -eq 0 -and !$behavior.IsDragEnabled) 'turning off name sorting restores custom order within the active filter'
        $sort.SetCurrentValue($sortProperty, $true)
        $filter.Text = ''
        Assert-Regression ($list.Items.Count -eq $model.Scripts.Count -and $list.Items.IndexOf($first) -lt $list.Items.IndexOf($item) -and
            !$behavior.IsDragEnabled) 'clearing the filter retains name sorting and keeps manual reordering disabled'
        Invoke-BrowserCommand $BrowserModel.Browser.ReloadCommand
        Wait-Regression $Context {
            (Invoke-JavaScript $Context $BrowserModel.Browser $readOrder) -ceq 'BA'
        } 'same-stage scripts follow the custom order after refresh with name sorting active'
        $sort.SetCurrentValue($sortProperty, $false)
        Assert-Regression ($behavior.IsDragEnabled -and $list.Items.IndexOf($item) -lt $list.Items.IndexOf($first)) 'turning off name sorting without a filter restores custom order and drag reordering'

        $Window.UpdateLayout()
        $targetRow = $list.ItemContainerGenerator.ContainerFromItem($first)
        $after = $targetRow.TranslatePoint([Windows.Point]::new(65, $targetRow.ActualHeight * 3 / 4), $list)
        $data = Start-ListReorderDrag $behavior $item
        [void](Invoke-ListReorderDragEvent $list $data $after $drop)
        Invoke-ViewCallback $behavior 'EndDrag' @()
        Wait-Regression $Context { !$model.IsBusy -and $model.Scripts.IndexOf($item) -eq ($model.Scripts.IndexOf($first) + 1) } 'dropping in the lower half inserts after the target'

        $Window.UpdateLayout()
        $topItem = $model.Scripts[0]
        $lastRow = $list.ItemContainerGenerator.ContainerFromItem($item)
        $blank = $lastRow.TranslatePoint([Windows.Point]::new(65, $lastRow.ActualHeight + 5), $list)
        $data = Start-ListReorderDrag $behavior $topItem
        $result = Invoke-ListReorderDragEvent $list $data $blank $drop
        Invoke-ViewCallback $behavior 'EndDrag' @()
        Assert-Regression ($result.Effects -eq [Windows.DragDropEffects]::Move) 'the blank space after the last installed row accepts a drop'
        Wait-Regression $Context { !$model.IsBusy -and [object]::ReferenceEquals($list.Items[$list.Items.Count - 1], $topItem) } 'dropping in the trailing space moves the script to the end'

        $selection = $model.SelectedScript
        Invoke-BrowserCommand $model.NewCommand
        $draft = $model.SelectedScript
        try {
            $Window.UpdateLayout()
            $draftRow = $list.ItemContainerGenerator.ContainerFromItem($draft)
            $draftPoint = $draftRow.TranslatePoint([Windows.Point]::new(65, $draftRow.ActualHeight / 2), $list)
            Assert-Regression ($null -eq (Start-ListReorderDrag $behavior $draft)) 'an uninstalled draft cannot start a drag'
            $data = Start-ListReorderDrag $behavior $item
            $result = Invoke-ListReorderDragEvent $list $data $draftPoint $drop
            Assert-Regression ($result.Effects -eq [Windows.DragDropEffects]::None -and !$model.IsBusy) 'an uninstalled draft is excluded as a drop target'
        } finally {
            Invoke-ViewCallback $behavior 'EndDrag' @()
            $model.SelectedScript = $selection
            [void]$model.Scripts.Remove($draft)
        }

        foreach ($index in 1..15) {
            $installed += Complete-UserScriptTask $Context ($repository.InstallAsync($scriptSource.Replace('__MARK__', "Scroll $index"), $null, $false, $token)) "install drag overflow fixture $index"
        }
        $list.ScrollIntoView($item)
        $Window.UpdateLayout()
        $viewport = @(Find-FaviconElements $list ([Windows.Controls.ScrollContentPresenter]))[0]
        $scroll = $viewport.TemplatedParent
        $offset = $scroll.VerticalOffset
        $edge = $viewport.TranslatePoint([Windows.Point]::new(65, $viewport.ActualHeight - 5), $list)
        $data = Start-ListReorderDrag $behavior $item
        [void](Invoke-ListReorderDragEvent $list $data $edge $over)
        Wait-Regression $Context { $scroll.VerticalOffset -gt $offset } 'dragging near the bottom edge scrolls the list'
        $filter.Text = 'Manager order'
        try {
            $Window.UpdateLayout()
            $stoppedOffset = $scroll.VerticalOffset
            $elapsed = [Diagnostics.Stopwatch]::StartNew()
            Wait-Regression $Context { $elapsed.ElapsedMilliseconds -ge 350 } 'two drag-scroll intervals elapse'
            Assert-Regression (!$behavior.IsDragEnabled -and $scroll.VerticalOffset -eq $stoppedOffset -and
                @(Get-ListReorderAdorners $list).Count -eq 0 -and
                $model.Scripts.IndexOf($item) -eq ($model.Scripts.IndexOf($first) + 1)) 'starting a filter cancels the drag, stops scrolling and preserves script order'
        } finally {
            $filter.Text = ''
        }
    } finally {
        $filter.Text = ''
        $sort.SetCurrentValue($sortProperty, $false)
        if ($null -ne $behavior) { Invoke-ViewCallback $behavior 'EndDrag' @() }
        foreach ($installation in $installed) {
            Complete-UserScriptTask $Context ($repository.RemoveAsync($installation.ScriptKey, $token)) 'remove order fixture' | Out-Null
        }
    }
}

function Test-UserScriptManager($Context) {
    $window = $null
    $browserWindow = $null
    $fixture = New-Object UserScriptHttpFixture
    $iconFixture = New-Object FaviconHttpFixture
    $language = $Context.LanguageService.CurrentLanguage
    $theme = [CefFlashBrowser.Data.GlobalData]::Settings.Theme
    $originalEditorSettings = [CefFlashBrowser.Data.GlobalData]::Settings.ScriptEditorSettings
    $model = $Context.Application.Resources['Locator'].UserScriptManagerViewModel
    $source = @'
// ==UserScript==
// @name Manager workflow
// @namespace CefFlashBrowser.Regression
// @version 1.0.0
// @match file:///*
// @sandbox DOM
// @grant none
// @run-at document-end
// ==/UserScript==
document.documentElement.setAttribute('data-manager', 'saved');
'@
    try {
        [CefFlashBrowser.Services.WindowManager]::ShowUserScriptManager()
        $window = @($Context.Application.Windows | Where-Object { $_ -is [CefFlashBrowser.Views.UserScriptManager] })[0]
        Wait-Regression $Context { $window.IsLoaded -and !$model.IsBusy } 'manager initialized'
        $list = $window.FindName('scriptList')
        $filter = $window.FindName('scriptFilter')
        $emptyMessage = $window.FindName('scriptListEmptyMessage')
        $batchMenu = $window.FindName('batchUpdateMenuItem')
        Assert-Regression (!$batchMenu.IsEnabled) 'batch updates are disabled when no script is installed'
        $window.UpdateLayout()
        $messageOrigin = $emptyMessage.TranslatePoint([Windows.Point]::new(0, 0), $list)
        Assert-Regression ($emptyMessage.IsVisible -and
            [Math]::Abs($messageOrigin.X + ($emptyMessage.ActualWidth - $list.ActualWidth) / 2) -lt 1 -and
            [Math]::Abs($messageOrigin.Y + ($emptyMessage.ActualHeight - $list.ActualHeight) / 2) -lt 1) 'the empty-list message is centered in the script list'
        $noInstalledScripts = $Context.LanguageService.GetString('userScriptManager_noInstalledScripts')
        Assert-Regression ($emptyMessage.Text -ceq $noInstalledScripts) 'an empty manager shows the no-installed-scripts message'
        $filter.Text = 'missing script'
        Assert-Regression ($emptyMessage.IsVisible -and $emptyMessage.Text -ceq $noInstalledScripts) 'filtering an empty manager keeps the no-installed-scripts message'
        $nextLanguage = if ($language -eq 'en-US') { 'zh-CN' } else { 'en-US' }
        $Context.LanguageService.SetCurrentLanguage($nextLanguage)
        Wait-Regression $Context {
            $emptyMessage.Text -cne $noInstalledScripts -and $emptyMessage.Text -ceq
            $Context.LanguageService.GetString('userScriptManager_noInstalledScripts')
        } 'the visible empty-list message follows language changes'
        $Context.LanguageService.SetCurrentLanguage($language)
        $filter.Text = ''
        Test-BrowserIconStyleReuse $Context
        Test-ManagerSourceEditor $Context $window
        Test-ManagerEditorAssistance $Context $window
        Test-ManagerFindReplace $Context $window
        [CefFlashBrowser.Services.WindowManager]::ShowUserScriptManager()
        Assert-Regression (@($Context.Application.Windows | Where-Object { $_ -is [CefFlashBrowser.Views.UserScriptManager] }).Count -eq 1) 'manager entry reuses a single window'
        $gestures = @($window.InputBindings | ForEach-Object { $_.Gesture.GetDisplayStringForCulture([Globalization.CultureInfo]::InvariantCulture) })
        Assert-Regression (($gestures -join ',') -eq 'Ctrl+N,Ctrl+S,Ctrl+W,Ctrl+F,Ctrl+H') 'manager exposes new, save, close, find and replace keyboard bindings'
        Invoke-BrowserCommand $model.NewCommand $null
        $item = $model.SelectedScript
        Assert-Regression ($list.Items.Contains($item) -and !$item.IsInstalled -and
            !$emptyMessage.IsVisible) 'a visible draft hides the empty-list message'
        Assert-Regression (!$batchMenu.IsEnabled) 'an uninstalled draft does not enable batch updates'
        $editor = $window.FindName('sourceEditor')
        Test-ManagerStatusLine $Context $window
        $editor.SelectAll()
        $editor.TextArea.PerformTextInput($source)
        Send-ManagerShortcut $Context $window 0x53
        Wait-Regression $Context { !$model.IsBusy -and $item.IsInstalled -and !$item.IsDirty } 'Ctrl+S saves the latest editor text without confirmation'
        Assert-Regression ($item.IsInstalled -and !$item.IsDirty -and $item.IsEnabled) 'new script saves and enables directly'
        Assert-Regression ($batchMenu.IsEnabled) 'saving the first script enables batch updates immediately'
        $key = $item.Installation.ScriptKey
        $sourcePath = Join-Path (Join-Path $Context.TemporaryPath ('MonkeySharp\' + $key)) 'userscript.js'
        Assert-Regression ([IO.File]::ReadAllText($sourcePath) -eq $source) 'manager persists source through the shared repository'
        Test-ManagerDetails $Context $window $item
        Test-ManagerLocalizedNames $Context $window $item
        $reloadedSource = $source + "`r`n// externally reloaded source"
        [IO.File]::WriteAllText($sourcePath, $reloadedSource, (New-Object Text.UTF8Encoding($false)))
        Complete-UserScriptTask $Context ($model.ReloadAsync()) 'reload external source into the editor'
        Assert-Regression ($editor.Text -ceq $reloadedSource -and !$item.IsDirty -and !$editor.CanUndo) 'source reload updates the editor and resets undo without marking it dirty'
        $item.Source = $source
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'restore the manager workflow source'
        $browserWindow = New-RegressionWindow $Context
        $browser = $browserWindow.ViewModel.CurrentBrowser.Browser
        $browserWindow.ViewModel.CurrentBrowser.Address = $Context.AuxiliaryAddress
        Wait-Regression $Context { (Invoke-JavaScript $Context $browser "document.documentElement && document.documentElement.getAttribute('data-manager')") -eq 'saved' } 'manager-installed script executes in real CEF'
        Test-ManagerExecutionOrder $Context $window $browserWindow.ViewModel.CurrentBrowser
        Test-ManagerListFilter $Context $window $item
        $model.SelectedScript = $item
        $list = $window.FindName('scriptList')
        $list.ScrollIntoView($item)
        $list.UpdateLayout()
        $icon = @(Find-FaviconElements ($list.ItemContainerGenerator.ContainerFromItem($item)) ([CefFlashBrowser.Views.Custom.BrowserIcon]))[0]
        Assert-Regression ($icon.Width -eq 24 -and $icon.Height -eq 24) 'script list displays a 24px icon'
        Assert-Regression ($icon.Template.FindName('fallbackIcon', $icon).Visibility -eq [Windows.Visibility]::Visible -and
            (Get-ManagerIconText $icon).Text -eq 'M') 'script without an icon displays its name initial'
        foreach ($name in @('Bilibili', '哔哩哔哩')) {
            $item.Source = $source.Replace('Manager workflow', $name)
            Complete-UserScriptTask $Context ($model.SaveAsync()) "save fallback sample $name"
            $list.UpdateLayout()
            $label = Get-ManagerIconText $icon
            Assert-Regression ($label -is [Windows.Controls.TextBlock] -and $label.Text -eq $item.IconInitial -and
                $label.LayoutTransform.Value.IsIdentity -and $label.RenderTransform.Value.IsIdentity) "$name displays its initial as ordinary text without transforms"
        }
        $item.Source = $source
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'restore manager script name'
        $toggle = Find-ManagerToggle ($list.ItemContainerGenerator.ContainerFromItem($item))
        Assert-Regression ($toggle.IsChecked -and $toggle.IsEnabled) 'installed list row shows its enabled switch'
        [void][Windows.Controls.Primitives.ToggleButton].GetMethod('OnClick', [Reflection.BindingFlags]'Instance,NonPublic').Invoke($toggle, @())
        Wait-Regression $Context { !$model.IsBusy -and !$item.IsEnabled } 'list switch disables the script'
        Assert-Regression (!$toggle.IsChecked) 'switch follows committed state'
        $iconSource = $source.Replace('// @version', ('// @icon ' + $iconFixture.BaseUrl + "/a-icon.png`n// @version"))
        $item.Source = $iconSource
        Assert-Regression ([string]::IsNullOrEmpty($icon.FaviconUrl)) 'unsaved edits do not refresh the list icon'
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'save script icon metadata'
        Wait-Regression $Context {
            $image = $icon.Template.FindName('favicon', $icon)
            $icon.FaviconUrl -eq ($iconFixture.BaseUrl + '/a-icon.png') -and
                $null -ne $image.Source -and !$image.Source.IsDownloading -and
                $icon.Template.FindName('fallbackIcon', $icon).Visibility -eq [Windows.Visibility]::Collapsed
        } 'saved script icon loads in the list'
        $item.Source = $iconSource.Replace('/a-icon.png', '/missing.png').Replace('Manager workflow', '脚本图标')
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'save missing script icon'
        Wait-Regression $Context {
            $icon.HasImageFailed -and
                $icon.Template.FindName('fallbackIcon', $icon).Visibility -eq [Windows.Visibility]::Visible -and
                (Get-ManagerIconText $icon).Text -eq '脚'
        } 'failed image displays the updated script name initial'
        $item.Source = $iconSource.Replace('/a-icon.png', '/b-icon.png')
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'replace failed script icon'
        Wait-Regression $Context {
            $image = $icon.Template.FindName('favicon', $icon)
            !$icon.HasImageFailed -and $null -ne $image.Source -and !$image.Source.IsDownloading -and
                $icon.Template.FindName('fallbackIcon', $icon).Visibility -eq [Windows.Visibility]::Collapsed
        } 'valid script icon recovers after an image failure'
        $dataIconUrl = 'data:image/svg+xml,' + [Uri]::EscapeDataString(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 8"><circle cx="4" cy="4" r="4"/></svg>')
        $item.Source = $source.Replace('// @version', "// @icon64 $dataIconUrl`n// @version")
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'save inline script icon'
        Wait-Regression $Context {
            $icon.FaviconUrl -ceq $dataIconUrl -and (Test-SvgFavicon $icon)
        } 'the manager list renders an inline icon64'
        $item.Source = $source
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'remove script icon metadata'
        Wait-Regression $Context {
            $icon.Template.FindName('fallbackIcon', $icon).Visibility -eq [Windows.Visibility]::Visible -and
                (Get-ManagerIconText $icon).Text -eq 'M'
        } 'removing the icon restores the initial fallback'
        $browserWindow.ViewModel.CurrentBrowser.Address = $Context.AuxiliarySecondAddress
        Wait-Regression $Context { $browser.Title -eq 'Second auxiliary page' } 'navigate after disabling'
        Assert-Regression ($null -eq (Invoke-JavaScript $Context $browser "document.documentElement.getAttribute('data-manager')")) 'disabled manager script does not execute in next document'
        $item.Source += "`n// unsaved session draft"
        $model.NewScript()
        $draft = $model.SelectedScript
        $window.FindName('scriptFilter').Text = $draft.Name
        $model.IsNameSortEnabled = $true
        Send-ManagerShortcut $Context $window 0x57
        Wait-Regression $Context { !$window.IsVisible } 'Ctrl+W closes the manager from editor focus'
        [CefFlashBrowser.Services.WindowManager]::ShowUserScriptManager()
        $window = @($Context.Application.Windows | Where-Object { $_ -is [CefFlashBrowser.Views.UserScriptManager] })[0]
        Wait-Regression $Context { $window.IsLoaded -and !$model.IsBusy } 'manager reopened'
        $editor = $window.FindName('sourceEditor')
        Assert-Regression ($window.FindName('scriptFilter').Text.Length -eq 0 -and
            !$window.FindName('sortScriptsByName').IsChecked) 'reopening the manager resets the filter and name sort'
        Assert-Regression ([object]::ReferenceEquals($draft, $model.SelectedScript) -and $item.IsDirty -and $item.Source.Contains('unsaved session draft')) 'selection and unsaved drafts survive manager closure'
        Assert-Regression ($editor.Text -ceq $draft.Source) 'reopened editor displays the selected unsaved draft'
        $path = Join-Path $Context.TemporaryPath 'manager-import.JS'
        $minimalSource = $source -replace '(?m)^// @(match|sandbox|grant).*\r?\n', ''
        [IO.File]::WriteAllText($path, $minimalSource, (New-Object Text.UTF8Encoding($true)))
        Import-ManagerFileByDrop $Context $window $path $minimalSource
        $expected = @{
            Text = @{
                scriptName = 'Manager workflow'; scriptVersion = '1.0.0'; scriptDescription = ''; scriptAuthor = ''; scriptOrigin = $path
                scriptMatches = ''; scriptWorld = ''; scriptGrants = ''; scriptConnects = ''; scriptRequires = ''; scriptResources = ''
            }
            Initial = 'M'
        }
        Invoke-ManagerWithConfirmation $Context $window 'Close' $expected
        Assert-Regression (!$model.SelectedScript.IsInstalled -and $model.SelectedScript.Source -ceq $minimalSource) 'closing installation preserves the local draft'
        $description = ('A long description for the script installation review. ' * 90).TrimEnd()
        $missingIcon = $iconFixture.BaseUrl + '/missing.png'
        $reviewedSource = $source.Replace('// @name Manager workflow', "// @name Installation fixture`n// @name:zh-CN 脚本安装确认").Replace('// @version 1.0.0',
            "// @version 2.0.0`n// @author Local author`n// @description Default description`n// @description:zh-CN $description`n// @icon $missingIcon")
        $model.SelectedScript.Source = $reviewedSource
        $expected = @{
            Text = @{
                scriptName = '脚本安装确认'; scriptVersion = '2.0.0'; scriptDescription = $description
                scriptAuthor = 'Local author'; scriptOrigin = $path; scriptMatches = 'file:///*'
                scriptWorld = 'DOM'; scriptGrants = 'none'
            }
            IconUrl = $missingIcon; Initial = '脚'; Scrolls = $true
        }
        $Context.LanguageService.SetCurrentLanguage('zh-CN')
        Set-ManagerRegressionTheme $Context ([CefFlashBrowser.Models.Theme]::Light)
        Invoke-ManagerWithConfirmation $Context $window 'Cancel' $expected
        Assert-Regression (!$model.SelectedScript.IsInstalled -and $model.SelectedScript.Source -ceq $reviewedSource) 'cancel button preserves edited script without installing'
        Set-ManagerRegressionTheme $Context ([CefFlashBrowser.Models.Theme]::Dark)
        Invoke-ManagerWithConfirmation $Context $window 'Escape' $expected
        Assert-Regression (!$model.SelectedScript.IsInstalled -and $model.SelectedScript.Source -ceq $reviewedSource) 'Escape preserves edited script without installing'
        Invoke-ManagerWithConfirmation $Context $window 'Install' $expected
        Assert-Regression ($model.SelectedScript.IsInstalled -and $model.SelectedScript.Installation.Definition.Source -ceq $reviewedSource) 'install button commits the reviewed local source'
        $Context.LanguageService.SetCurrentLanguage($language)
        Set-ManagerRegressionTheme $Context $theme

        $url = $fixture.BaseUrl + '/manager.user.js'
        $dependency = $fixture.BaseUrl + '/dependency.js'
        $secondDependency = $fixture.BaseUrl + '/blocked.js'
        $resource = $fixture.BaseUrl + '/resource.txt'
        $secondResource = $fixture.BaseUrl + '/blocked.png'
        $metadata = @"
// @grant GM_getValue
// @grant GM_setValue
// @include https://fixture.invalid/*
// @inject-into content
// @icon64 /blocked.png
// @connect 127.0.0.1
// @connect localhost
// @require $dependency
// @require $secondDependency
// @resource fixture $resource
// @resource second $secondResource
"@
        $fixture.ScriptSource = $source.Replace('// @grant none', $metadata)
        Complete-UserScriptTask $Context ($model.ImportUrlAsync($url)) 'download URL draft'
        Assert-Regression (!$model.SelectedScript.IsInstalled -and $fixture.RequestsFor('/manager.user.js') -eq 1) 'URL download produces a pending draft'
        $expected = @{
            Text = @{
                scriptName = 'Manager workflow'
                scriptOrigin = $url
                scriptMatches = "file:///*`r`nhttps://fixture.invalid/*"
                scriptWorld = "DOM`r`ncontent"
                scriptGrants = "GM_getValue`r`nGM_setValue"
                scriptConnects = "127.0.0.1`r`nlocalhost"
                scriptRequires = "$dependency`r`n$secondDependency"
                scriptResources = "fixture $resource`r`nsecond $secondResource"
            }
            IconUrl = $fixture.BaseUrl + '/blocked.png'; IconReady = $true
        }
        Invoke-ManagerWithConfirmation $Context $window 'Enter' $expected
        Assert-Regression ($model.SelectedScript.IsInstalled -and $model.SelectedScript.Installation.Definition.Source -ceq $fixture.ScriptSource -and
            $fixture.RequestsFor('/manager.user.js') -eq 1) 'Enter installs the reviewed URL source without another source request'
        $model.SelectedScript.Source += "`n// exported draft"
        $export = Join-Path $Context.TemporaryPath 'manager-export.user.js'
        Complete-UserScriptTask $Context ($model.ExportAsync($export)) 'export current draft'
        Assert-Regression ([IO.File]::ReadAllText($export) -eq $model.SelectedScript.Source) 'export includes current unsaved source'
        $previousSelection = $model.SelectedScript
        $countBeforeDelete = $model.Scripts.Count
        $model.NewScript()
        $deleteTarget = $model.SelectedScript
        $deleteTarget.Source = $source.Replace('Manager workflow', 'Delete target')
        Complete-UserScriptTask $Context ($model.SaveAsync()) 'install deletion fixture'
        $deletePath = Join-Path (Join-Path $Context.TemporaryPath ('MonkeySharp\' + $deleteTarget.Installation.ScriptKey)) 'userscript.js'
        $deleteTarget.Source += "`n// keep until approved"
        $model.NewScript()
        $deleteDraft = $model.SelectedScript
        $draftSource = $deleteDraft.Source
        $model.SelectedScript = $previousSelection
        $menu = Open-ManagerContextMenu $Context $window $deleteTarget
        Invoke-ManagerDeleteWithConfirmation $Context $window $menu.Items[5] $false
        Assert-Regression ($model.Scripts.Contains($deleteTarget) -and $deleteTarget.Source.EndsWith('keep until approved') -and
            [IO.File]::Exists($deletePath)) 'declined context deletion preserves installed source and unsaved edits'
        $topDelete = @($window.Content.Children[0].Items | ForEach-Object { $_.Items } |
            Where-Object { $_ -is [Windows.Controls.MenuItem] -and $_.Command -eq $model.DeleteCommand })[0]
        Invoke-ManagerDeleteWithConfirmation $Context $window $topDelete $null
        Assert-Regression ($model.Scripts.Contains($deleteTarget) -and [IO.File]::Exists($deletePath)) 'closing the top-menu confirmation cancels deletion'
        $menu = Open-ManagerContextMenu $Context $window $deleteTarget
        Invoke-ManagerDeleteWithConfirmation $Context $window $menu.Items[5] $true
        Assert-Regression (!$model.Scripts.Contains($deleteTarget) -and ![IO.File]::Exists($deletePath) -and
            $model.Scripts.Contains($previousSelection) -and $model.Scripts.Count -eq $countBeforeDelete + 1) 'approved context deletion removes only the right-clicked script without retaining its dirty draft'
        $model.SelectedScript = $previousSelection
        $menu = Open-ManagerContextMenu $Context $window $deleteDraft
        Invoke-ManagerDeleteWithConfirmation $Context $window $menu.Items[5] $false
        Assert-Regression ($model.Scripts.Contains($deleteDraft) -and $deleteDraft.Source -eq $draftSource) 'declined draft deletion preserves its source'
        Invoke-ManagerDeleteWithConfirmation $Context $window $topDelete $true
        Assert-Regression (!$model.Scripts.Contains($deleteDraft) -and $model.Scripts.Count -eq $countBeforeDelete) 'approved top-menu deletion removes the draft'
        Assert-Regression ($null -eq $window.FindName('scriptList').ContextMenu) 'blank script-list space has no deletion menu'
        $model.SelectedScript = $previousSelection
        $searchAutomationNames = @{
            closeSearchButton = 'Close'
            searchText = 'Find'
            findPrevious = 'PreviousMatch'
            findNext = 'NextMatch'
            matchCase = 'MatchCase'
            replacementText = 'Replace'
            replaceCurrent = 'ReplaceCurrent'
        }
        foreach ($locale in @('en-US', 'zh-CN', 'zh-TW', 'de', 'fr-FR', 'it', 'ja', 'ko', 'ru')) {
            $Context.LanguageService.SetCurrentLanguage($locale)
            Wait-Regression $Context { $window.Title -eq $Context.LanguageService.GetString('userScriptManager_title') } "manager language ($locale)"
            Assert-Regression (![string]::IsNullOrEmpty($window.Title)) 'manager title is localized in every supported language'
            $replaceMenu = $window.FindName('replaceMenuItem')
            $replaceMenu.Command.Execute($null, $replaceMenu.CommandTarget)
            $searchInput = $window.FindName('searchText')
            $replaceAllLabel = $window.FindName('replaceAll').Content
            Assert-Regression ([HandyControl.Controls.InfoElement]::GetPlaceholder($searchInput) -ceq $Context.LanguageService.GetString('common_find') -and
                $replaceMenu.Header -ceq $Context.LanguageService.GetString('userScriptManager_replace') -and
                $window.FindName('matchCase').Content -ceq $Context.LanguageService.GetString('userScriptManager_matchCase') -and
                $window.FindName('replaceCurrent').ToolTip -ceq $Context.LanguageService.GetString('userScriptManager_replaceCurrent') -and
                $replaceAllLabel -ceq $Context.LanguageService.GetString('userScriptManager_replaceAll')) "search toolbar and menu localize in $locale"
            foreach ($controlName in $searchAutomationNames.Keys) {
                $control = $window.FindName($controlName)
                Assert-Regression ([Windows.Automation.AutomationProperties]::GetName($control) -ceq $searchAutomationNames[$controlName]) "automation name for $controlName stays fixed in $locale"
            }
            $editorMenu = Open-ManagerEditorContextMenu $Context $window
            $editorMenuItems = @($editorMenu.Items | Where-Object { $_ -is [Windows.Controls.MenuItem] })
            $editorMenuKeys = @('common_undo', 'common_redo', 'common_cut', 'common_copy', 'common_paste', 'common_selectAll')
            for ($index = 0; $index -lt $editorMenuKeys.Count; $index++) {
                Assert-Regression ($editorMenuItems[$index].Header -eq $Context.LanguageService.GetString($editorMenuKeys[$index])) "editor context menu localizes $($editorMenuKeys[$index]) in $locale"
            }
            $editorMenu.IsOpen = $false
            $menu = Open-ManagerContextMenu $Context $window $previousSelection
            Invoke-ManagerDeleteWithConfirmation $Context $window $menu.Items[5] $false
        }
        $Context.LanguageService.SetCurrentLanguage('zh-CN')
        $model.SelectedScript = $item
        $item.Source = $source + "`r`n// https://example.invalid/icon.png`r`n" + ((1..60 | ForEach-Object { "const value$_ = 42; // readable code with a long comment " + ('x' * 100) }) -join "`r`n")
        Wait-Regression $Context { $editor.Text -ceq $item.Source } 'theme fixture source is displayed'
        Test-ManagerSearchAppearance $Context $window
        Test-ManagerEditorWheel $Context $window $editor
        $editor.CaretOffset = $editor.Text.Length
        $editor.TextArea.PerformTextInput("`r`n// theme draft")
        $editor.Select(10, 12)
        $editor.ScrollToVerticalOffset(25)
        $editor.ScrollToHorizontalOffset(16)
        $window.UpdateLayout()
        $scrollViewer = $editor.Template.FindName('PART_ScrollViewer', $editor)
        Assert-Regression ($scrollViewer.ComputedVerticalScrollBarVisibility -eq [Windows.Visibility]::Visible -and
            $scrollViewer.ComputedHorizontalScrollBarVisibility -eq [Windows.Visibility]::Visible) 'long source exposes both editor scrollbars'
        $editorState = @{
            Document = $editor.Document; Source = $item.Source; Dirty = $item.IsDirty
            Caret = $editor.CaretOffset; SelectionStart = $editor.SelectionStart; SelectionLength = $editor.SelectionLength
            VerticalOffset = $editor.VerticalOffset; HorizontalOffset = $editor.HorizontalOffset
        }
        $sharedHighlighting = [ICSharpCode.AvalonEdit.Highlighting.HighlightingManager]::Instance.GetDefinition('JavaScript')
        $sharedKeyword = $sharedHighlighting.GetNamedColor('JavaScriptKeyWords').Foreground.GetColor($null)
        $themeKeywords = @{}
        foreach ($appearance in @([CefFlashBrowser.Models.Theme]::Light, [CefFlashBrowser.Models.Theme]::Dark, [CefFlashBrowser.Models.Theme]::Light)) {
            Set-ManagerRegressionTheme $Context $appearance
            $frame = New-Object Windows.Threading.DispatcherFrame
            [void]$Context.Application.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::ApplicationIdle,
                [Action]({ $frame.Continue = $false }.GetNewClosure()))
            [Windows.Threading.Dispatcher]::PushFrame($frame)
            $window.UpdateLayout()
            Assert-Regression ([object]::ReferenceEquals($editorState.Document, $editor.Document) -and
                $editorState.Source -ceq $item.Source -and $editorState.Dirty -eq $item.IsDirty -and
                $editorState.Caret -eq $editor.CaretOffset -and $editorState.SelectionStart -eq $editor.SelectionStart -and
                $editorState.SelectionLength -eq $editor.SelectionLength -and $editor.Document.UndoStack.CanUndo -and
                [Math]::Abs($editorState.VerticalOffset - $editor.VerticalOffset) -lt 1 -and
                [Math]::Abs($editorState.HorizontalOffset - $editor.HorizontalOffset) -lt 1) "editor preserves draft, caret, selection, scrolling and undo across $appearance theme changes"
            Assert-Regression ($editor.Background.Color -eq $window.FindResource('RegionBrush').Color -and
                $editor.Foreground.Color -eq $window.FindResource('PrimaryTextBrush').Color -and
                $editor.BorderBrush.Color -eq $window.FindResource('BorderBrush').Color -and
                $editor.TextArea.Caret.CaretBrush.Color -eq $editor.Foreground.Color) "editor surfaces and caret follow the $appearance theme"
            foreach ($color in @($editor.SyntaxHighlighting.NamedHighlightingColors)) {
                Assert-Regression ((Get-ManagerColorContrast $color.Foreground.GetColor($null) $editor.Background.Color) -ge 4.5) "$appearance syntax color $($color.Name) has readable contrast"
            }
            Assert-Regression ((Get-ManagerColorContrast $editor.LineNumbersForeground.Color $editor.Background.Color) -ge 4.5 -and
                (Get-ManagerColorContrast $editor.TextArea.SelectionForeground.Color $editor.TextArea.SelectionBrush.Color) -ge 4.5) "$appearance line numbers and selected text have readable contrast"
            $editor.TextArea.TextView.EnsureVisualLines()
            $linkElements = @($editor.TextArea.TextView.VisualLines | ForEach-Object { $_.Elements } |
                Where-Object { $_ -is [ICSharpCode.AvalonEdit.Rendering.VisualLineLinkText] })
            Assert-Regression ($linkElements.Count -ge 1 -and $editor.Options.EnableHyperlinks) "$appearance editor recognizes web links"
            Assert-Regression ((Get-ManagerColorContrast $editor.TextArea.TextView.LinkTextForegroundBrush.Color $editor.Background.Color) -ge 4.5) "$appearance link text has readable contrast"
            $themeKeywords[$appearance.ToString()] = $editor.SyntaxHighlighting.GetNamedColor('JavaScriptKeyWords').Foreground.GetColor($null)
            $newEditor = New-Object CefFlashBrowser.Views.Custom.ScriptEditor
            Assert-Regression ($newEditor.Background.Color -eq $editor.Background.Color -and
                $newEditor.TextArea.TextView.LinkTextForegroundBrush.Color -eq $editor.TextArea.TextView.LinkTextForegroundBrush.Color -and
                $newEditor.SyntaxHighlighting.GetNamedColor('JavaScriptKeyWords').Foreground.GetColor($null) -eq $themeKeywords[$appearance.ToString()]) "new editors initialize with the current $appearance theme"
            $editorMenu = Open-ManagerEditorContextMenu $Context $window
            Assert-Regression ((Get-ManagerColorContrast $editorMenu.Items[0].Foreground.Color $editorMenu.Background.Color) -ge 4.5 -and
                (Get-ManagerColorContrast $editorMenu.Background.Color $editor.Background.Color) -lt 2) "editor context menu follows the $appearance theme with readable text"
            $editorMenu.IsOpen = $false
            $menu = Open-ManagerContextMenu $Context $window $item
            Invoke-ManagerDeleteWithConfirmation $Context $window $menu.Items[5] $false
            $list = $window.FindName('scriptList')
            $list.ScrollIntoView($item)
            $list.UpdateLayout()
            $icon = @(Find-FaviconElements ($list.ItemContainerGenerator.ContainerFromItem($item)) ([CefFlashBrowser.Views.Custom.BrowserIcon]))[0]
            $textBrush = $window.FindResource('PrimaryTextBrush')
            $content = $icon.Template.FindName('customIcon', $icon)
            $background = @(Find-FaviconElements $content ([Windows.Controls.Border]))[0]
            Assert-Regression ((Get-ManagerIconText $icon).Foreground.Color -eq $textBrush.Color -and
                $background.Background.Color -eq $textBrush.Color) "script fallback follows the $appearance theme"
            $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap(1000, 650, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
            $bitmap.Render($window)
            $encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
            $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
            $capturePath = Join-Path ([IO.Path]::GetTempPath()) ("cfb-manager-$appearance-$($Context.Platform).png")
            $stream = [IO.File]::Create($capturePath)
            try { $encoder.Save($stream) } finally { $stream.Dispose() }
            Assert-Regression ($null -ne $window.Background) "manager renders with $appearance theme"
        }
        Assert-Regression ($themeKeywords.Light -ne $themeKeywords.Dark -and
            $sharedHighlighting.GetNamedColor('JavaScriptKeyWords').Foreground.GetColor($null) -eq $sharedKeyword) 'theme changes recolor the editor without changing shared highlighting'
        [void]$editor.Undo()
        Assert-Regression (!$item.Source.EndsWith('// theme draft')) 'undo history still works after repeated theme changes'
        [void]$editor.Redo()
        Assert-Regression ($item.Source.EndsWith('// theme draft')) 'redo history still works after repeated theme changes'
        Test-WebUserScriptInstallation $Context $browserWindow $window $fixture
        Test-ManagerEditorSettings $Context $window

        $saved = [CefFlashBrowser.Data.GlobalData]::Settings.ScriptEditorSettings
        $window.Close()
        $window = $null
        [CefFlashBrowser.Data.GlobalData]::InitSettings()
        [CefFlashBrowser.Services.WindowManager]::ShowUserScriptManager()
        $window = @($Context.Application.Windows | Where-Object { $_ -is [CefFlashBrowser.Views.UserScriptManager] })[0]
        Wait-Regression $Context { $window.IsLoaded -and !$model.IsBusy } 'manager reopens from disk-backed settings'
        $editor = $window.FindName('sourceEditor')
        Assert-Regression ($editor.FontFamily.Source -ceq $saved.FontFamily -and $editor.FontSize -eq 18 -and
            $editor.Options.IndentationSize -eq 4 -and !$editor.Options.ConvertTabsToSpaces -and
            !$editor.ShowLineNumbers -and $editor.WordWrap) 'all editor preferences survive reloading settings and reopening the manager'

        $savedFamily = $editor.FontFamily
        $originalUICulture = [Threading.Thread]::CurrentThread.CurrentUICulture
        try {
            foreach ($locale in @('zh-CN', 'en-US')) {
                [Threading.Thread]::CurrentThread.CurrentUICulture = [Globalization.CultureInfo]::GetCultureInfo($locale)
                $displayName = $null
                [void]$savedFamily.FamilyNames.TryGetValue([Windows.Markup.XmlLanguage]::GetLanguage($locale), [ref]$displayName)
                Invoke-ManagerEditorSettings $Context $window ({
                    param($dialog)
                    $picker = $dialog.FindName('fontFamilyBox')
                    Assert-Regression ($picker.SelectedValue -ceq $saved.FontFamily) "editor settings restores the saved font in $locale"
                    if ($displayName) {
                        Assert-Regression ($picker.SelectedItem.DisplayName -ceq $displayName) "saved font displays its $locale name"
                    }
                    $dialog.FindName('cancelButton').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                }.GetNewClosure())
            }
        } finally {
            [Threading.Thread]::CurrentThread.CurrentUICulture = $originalUICulture
        }

        Invoke-ManagerEditorSettings $Context $window ({
            param($dialog)
            $dialog.FindName('fontFamilyBox').SelectedValue = $originalEditorSettings.FontFamily
            $dialog.FindName('fontSizeBox').Value = $originalEditorSettings.FontSize
            $dialog.FindName('indentationBox').SelectedItem = $dialog.FindName('spacesOption')
            $dialog.FindName('tabWidthBox').Value = $originalEditorSettings.TabWidth
            $dialog.FindName('lineNumbersBox').IsChecked = $originalEditorSettings.ShowLineNumbers
            $dialog.FindName('wordWrapBox').IsChecked = $false
            $dialog.FindName('okButton').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        }.GetNewClosure())
        Assert-Regression (!$editor.WordWrap -and
            $editor.HorizontalScrollBarVisibility -eq [Windows.Controls.ScrollBarVisibility]::Auto) 'turning off word wrap restores horizontal scrolling'
        Test-ManagerBatchUpdate $Context $window
    } finally {
        if ($null -ne $browserWindow) { $browserWindow.ForceCloseWindow() }
        if ($null -ne $window) { $window.Close() }
        $model.Close()
        foreach ($item in @($model.Scripts)) {
            if ($item.IsInstalled) {
                Complete-UserScriptTask $Context ($Context.UserScriptService.Repository.RemoveAsync($item.Installation.ScriptKey, [Threading.CancellationToken]::None)) 'remove manager fixture' | Out-Null
            }
        }
        $model.Scripts.Clear()
        $model.SelectedScript = $null
        $fixture.Dispose()
        $iconFixture.Dispose()
        $Context.LanguageService.SetCurrentLanguage($language)
        Set-ManagerRegressionTheme $Context $theme
        if (![object]::ReferenceEquals($originalEditorSettings, [CefFlashBrowser.Data.GlobalData]::Settings.ScriptEditorSettings)) {
            [CefFlashBrowser.Data.GlobalData]::Settings.ScriptEditorSettings = $originalEditorSettings
            [void][CefFlashBrowser.Data.GlobalData]::SaveSettings()
        }
    }
}
