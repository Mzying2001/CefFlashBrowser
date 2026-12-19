function Open-ManagerEditorContextMenu($Context, $Window) {
    Set-TabWindowForeground $Context $Window
    $editor = $Window.FindName('sourceEditor')
    [void]$editor.Focus()
    Wait-Regression $Context { $editor.TextArea.IsKeyboardFocusWithin } 'editor focus before opening its context menu'
    [RegressionKeyboard]::PressKey(0x5D)
    Wait-Regression $Context { $editor.ContextMenu.IsOpen } 'editor context menu opens through native context-menu input'
    return $editor.ContextMenu
}

function Invoke-ManagerEditorSettings($Context, $Window, [scriptblock]$Check) {
    $menu = $Window.FindName('editorSettingsMenuItem')
    Assert-Regression ($menu.IsEnabled -and
        $menu.Header -ceq $Context.LanguageService.GetString('scriptEditorSettings_menu')) 'editor settings menu is available and localized'
    $state = @{ Opened = $false; Failure = $null }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(50)
    $handler = [EventHandler]({
        $dialog = $Context.Application.Windows | Where-Object {
            $_.IsVisible -and $_ -is [CefFlashBrowser.Views.Dialogs.EditorSettingsDialog]
        } | Select-Object -First 1
        if ($null -eq $dialog) { return }

        $timer.Stop()
        $state.Opened = $true
        try {
            Assert-Regression ([object]::ReferenceEquals($dialog.Owner, $Window)) 'editor settings opens with the manager as owner'
            & $Check $dialog
            Assert-Regression (!$dialog.IsVisible) 'editor settings dialog closes after dismissal'
        } catch {
            $state.Failure = $_
        } finally {
            if ($dialog.IsVisible) { $dialog.Close() }
        }
    }.GetNewClosure())

    $timer.add_Tick($handler)
    $timer.Start()
    try {
        $menu.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.MenuItem]::ClickEvent))
        if ($null -ne $state.Failure) { throw $state.Failure }
        Assert-Regression ($state.Opened) 'editor settings menu opens its dialog'
    } finally {
        $timer.Stop()
        $timer.remove_Tick($handler)
    }
}

function Test-ManagerEditorSettings($Context, $Window) {
    $model = $Window.DataContext
    $editor = $Window.FindName('sourceEditor')
    $original = [CefFlashBrowser.Data.GlobalData]::Settings.ScriptEditorSettings
    $previousSelection = $model.SelectedScript
    $model.SelectedScript = $null

    Invoke-ManagerEditorSettings $Context $Window {
        param($dialog)
        $dialog.FindName('fontSizeBox').Value = 72
        $dialog.FindName('cancelButton').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    }
    Assert-Regression ([object]::ReferenceEquals($original, [CefFlashBrowser.Data.GlobalData]::Settings.ScriptEditorSettings) -and
        $editor.FontSize -eq $original.FontSize) 'cancel keeps settings while no script is selected'

    $model.NewScript()
    $draft = $model.SelectedScript
    $editor.CaretOffset = $editor.Text.Length
    $editor.TextArea.PerformTextInput("// draft with an existing tab: `t")
    $editor.Select(2, 5)
    $document = $editor.Document
    $source = $draft.Source
    $dirty = $draft.IsDirty
    $alternateFonts = [Windows.Media.Fonts]::SystemFontFamilies |
        Where-Object { $_.Source -ne $editor.FontFamily.Source }
    $fontName = $alternateFonts | Where-Object Source -eq 'Microsoft YaHei' | Select-Object -First 1 -ExpandProperty Source
    if (!$fontName) { $fontName = $alternateFonts | Select-Object -First 1 -ExpandProperty Source }
    Assert-Regression ($null -ne $fontName) 'an alternate system font is available'

    Invoke-ManagerEditorSettings $Context $Window ({
        param($dialog)
        $size = $dialog.FindName('fontSizeBox')
        $width = $dialog.FindName('tabWidthBox')
        $sizeInput = $size.Template.FindName('PART_TextBox', $size)
        $widthInput = $width.Template.FindName('PART_TextBox', $width)
        $ok = $dialog.FindName('okButton')
        $validation = $dialog.FindName('validationMessage')
        Assert-Regression ($size.Value -eq $original.FontSize -and $width.Value -eq $original.TabWidth) 'editor settings shows current values'
        $size.Value = 72
        [HandyControl.Interactivity.ControlCommands]::Prev.Execute($null, $size)
        $width.Value = 1
        [HandyControl.Interactivity.ControlCommands]::Next.Execute($null, $width)
        Assert-Regression ($size.Value -eq 72 -and $width.Value -eq 1) 'numeric steppers stay within editor setting limits'
        $sizeInput.Text = '73'
        $ok.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        Assert-Regression ($dialog.IsVisible -and $validation.Text -ceq
            $Context.LanguageService.GetString('scriptEditorSettings_invalidFontSize')) 'invalid font size leaves the dialog open'
        $sizeInput.Text = '18'
        $widthInput.Text = '0'
        $ok.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        Assert-Regression ($dialog.IsVisible -and $validation.Text -ceq
            $Context.LanguageService.GetString('scriptEditorSettings_invalidTabWidth')) 'invalid tab width leaves the dialog open'

        $widthInput.Text = '3'
        $key = [Windows.Input.KeyEventArgs]::new([Windows.Input.Keyboard]::PrimaryDevice,
            [Windows.PresentationSource]::FromVisual($widthInput), 0, [Windows.Input.Key]::Up)
        $key.RoutedEvent = [Windows.Input.Keyboard]::PreviewKeyDownEvent
        $widthInput.RaiseEvent($key)
        [void]$ok.Focus()
        Assert-Regression ($width.Value -eq 4 -and $widthInput.Text -ceq '4') 'keyboard stepping updates the displayed value and survives losing focus'
        $dialog.FindName('fontFamilyBox').SelectedValue = $fontName
        $dialog.FindName('indentationBox').SelectedItem = $dialog.FindName('tabsOption')
        $dialog.FindName('lineNumbersBox').IsChecked = $false
        $dialog.FindName('wordWrapBox').IsChecked = $true
        $ok.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    }.GetNewClosure())

    Assert-Regression ($editor.FontFamily.Source -ceq $fontName -and $editor.FontSize -eq 18 -and
        $editor.Options.IndentationSize -eq 4 -and !$editor.Options.ConvertTabsToSpaces -and
        !$editor.ShowLineNumbers -and $editor.WordWrap) 'confirmed editor settings apply immediately'
    Assert-Regression ([object]::ReferenceEquals($document, $editor.Document) -and $draft.Source -ceq $source -and
        $dirty -eq $draft.IsDirty -and $editor.SelectionStart -eq 2 -and $editor.SelectionLength -eq 5 -and
        $document.UndoStack.CanUndo) 'setting changes preserve the current draft, selection and undo history'

    Set-TabWindowForeground $Context $Window
    Wait-Regression $Context { $editor.TextArea.IsKeyboardFocusWithin -or $editor.TextArea.Focus() } 'editor receives keyboard input after settings close'
    $editor.Select(0, 0)
    $editor.CaretOffset = 0
    [RegressionKeyboard]::PressKey(0x09)
    Wait-Regression $Context { $draft.Source -ceq ("`t" + $source) } 'Tab inserts one literal tab with tabs selected'

    $model.NewScript()
    Assert-Regression ($model.SelectedScript.Source.Contains("`r`n`t'use strict';`r`n")) 'new scripts use the current indentation preference'
    [void]$model.Scripts.Remove($draft)
    [void]$model.Scripts.Remove($model.SelectedScript)
    $model.SelectedScript = $previousSelection
}

