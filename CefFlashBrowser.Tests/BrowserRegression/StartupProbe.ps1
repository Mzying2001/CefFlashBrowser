#Requires -Version 5.1
#Requires -PSEdition Desktop
param([Parameter(Mandatory)][string]$ApplicationPath)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
Add-Type -Path (Join-Path $PSScriptRoot 'AssemblyResolver.cs')
[RegressionAssemblyResolver]::Install((Resolve-Path $ApplicationPath).Path)
[Windows.Application]::ResourceAssembly = [Reflection.Assembly]::LoadFrom(
    (Join-Path $ApplicationPath 'CefFlashBrowser.exe'))

# Use the compiled App.xaml without the regression environment's pre-created Locator.
$app = [CefFlashBrowser.App]::new()
$app.InitializeComponent()
$app.add_Startup({
    # Stop before OnStartup reads user settings or creates any windows.
    throw [OperationCanceledException]::new('Startup probe reached argument dispatch boundary.')
})
$startup = $app.GetType().GetMethod('OnStartup', [Reflection.BindingFlags]'Instance,NonPublic')
try {
    $startup.Invoke($app, @([Activator]::CreateInstance([Windows.StartupEventArgs], $true)))
    throw 'Startup probe did not reach the Startup event.'
} catch {
    if ($_.Exception.GetBaseException() -isnot [OperationCanceledException]) { throw }
}

[void][Reflection.Assembly]::Load("SimpleMvvm")
if (![Mzying2001.SimpleMvvm.Ioc.SimpleIoc]::Global.IsRegistered([CefFlashBrowser.ViewModels.BrowserViewModel])) {
    throw 'SWF cold start cannot resolve BrowserViewModel before the first window opens.'
}
Write-Host 'SWF cold start registration passed.'