function Test-ManagerStatusLine($Context, $Window) {
    $model = $Window.DataContext
    $editor = $Window.FindName('sourceEditor')
    $statusBar = $Window.Content.Children | Where-Object { $_ -is [Windows.Controls.Primitives.StatusBar] }
    $statusText = $statusBar.Items[0]

    $editor.SelectAll()
    $editor.TextArea.PerformTextInput('invalid metadata')
    Complete-UserScriptTask $Context ($model.SaveAsync()) 'save a draft without metadata'
    Assert-Regression ($statusText.Text -ceq $Context.LanguageService.GetString('userScriptManager_invalidMetadata')) 'status bar displays the invalid metadata message'
    $Window.UpdateLayout()
    $singleLineHeight = $statusBar.ActualHeight

    $editor.Document.Remove(0, $editor.Document.TextLength)
    Complete-UserScriptTask $Context ($model.SaveAsync()) 'save an empty draft'
    $Window.UpdateLayout()
    Assert-Regression ($statusText.Text.Contains('source')) 'empty draft status keeps the error parameter'
    Assert-Regression ($statusBar.ActualHeight -eq $singleLineHeight) 'empty draft error fits on one status bar line'
}

function Test-ManagerSourceEditor($Context, $Window) {
    $model = $Window.DataContext
    $editor = $Window.FindName('sourceEditor')
    $previousSelection = $model.SelectedScript
    $first = $null
    $second = $null
    $clipboardCaptured = $false
    try {
        $model.SelectedScript = $null
        Wait-Regression $Context { !$editor.IsEnabled -and $editor.Text -eq '' } 'empty script selection clears and disables the editor'
        Assert-Regression ($editor -is [ICSharpCode.AvalonEdit.TextEditor] -and $editor.ShowLineNumbers -and !$editor.WordWrap) 'manager uses AvalonEdit with line numbers and unwrapped source'
        Assert-Regression ($editor.Options.IndentationSize -eq 2 -and $editor.Options.ConvertTabsToSpaces) 'editor defaults to two-space indentation'
        $model.NewScript()
        $first = $model.SelectedScript
        Assert-Regression ($first.Source.Contains("`r`n  'use strict';`r`n")) 'new script template uses two-space indentation'
        $sample = "const answer = 42;`r`n// 中文 comment`r`n`tlet value = `"text`";"
        $first.Source = $sample
        Wait-Regression $Context { $editor.IsEnabled -and $editor.Text -ceq $sample } 'editor displays the source with its original tabs and newlines'
        $highlighter = New-Object ICSharpCode.AvalonEdit.Highlighting.DocumentHighlighter($editor.Document, $editor.SyntaxHighlighting)
        try {
            $colors = @(1..3 | ForEach-Object { $highlighter.HighlightLine($_).Sections | ForEach-Object { $_.Color.Name } })
            foreach ($name in @('JavaScriptKeyWords', 'Digits', 'Comment', 'String')) {
                Assert-Regression ($colors -contains $name) "JavaScript highlights $name tokens"
            }
        } finally {
            $highlighter.Dispose()
        }
        $shared = [ICSharpCode.AvalonEdit.Highlighting.HighlightingManager]::Instance.GetDefinition('JavaScript')
        $other = New-Object CefFlashBrowser.Views.Custom.ScriptEditor
        Assert-Regression (![object]::ReferenceEquals($shared, $editor.SyntaxHighlighting) -and
            ![object]::ReferenceEquals($other.SyntaxHighlighting, $editor.SyntaxHighlighting)) 'editors own independent JavaScript color definitions'
        $editor.CaretOffset = $editor.Text.Length
        $suffix = "`r`n// typed draft"
        $editor.TextArea.PerformTextInput($suffix)
        Assert-Regression ($first.Source -ceq ($sample + $suffix) -and $editor.CaretOffset -eq $editor.Text.Length -and
            $editor.Document.UndoStack.CanUndo) 'typing updates the draft immediately without resetting caret or undo'
        $editMenu = $Window.Content.Children[0].Items[1]
        $wrongTargets = @($editMenu.Items | Where-Object {
            $_ -is [Windows.Controls.MenuItem] -and ![object]::ReferenceEquals($_.CommandTarget, $editor.TextArea)
        })
        Assert-Regression ($wrongTargets.Count -eq 0) 'edit menu routes commands to the AvalonEdit text area'
        $editMenu.Items[0].Command.Execute($null, $editMenu.Items[0].CommandTarget)
        Assert-Regression ($first.Source -ceq $sample) 'edit menu undo restores the previous draft'
        $editMenu.Items[1].Command.Execute($null, $editMenu.Items[1].CommandTarget)
        Assert-Regression ($first.Source -ceq ($sample + $suffix)) 'edit menu redo restores the typed draft'
        Send-ManagerShortcut $Context $Window 0x5A
        Wait-Regression $Context { $first.Source -ceq $sample } 'Ctrl+Z reaches AvalonEdit undo'
        Send-ManagerShortcut $Context $Window 0x59
        Wait-Regression $Context { $first.Source -ceq ($sample + $suffix) } 'Ctrl+Y reaches AvalonEdit redo'
        $indentOffset = $editor.Document.GetLineByNumber(4).Offset
        $editor.CaretOffset = $indentOffset
        [RegressionKeyboard]::PressKey(0x09)
        Wait-Regression $Context { $first.Source -ceq ($sample + $suffix).Insert($indentOffset, '  ') } 'Tab inserts two spaces at the start of the line'
        Assert-Regression ($editor.TextArea.IsKeyboardFocusWithin) 'tab indentation retains editor focus'
        $clipboard = [UserScriptClipboardProbe]::Capture()
        $clipboardCaptured = $true
        $editor.Select(0, 5)
        $editMenu.Items[4].Command.Execute($null, $editMenu.Items[4].CommandTarget)
        Assert-Regression ([Windows.Clipboard]::GetText() -ceq 'const') 'copy menu copies the editor selection'
        $editMenu.Items[3].Command.Execute($null, $editMenu.Items[3].CommandTarget)
        Assert-Regression (!$first.Source.StartsWith('const')) 'cut menu updates the bound draft'
        $editMenu.Items[5].Command.Execute($null, $editMenu.Items[5].CommandTarget)
        Assert-Regression ($first.Source.StartsWith('const')) 'paste menu updates the bound draft'
        $editMenu.Items[6].Command.Execute($null, $editMenu.Items[6].CommandTarget)
        Assert-Regression ($editor.SelectionLength -eq $editor.Text.Length) 'select-all menu selects the full document'
        $editor.Select(0, 5)
        $contextMenu = Open-ManagerEditorContextMenu $Context $Window
        $contextItems = @($contextMenu.Items | Where-Object { $_ -is [Windows.Controls.MenuItem] })
        Assert-Regression ($contextItems.Count -eq 6 -and @($contextItems | Where-Object {
            ![object]::ReferenceEquals($_.CommandTarget, $editor.TextArea)
        }).Count -eq 0) 'editor context menu routes all six editing commands to its text area'
        Wait-Regression $Context { $contextItems[2].IsEnabled -and $contextItems[3].IsEnabled -and $contextItems[4].IsEnabled } 'selection and clipboard enable context-menu cut, copy and paste'
        $contextItems[3].Command.Execute($null, $contextItems[3].CommandTarget)
        Assert-Regression ([Windows.Clipboard]::GetText() -ceq 'const' -and $editor.SelectedText -ceq 'const') 'context-menu copy preserves the selected text'
        $contextItems[2].Command.Execute($null, $contextItems[2].CommandTarget)
        Assert-Regression (!$first.Source.StartsWith('const')) 'context-menu cut updates the draft'
        $contextItems[4].Command.Execute($null, $contextItems[4].CommandTarget)
        Assert-Regression ($first.Source.StartsWith('const')) 'context-menu paste updates the draft'
        $contextItems[0].Command.Execute($null, $contextItems[0].CommandTarget)
        Assert-Regression (!$first.Source.StartsWith('const')) 'context-menu undo reverses the paste'
        $contextItems[1].Command.Execute($null, $contextItems[1].CommandTarget)
        Assert-Regression ($first.Source.StartsWith('const')) 'context-menu redo restores the paste'
        $contextItems[5].Command.Execute($null, $contextItems[5].CommandTarget)
        Assert-Regression ($editor.SelectionLength -eq $editor.Text.Length) 'context-menu select-all selects the full document'
        $editor.Select(0, 0)
        $copyWholeLine = $editor.Options.CutCopyWholeLine
        $editor.Options.CutCopyWholeLine = $false
        [Windows.Input.CommandManager]::InvalidateRequerySuggested()
        Wait-Regression $Context { !$contextItems[2].IsEnabled -and !$contextItems[3].IsEnabled } 'context-menu cut and copy disable without a selection'
        $editor.Options.CutCopyWholeLine = $copyWholeLine
        $contextMenu.IsOpen = $false

        $longSource = (('const value = "' + ('x' * 220) + '";' + "`r`n") * 100)
        $first.Source = $longSource
        $editor.CaretOffset = $editor.Document.GetLineByNumber(25).Offset + 45
        $editor.TextArea.PerformTextInput('first edit ')
        $sameSource = $first.Source
        $firstDocument = $editor.Document
        $editor.Select($editor.CaretOffset - 5, 5)
        $firstCaret = $editor.CaretOffset
        $firstSelection = $editor.SelectionStart
        $editor.ScrollToHorizontalOffset(70)
        $editor.ScrollToVerticalOffset(320)
        $Window.UpdateLayout()
        $firstScroll = $editor.TextArea.TextView.ScrollOffset
        Assert-Regression ($firstScroll.X -gt 1 -and $firstScroll.Y -gt 1) 'the first script is scrolled in both directions'

        Send-ManagerShortcut $Context $Window 0x4E
        Wait-Regression $Context { ![object]::ReferenceEquals($first, $model.SelectedScript) } 'Ctrl+N creates a new script from editor focus'
        $second = $model.SelectedScript
        $second.Source = $sameSource
        $Window.UpdateLayout()
        Assert-Regression ($editor.Text -ceq $sameSource -and $editor.HorizontalOffset -lt 1 -and $editor.VerticalOffset -lt 1 -and
            $editor.CaretOffset -eq 0 -and $editor.SelectionLength -eq 0 -and !$editor.CanUndo -and !$editor.CanRedo) 'a new script with identical source starts at the top-left with its own history'
        $secondDocument = $editor.Document
        $model.SelectedScript = $first
        $editor.ScrollToHorizontalOffset($firstScroll.X)
        $editor.ScrollToVerticalOffset($firstScroll.Y)
        $Window.UpdateLayout()
        $model.SelectedScript = $second
        $Window.UpdateLayout()
        Assert-Regression ($editor.HorizontalOffset -lt 1 -and $editor.VerticalOffset -lt 1 -and !$editor.CanUndo) 'switching between identical sources does not carry over scroll position or undo history'
        $editor.CaretOffset = $editor.Document.GetLineByNumber(40).Offset + 55
        $editor.TextArea.PerformTextInput('second edit ')
        $secondDraft = $second.Source
        $editor.ScrollToHorizontalOffset(140)
        $editor.ScrollToVerticalOffset(580)
        $Window.UpdateLayout()
        $secondScroll = $editor.TextArea.TextView.ScrollOffset

        $model.SelectedScript = $first
        $model.SelectedScript = $second
        $model.SelectedScript = $first
        $Window.UpdateLayout()
        Assert-Regression ([object]::ReferenceEquals($editor.Document, $firstDocument) -and $editor.Text -ceq $sameSource -and
            $editor.CaretOffset -eq $firstCaret -and $editor.SelectionStart -eq $firstSelection -and $editor.SelectionLength -eq 5 -and
            [Math]::Abs($editor.HorizontalOffset - $firstScroll.X) -lt 1 -and
            [Math]::Abs($editor.VerticalOffset - $firstScroll.Y) -lt 1) 'rapid switching restores the first draft, caret, selection and scroll position'
        Assert-Regression $editor.CanUndo 'returning to the first script preserves undo'
        $editMenu.Items[0].Command.Execute($null, $editMenu.Items[0].CommandTarget)
        Assert-Regression ($first.Source -ceq $longSource -and $second.Source -ceq $secondDraft -and $editor.CanRedo) 'undo after switching only edits the first draft'

        $model.SelectedScript = $second
        $Window.UpdateLayout()
        Assert-Regression ([object]::ReferenceEquals($editor.Document, $secondDocument) -and $editor.Text -ceq $secondDraft -and
            [Math]::Abs($editor.HorizontalOffset - $secondScroll.X) -lt 1 -and
            [Math]::Abs($editor.VerticalOffset - $secondScroll.Y) -lt 1 -and $editor.CanUndo -and !$editor.CanRedo) 'returning to the second script restores its own scroll position and history'
        [void]$editor.Undo()
        Assert-Regression ($second.Source -ceq $sameSource -and $first.Source -ceq $longSource) 'undo after switching also works for the second draft'

        $model.SelectedScript = $first
        $model.FilterText = 'no matching editor state fixture'
        Assert-Regression (!$editor.IsEnabled -and $editor.Text -ceq '') 'filtering out the selection clears and disables the editor'
        $model.FilterText = ''
        $model.SelectedScript = $first
        Assert-Regression $editor.CanRedo 'redo survives switching scripts and filtering out the selection'
        $editMenu.Items[1].Command.Execute($null, $editMenu.Items[1].CommandTarget)
        Assert-Regression ($first.Source -ceq $sameSource -and $second.Source -ceq $sameSource -and $editor.CanUndo) 'redo after reselecting restores the first edit'

        $second.Source = ''
        $model.SelectedScript = $second
        $Window.UpdateLayout()
        Assert-Regression ($editor.Text -ceq '' -and !$editor.CanUndo -and !$editor.CanRedo -and $editor.CaretOffset -eq 0 -and
            $editor.HorizontalOffset -lt 1 -and $editor.VerticalOffset -lt 1 -and $first.Source -ceq $sameSource) 'an inactive source replaced with empty text opens with fresh editor state'
    } finally {
        $editor.ContextMenu.IsOpen = $false
        if ($clipboardCaptured) { [UserScriptClipboardProbe]::Restore($clipboard) }
        $model.FilterText = ''
        $model.SelectedScript = $previousSelection
        if ($null -ne $first) { [void]$model.Scripts.Remove($first) }
        if ($null -ne $second) { [void]$model.Scripts.Remove($second) }
    }
}

function Get-ManagerColorContrast($First, $Second) {
    $luminances = @($First, $Second) | ForEach-Object {
        $channels = @($_.R, $_.G, $_.B) | ForEach-Object {
            $value = $_ / 255.0
            if ($value -le 0.04045) { $value / 12.92 } else { [Math]::Pow(($value + 0.055) / 1.055, 2.4) }
        }
        $channels[0] * 0.2126 + $channels[1] * 0.7152 + $channels[2] * 0.0722
    }
    return ([Math]::Max($luminances[0], $luminances[1]) + 0.05) / ([Math]::Min($luminances[0], $luminances[1]) + 0.05)
}

function Invoke-ManagerEditorWheel($TextView, [int]$Delta) {
    $wheel = [Windows.Input.MouseWheelEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice, 0, $Delta)
    $wheel.RoutedEvent = [Windows.Input.Mouse]::PreviewMouseWheelEvent
    $TextView.RaiseEvent($wheel)
    if (!$wheel.Handled) {
        $wheel.RoutedEvent = [Windows.Input.Mouse]::MouseWheelEvent
        $TextView.RaiseEvent($wheel)
    }
}

function Test-ManagerEditorWheel($Context, $Window, $Editor) {
    Set-TabWindowForeground $Context $Window
    $view = $Editor.TextArea.TextView
    $delta = [Windows.Input.Mouse]::MouseWheelDeltaForOneLine
    $Editor.ScrollToHorizontalOffset(0)
    $Editor.ScrollToVerticalOffset(0)
    $Window.UpdateLayout()

    [RegressionKeyboard]::SetKey(0x10, $false)
    try {
        Wait-Regression $Context { [Windows.Input.Keyboard]::Modifiers -eq [Windows.Input.ModifierKeys]::Shift } 'Shift is held for horizontal scrolling'
        Invoke-ManagerEditorWheel $view (-$delta)
        $Window.UpdateLayout()
        Assert-Regression ($Editor.HorizontalOffset -gt 0 -and $Editor.VerticalOffset -eq 0) 'Shift+wheel down scrolls the editor right without moving vertically'
        Invoke-ManagerEditorWheel $view (2 * $delta)
        $Window.UpdateLayout()
        Assert-Regression ($Editor.HorizontalOffset -eq 0 -and $Editor.VerticalOffset -eq 0) 'Shift+wheel up scrolls the editor left and stops at the start of the line'
    } finally {
        [RegressionKeyboard]::SetKey(0x10, $true)
    }

    Wait-Regression $Context { [Windows.Input.Keyboard]::Modifiers -eq [Windows.Input.ModifierKeys]::None } 'Shift is released for vertical scrolling'
    Invoke-ManagerEditorWheel $view (-$delta)
    $Window.UpdateLayout()
    Assert-Regression ($Editor.HorizontalOffset -eq 0 -and $Editor.VerticalOffset -gt 0) 'unmodified wheel scrolls the editor vertically'
}

function Test-ManagerFindReplace($Context, $Window) {
    $model = $Window.DataContext
    $previousSelection = $model.SelectedScript
    $first = $null
    $second = $null
    $editor = $Window.FindName('sourceEditor')
    $bar = $Window.FindName('searchBar')
    $query = $Window.FindName('searchText')
    $replacement = $Window.FindName('replacementText')
    $replaceRow = $Window.FindName('replaceRow')
    $matchCase = $Window.FindName('matchCase')
    $count = $Window.FindName('matchCountValue')
    $noMatches = $Window.FindName('noMatches')
    $findMenu = $Window.FindName('findMenuItem')
    $replaceMenu = $Window.FindName('replaceMenuItem')
    $next = $Window.FindName('findNext')
    $replaceCurrent = $Window.FindName('replaceCurrent')
    $replaceAll = $Window.FindName('replaceAll')
    try {
        $model.NewScript()
        $first = $model.SelectedScript
        $model.NewScript()
        $second = $model.SelectedScript
        $sample = 'token TOKEN token'
        $first.Source = $sample
        $second.Source = $sample
        $model.SelectedScript = $first
        Wait-Regression $Context { $editor.Text -ceq $sample } 'find fixture is displayed'

        $editor.Select(0, 5)
        Send-ManagerShortcut $Context $Window 0x46
        Wait-Regression $Context { $bar.IsVisible -and $query.IsKeyboardFocused } 'Ctrl+F opens the inline search and focuses its input'
        Assert-Regression ($query.Text -ceq 'token' -and $query.SelectionLength -eq 5 -and !$replaceRow.IsVisible -and
            $count.Text -eq '3') 'find seeds selected text and counts matches regardless of case'
        [RegressionKeyboard]::PressKey(0x0D)
        Wait-Regression $Context { $editor.SelectionStart -eq 6 } 'Enter selects the next match'
        [RegressionKeyboard]::PressKey(0x72)
        Wait-Regression $Context { $editor.SelectionStart -eq 12 } 'F3 advances to the last match'
        [RegressionKeyboard]::PressKey(0x72)
        Wait-Regression $Context { $editor.SelectionStart -eq 0 } 'F3 wraps to the first match'
        [RegressionKeyboard]::SetKey(0x10, $false)
        try { [RegressionKeyboard]::PressKey(0x0D) } finally { [RegressionKeyboard]::SetKey(0x10, $true) }
        Wait-Regression $Context { $editor.SelectionStart -eq 12 } 'Shift+Enter wraps to the last match'
        [RegressionKeyboard]::SetKey(0x10, $false)
        try { [RegressionKeyboard]::PressKey(0x72) } finally { [RegressionKeyboard]::SetKey(0x10, $true) }
        Wait-Regression $Context { $editor.SelectionStart -eq 6 } 'Shift+F3 selects the previous match'

        [RegressionKeyboard]::PressKey(0x1B)
        Wait-Regression $Context { !$bar.IsVisible -and $editor.TextArea.IsKeyboardFocusWithin } 'Escape closes search and returns focus to the editor'
        $findMenu.Command.Execute($null, $findMenu.CommandTarget)
        Assert-Regression ($bar.IsVisible -and !$replaceRow.IsVisible) 'Edit menu opens find'
        [RegressionKeyboard]::SetKey(0x11, $false)
        try { [RegressionKeyboard]::PressKey(0x48) } finally { [RegressionKeyboard]::SetKey(0x11, $true) }
        Wait-Regression $Context { $replaceRow.IsVisible -and $query.IsKeyboardFocused } 'Ctrl+H opens replace from the search box'
        [RegressionKeyboard]::PressKey(0x1B)
        Wait-Regression $Context { !$bar.IsVisible } 'Escape also closes replace mode'
        $replaceMenu.Command.Execute($null, $replaceMenu.CommandTarget)
        Assert-Regression ($replaceRow.IsVisible -and $query.IsKeyboardFocused) 'Edit menu opens replace'

        $query.Text = 'token'
        $matchCase.IsChecked = $true
        Assert-Regression ($count.Text -eq '2' -and $editor.SelectedText -ceq 'token') 'matching case refreshes matches and skips other casing'
        $query.Text = 'missing'
        Assert-Regression ($noMatches.IsVisible -and !$next.IsEnabled -and !$replaceCurrent.IsEnabled -and !$replaceAll.IsEnabled) 'no matches disables navigation and replacement'
        $query.Clear()
        Assert-Regression (!$noMatches.IsVisible -and !$next.IsEnabled -and !$replaceAll.IsEnabled) 'empty query clears the result state'

        $matchCase.IsChecked = $false
        $editor.CaretOffset = 0
        $editor.TextArea.ClearSelection()
        $query.Text = 'token'
        $replacement.Text = 'token$1'
        $replaceCurrent.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        Assert-Regression ($first.Source -ceq 'token$1 TOKEN token' -and $editor.SelectionStart -eq 8 -and
            $editor.SelectedText -ceq 'TOKEN') 'replace current inserts literal text and advances beyond it'
        $replacement.Clear()
        $replaceCurrent.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        Assert-Regression ($first.Source -ceq 'token$1  token' -and $second.Source -ceq $sample) 'empty replacement deletes only the selected match in the current draft'

        $sourceBefore = "[a]`r`n[A]`t[a]"
        $sourceAfter = "[a]`$1`r`n[a]`$1`t[a]`$1"
        $first.Source = $sourceBefore
        $query.Text = '[a]'
        $replacement.Text = '[a]$1'
        $replaceAll.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        Assert-Regression ($first.Source -ceq $sourceAfter -and $second.Source -ceq $sample) 'replace all edits each original literal match once and preserves other text and drafts'
        [void]$editor.Undo()
        Assert-Regression ($first.Source -ceq $sourceBefore -and !$editor.CanUndo) 'one undo restores the whole replace-all operation'
        [void]$editor.Redo()
        Assert-Regression ($first.Source -ceq $sourceAfter) 'one redo reapplies the whole replace-all operation'

        $matchCase.IsChecked = $true
        $editor.Select(0, 3)
        Assert-Regression ($replaceCurrent.IsEnabled) 'a matching editor selection enables replacement'
        $second.Source = $first.Source
        $model.SelectedScript = $second
        Assert-Regression ($replaceRow.IsVisible -and $query.Text -ceq '[a]' -and $replacement.Text -ceq '[a]$1' -and
            $matchCase.IsChecked -and $count.Text -eq '3' -and !$replaceCurrent.IsEnabled -and !$editor.CanUndo) 'identical-source script switch keeps the search inputs and uses the second script selection and history'
        $second.Source = '[A]'
        Assert-Regression ($replaceRow.IsVisible -and $noMatches.IsVisible -and !$replaceAll.IsEnabled) 'source changes refresh the match list without closing the toolbar'
        $model.SelectedScript = $first
        Assert-Regression ($replaceRow.IsVisible -and $count.Text -eq '3' -and $replaceCurrent.IsEnabled -and
            $editor.SelectedText -ceq '[a]' -and $editor.CanUndo) 'switching back refreshes matches and restores the first script selection and history'
        $model.SelectedScript = $null
        Wait-Regression $Context { !$bar.IsVisible -and !$editor.IsEnabled } 'no selected script closes the toolbar'
        Assert-Regression (!$findMenu.Command.CanExecute($null, $findMenu.CommandTarget) -and
            !$replaceMenu.Command.CanExecute($null, $replaceMenu.CommandTarget)) 'no selected script disables find and replace commands'
    } finally {
        $model.SelectedScript = $null
        $query.Clear()
        $replacement.Clear()
        $matchCase.IsChecked = $false
        $model.SelectedScript = $previousSelection
        if ($null -ne $first) { [void]$model.Scripts.Remove($first) }
        if ($null -ne $second) { [void]$model.Scripts.Remove($second) }
    }
}

function Get-ManagerCompletion($Window) {
    $Window.OwnedWindows | Where-Object { $_ -is [ICSharpCode.AvalonEdit.CodeCompletion.CompletionWindow] -and $_.IsVisible }
}

function Get-RenderedOccurrenceCount($Renderer, $View) {
    $View.EnsureVisualLines()
    $drawing = New-Object Windows.Media.DrawingGroup
    $drawingContext = $drawing.Open()
    try {
        $Renderer.Draw($View, $drawingContext)
    } finally {
        $drawingContext.Close()
    }
    if ($drawing.Children.Count -eq 0) { return 0 }
    return $drawing.Children[0].Geometry.GetFlattenedPathGeometry().Figures.Count
}

function Test-ManagerEditorAssistance($Context, $Window) {
    $model = $Window.DataContext
    $editor = $Window.FindName('sourceEditor')
    $bar = $Window.FindName('searchBar')
    $query = $Window.FindName('searchText')
    $menu = $Window.FindName('replaceMenuItem')
    $completionMenu = $Window.FindName('completeCodeMenuItem')
    $view = $editor.TextArea.TextView
    $renderer = $view.BackgroundRenderers | Where-Object { $_.GetType().Name -eq 'ScriptEditorOccurrences' }
    $previousSelection = $model.SelectedScript
    $theme = [CefFlashBrowser.Data.GlobalData]::Settings.Theme
    $draft = $null
    $otherDraft = $null
    try {
        $model.NewScript()
        $draft = $model.SelectedScript
        $draft.Source = 'c'
        $editor.CaretOffset = 1
        Set-TabWindowForeground $Context $Window
        [void]$editor.Focus()
        Wait-Regression $Context { $editor.TextArea.IsKeyboardFocusWithin } 'completion editor receives input'
        $editor.TextArea.PerformTextInput('o')
        Assert-Regression ($null -ne (Get-ManagerCompletion $Window)) 'typing a two-character prefix opens completion'
        $editor.TextArea.PerformTextInput('n')
        $editor.TextArea.PerformTextInput('s')
        Assert-Regression ((Get-ManagerCompletion $Window).CompletionList.SelectedItem.Text -ceq 'const') 'keyword completion follows the typed prefix'
        [RegressionKeyboard]::PressKey(0x09)
        Wait-Regression $Context { $draft.Source -ceq 'const' -and $null -eq (Get-ManagerCompletion $Window) } 'Tab commits the selected completion to the draft'
        Send-ManagerShortcut $Context $Window 0x5A
        Wait-Regression $Context { $draft.Source -ceq 'cons' } 'one undo restores the prefix before completion'

        $draft.Source = 'GM.getVxyz();'
        $editor.CaretOffset = 'GM.getV'.Length
        # The system IME can consume native Ctrl+Space. Verify its binding and invoke the same command through the menu.
        $binding = $editor.InputBindings | Where-Object { $_.Command -eq $completionMenu.Command }
        Assert-Regression ($binding.Key -eq [Windows.Input.Key]::Space -and
            $binding.Modifiers -eq [Windows.Input.ModifierKeys]::Control) 'Ctrl+Space is bound to the completion command'
        $completionMenu.Command.Execute($null, $completionMenu.CommandTarget)
        Assert-Regression ((Get-ManagerCompletion $Window).CompletionList.SelectedItem.Text -ceq 'getValue') 'manual completion offers modern GM members inside a word'
        [RegressionKeyboard]::PressKey(0x0D)
        Wait-Regression $Context { $draft.Source -ceq 'GM.getValue();' } 'Enter replaces the token without duplicating its suffix or receiver'

        $draft.Source = 'GM_getV'
        $editor.CaretOffset = $draft.Source.Length
        $completionMenu.Command.Execute($null, $completionMenu.CommandTarget)
        Wait-Regression $Context {
            (Get-ManagerCompletion $Window).CompletionList.SelectedItem.Text -ceq 'GM_getValue'
        } 'completion includes the official legacy GM spelling'
        [RegressionKeyboard]::PressKey(0x28)
        Wait-Regression $Context { (Get-ManagerCompletion $Window).CompletionList.SelectedItem.Text -ceq 'GM_getValues' } 'Down navigates candidates'
        [RegressionKeyboard]::PressKey(0x1B)
        Wait-Regression $Context { $null -eq (Get-ManagerCompletion $Window) } 'Escape dismisses completion'
        Assert-Regression ($draft.Source -ceq 'GM_getV') 'dismissing completion keeps the original source'

        $draft.Source = '// c'
        $editor.CaretOffset = $draft.Source.Length
        $editor.TextArea.PerformTextInput('o')
        Assert-Regression ($null -eq (Get-ManagerCompletion $Window)) 'typing in a comment skips completion'
        $draft.Source = 'const value = "c";'
        $editor.CaretOffset = 'const value = "c'.Length
        $editor.TextArea.PerformTextInput('o')
        Assert-Regression ($null -eq (Get-ManagerCompletion $Window)) 'typing in a quoted string skips completion'
        $draft.Source = 'c'
        $editor.CaretOffset = 1
        $editor.TextArea.PerformTextInput('o')
        Assert-Regression ($null -ne (Get-ManagerCompletion $Window)) 'completion opens before testing a missing candidate'
        $editor.TextArea.PerformTextInput('z')
        Assert-Regression ($null -eq (Get-ManagerCompletion $Window)) 'typing an unmatched prefix dismisses completion'
        [RegressionKeyboard]::PressKey(0x09)
        Wait-Regression $Context { $draft.Source -ceq 'coz ' } 'Tab indents normally after typing a prefix with no candidates'

        $draft.Source = 'GM.'
        $editor.CaretOffset = 3
        $completionMenu.Command.Execute($null, $completionMenu.CommandTarget)
        Wait-Regression $Context { $null -ne (Get-ManagerCompletion $Window) } 'manual completion opens directly after GM dot'
        $model.NewScript()
        $otherDraft = $model.SelectedScript
        Assert-Regression ($null -eq (Get-ManagerCompletion $Window) -and $draft.Source -ceq 'GM.') 'switching scripts closes completion and preserves the old draft'
        $model.SelectedScript = $draft

        $fixture = 'count count Count counter $count _count count2 2count' + "`r`n" + '$count 中文 中文 中文名'
        $draft.Source = ($fixture + "`r`n" + (('other' + "`r`n") * 50) + 'count')
        $editor.CaretOffset = 0
        $editor.Select(0, 5)
        $editor.ScrollToVerticalOffset(0)
        $Window.UpdateLayout()
        Assert-Regression ((Get-RenderedOccurrenceCount $renderer $view) -eq 1) 'only other complete, case-sensitive tokens are highlighted in the viewport'
        $editor.Select($fixture.IndexOf('counter'), 5)
        Assert-Regression ((Get-RenderedOccurrenceCount $renderer $view) -eq 0) 'a partial token selection suppresses occurrence markers'
        $editor.Select($fixture.IndexOf('$count'), 6)
        Assert-Regression ((Get-RenderedOccurrenceCount $renderer $view) -eq 1) 'dollar-prefixed identifiers match as whole tokens'
        $editor.Select($fixture.IndexOf('中文'), 2)
        Assert-Regression ((Get-RenderedOccurrenceCount $renderer $view) -eq 1) 'Unicode identifiers use the same word boundaries'
        $editor.Select(0, 5)
        $editor.ScrollToEnd()
        $Window.UpdateLayout()
        Assert-Regression ((Get-RenderedOccurrenceCount $renderer $view) -eq 1) 'scrolling highlights a newly visible occurrence with the selection retained'
        $editor.TextArea.ClearSelection()
        Assert-Regression ((Get-RenderedOccurrenceCount $renderer $view) -eq 0) 'clearing the selection removes occurrence markers'

        $longLine = 'count ' + ('x' * 300) + ' count'
        $draft.Source = $longLine
        $editor.Select(0, 5)
        $editor.ScrollToHorizontalOffset(0)
        $Window.UpdateLayout()
        Assert-Regression ((Get-RenderedOccurrenceCount $renderer $view) -eq 0) 'off-screen matches on long lines do not generate markers'
        $editor.ScrollToHorizontalOffset(10000)
        $Window.UpdateLayout()
        Assert-Regression ((Get-RenderedOccurrenceCount $renderer $view) -eq 1) 'horizontal scrolling reveals the matching token'

        $draft.Source = $fixture
        $editor.ScrollToHorizontalOffset(0)
        $editor.ScrollToVerticalOffset(0)
        $editor.Select(0, 5)
        Set-ManagerRegressionTheme $Context ([CefFlashBrowser.Models.Theme]::Light)
        $Window.UpdateLayout()
        $lightBrush = $renderer.MarkerBrush.Color
        Set-ManagerRegressionTheme $Context ([CefFlashBrowser.Models.Theme]::Dark)
        $Window.UpdateLayout()
        Assert-Regression ($lightBrush -ne $renderer.MarkerBrush.Color -and
            (Get-RenderedOccurrenceCount $renderer $view) -eq 1) 'occurrence markers follow the current editor theme'

        $menu.Command.Execute($null, $menu.CommandTarget)
        $Window.UpdateLayout()
        Assert-Regression ($bar.IsVisible -and $query.Text -ceq 'count' -and
            (Get-RenderedOccurrenceCount $renderer $view) -eq 0) 'opening find and replace gives its search highlights priority'
        $draft.Source = 'cons'
        $editor.TextArea.ClearSelection()
        $editor.CaretOffset = 4
        $completionMenu.Command.Execute($null, $completionMenu.CommandTarget)
        Wait-Regression $Context { $null -ne (Get-ManagerCompletion $Window) } 'completion is available with the search bar open'
        [RegressionKeyboard]::PressKey(0x1B)
        Wait-Regression $Context { $null -eq (Get-ManagerCompletion $Window) } 'first Escape dismisses completion with the search bar open'
        Assert-Regression $bar.IsVisible 'first Escape leaves the search bar visible'
        [RegressionKeyboard]::PressKey(0x1B)
        Wait-Regression $Context { !$bar.IsVisible } 'second Escape closes the search bar'
    } finally {
        Set-ManagerRegressionTheme $Context $theme
        $model.SelectedScript = $null
        $query.Clear()
        $model.SelectedScript = $previousSelection
        if ($null -ne $draft) { [void]$model.Scripts.Remove($draft) }
        if ($null -ne $otherDraft) { [void]$model.Scripts.Remove($otherDraft) }
    }
}

function Test-ManagerSearchAppearance($Context, $Window) {
    $editor = $Window.FindName('sourceEditor')
    $bar = $Window.FindName('searchBar')
    $query = $Window.FindName('searchText')
    $menu = $Window.FindName('replaceMenuItem')
    $renderer = $editor.TextArea.TextView.BackgroundRenderers | Where-Object { $_.GetType().Name -eq 'ScriptEditorSearch' }
    $theme = [CefFlashBrowser.Data.GlobalData]::Settings.Theme
    $language = $Context.LanguageService.CurrentLanguage
    $width = $Window.Width
    $scriptColumn = $Window.FindName('scriptListColumn')
    $columnWidth = $scriptColumn.Width
    $filter = $Window.FindName('scriptFilter')
    $sort = $Window.FindName('sortScriptsByName')
    $list = $Window.FindName('scriptList')
    try {
        $Window.Width = 800
        $Window.UpdateLayout()
        Assert-Regression ($columnWidth.IsAbsolute -and [Math]::Abs($scriptColumn.ActualWidth - 240) -lt 1) 'script list starts at a fixed width'
        $Window.Width = $Window.MinWidth
        $Window.UpdateLayout()
        Assert-Regression ([Math]::Abs($scriptColumn.ActualWidth - 240) -lt 1) 'resizing the window keeps the default script list width'
        $filterOrigin = $filter.TranslatePoint([Windows.Point]::new(0, 0), $list)
        $sortOrigin = $sort.TranslatePoint([Windows.Point]::new(0, 0), $list)
        Assert-Regression ($sortOrigin.X -ge ($filterOrigin.X + $filter.ActualWidth - 1) -and
            [Math]::Abs($sortOrigin.X + $sort.ActualWidth - $list.ActualWidth) -lt 1 -and
            $sortOrigin.Y + $sort.ActualHeight -le 0 -and $filterOrigin.Y + $filter.ActualHeight -le 0) 'the filter and sort button fit above the list at minimum window width'
        Assert-Regression ($sort.Content.UriSource.OriginalString -ceq '/Assets/Icons/text-sort-asc.svg' -and
            !$sort.IsChecked) 'the sort button uses the ascending name icon and starts unchecked'
        $Window.Width = 800
        $Window.UpdateLayout()
        $scriptColumn.Width = New-Object Windows.GridLength($scriptColumn.MaxWidth)
        $Window.UpdateLayout()
        $Window.Width = $Window.MinWidth
        $Window.UpdateLayout()
        Assert-Regression ($scriptColumn.ActualWidth -lt $scriptColumn.Width.Value) 'shrinking the window limits a widened script list'
        $menu.Command.Execute($null, $menu.CommandTarget)
        $editor.CaretOffset = 0
        $editor.TextArea.ClearSelection()
        $query.Text = 'const'
        $matchLine = $editor.Document.GetLineByOffset($editor.SelectionStart).LineNumber
        $view = $editor.TextArea.TextView
        Wait-Regression $Context {
            $view.VisualLinesValid -and $view.VisualLines.Count -gt 0 -and
                $view.VisualLines[0].FirstDocumentLine.LineNumber -le $matchLine -and
                $view.VisualLines[$view.VisualLines.Count - 1].LastDocumentLine.LineNumber -ge $matchLine
        } 'search scrolls a matching line into view with the search box focused'
        Assert-Regression ($editor.SelectedText -ceq 'const' -and $query.IsKeyboardFocused) 'search selects a match and keeps input focus'
        $editor.TextArea.ClearSelection()
        Assert-Regression ($renderer.Count -gt 0) 'theme fixture contains search matches'
        $palette = @{}
        foreach ($appearance in @([CefFlashBrowser.Models.Theme]::Light, [CefFlashBrowser.Models.Theme]::Dark)) {
            Set-ManagerRegressionTheme $Context $appearance
            $editor.ScrollToHorizontalOffset(0)
            $Window.UpdateLayout()
            $matchColor = $renderer.MarkerBrush.Color
            $palette[$appearance.ToString()] = $matchColor
            $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$Window.ActualWidth, [int]$Window.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
            $bitmap.Render($Window)
            $stride = $bitmap.PixelWidth * 4
            $pixels = New-Object byte[] ($stride * $bitmap.PixelHeight)
            $bitmap.CopyPixels($pixels, $stride, 0)
            $found = $false
            for ($offset = 0; $offset -lt $pixels.Length; $offset += 4) {
                if ($pixels[$offset] -eq $matchColor.B -and $pixels[$offset + 1] -eq $matchColor.G -and
                    $pixels[$offset + 2] -eq $matchColor.R -and $pixels[$offset + 3] -eq 255) {
                    $found = $true
                    break
                }
            }
            Assert-Regression ($found) "editor renders match highlights in the $appearance theme"
            Assert-Regression ($bar.Background.Color -eq $bar.FindResource('SecondaryRegionBrush').Color) "search toolbar follows the $appearance theme"
        }
        $previous = $Window.FindName('findPrevious')
        $next = $Window.FindName('findNext')
        $matchCase = $Window.FindName('matchCase')
        foreach ($locale in $Context.LanguageService.GetSupportedLanguage()) {
            $Context.LanguageService.SetCurrentLanguage($locale)
            Assert-Regression ([HandyControl.Controls.InfoElement]::GetPlaceholder($filter) -ceq
                $Context.LanguageService.GetString('common_filterPlaceholder')) "list filter placeholder follows the language in $locale"
            $sortLabel = $Context.LanguageService.GetString('userScriptManager_sortByName')
            Assert-Regression ($sortLabel -and $sort.ToolTip -ceq $sortLabel) "sort tooltip follows the language in $locale"
            Assert-Regression ([Windows.Automation.AutomationProperties]::GetName($filter) -ceq 'ScriptFilter' -and
                [Windows.Automation.AutomationProperties]::GetName($sort) -ceq 'SortByName') "list filter and sort automation names stay fixed in $locale"
            foreach ($name in @('matchCount', 'noMatches')) {
                $query.Text = if ($name -eq 'matchCount') { 'const' } else { 'missing search result' }
                $Window.UpdateLayout()
                $status = $Window.FindName($name)
                $statusBounds = $status.TransformToAncestor($bar).TransformBounds((New-Object Windows.Rect($status.RenderSize)))
                $nextBounds = $next.TransformToAncestor($bar).TransformBounds((New-Object Windows.Rect($next.RenderSize)))
                $caseBounds = $matchCase.TransformToAncestor($bar).TransformBounds((New-Object Windows.Rect($matchCase.RenderSize)))
                $center = $nextBounds.Top + $nextBounds.Height / 2
                $previousCenter = $previous.TranslatePoint((New-Object Windows.Point(0, ($previous.ActualHeight / 2))), $bar).Y
                $rightEdge = $bar.ActualWidth - $bar.Padding.Right - $bar.BorderThickness.Right
                Assert-Regression ($status.IsVisible -and $status.ActualWidth -gt 0 -and $matchCase.ActualWidth -gt 0 -and
                    $status.TextAlignment -eq [Windows.TextAlignment]::Right -and [Math]::Abs($statusBounds.Right - $rightEdge) -lt 1 -and
                    $status.Parent.Margin.Left -eq 10 -and $statusBounds.Left -ge $caseBounds.Right + 9 -and
                    [Math]::Abs($statusBounds.Top + $statusBounds.Height / 2 - $center) -lt 1 -and
                    [Math]::Abs($caseBounds.Top + $caseBounds.Height / 2 - $center) -lt 1 -and
                    [Math]::Abs($previousCenter - $center) -lt 1) "search status $name aligns with navigation and match case in $locale"
            }
            $barBounds = $bar.TransformToAncestor($Window).TransformBounds((New-Object Windows.Rect($bar.RenderSize)))
            Assert-Regression ($barBounds.Right -le $Window.ActualWidth) "search toolbar stays inside the window in $locale"
            foreach ($name in @('replaceCurrent', 'replaceAll')) {
                $control = $Window.FindName($name)
                $bounds = $control.TransformToAncestor($bar).TransformBounds((New-Object Windows.Rect($control.RenderSize)))
                Assert-Regression ($bounds.Right -le $bar.ActualWidth) "search control $name fits at minimum editor width in $locale"
            }
            Assert-Regression ($editor.ActualHeight -gt 0) "editor remains visible below the search toolbar in $locale"
        }
        Assert-Regression ($palette.Light -ne $palette.Dark) 'search highlight colors change with the editor theme'
    } finally {
        $Window.Width = $width
        $scriptColumn.Width = $columnWidth
        $Window.FindName('closeSearchButton').RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        $editor.TextArea.ClearSelection()
        $Context.LanguageService.SetCurrentLanguage($language)
        Set-ManagerRegressionTheme $Context $theme
    }
}
