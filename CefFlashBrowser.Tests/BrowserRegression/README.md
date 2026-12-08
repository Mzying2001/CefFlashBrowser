# Browser regression checks

Use these checks for real WPF windows and CEF browser behavior. For unit tests and other runners, see the [application test overview](../README.md).

## Build and run

Use an interactive Windows desktop. Run each check in a fresh Windows PowerShell 5.1 process with `-STA` and a matching architecture. Some scenarios send native keyboard shortcuts, drag with the mouse, and use the clipboard. Keep the desktop available and leave keyboard, mouse, and clipboard input to the runner.

Run these commands from the repository root in Command Prompt for Debug x64. Adjust the MSBuild path for your Visual Studio installation.

```cmd
set "DOTNET_MSBUILD_SDK_RESOLVER_CLI_DIR=C:\Program Files\dotnet"
"C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\amd64\MSBuild.exe" CefFlashBrowser.slnx -p:Configuration=Debug -p:Platform=x64 -restore
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File CefFlashBrowser.Tests\BrowserRegression\Run.ps1
```

For Debug x86, use the 32-bit Windows PowerShell under `SysWOW64`.

```cmd
set "DOTNET_MSBUILD_SDK_RESOLVER_CLI_DIR=C:\Program Files\dotnet"
"C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\amd64\MSBuild.exe" CefFlashBrowser.slnx -p:Configuration=Debug -p:Platform=x86 -restore
"%SystemRoot%\SysWOW64\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File CefFlashBrowser.Tests\BrowserRegression\Run.ps1 -Platform x86
```

For Release, build with `-p:Configuration=Release` and add `-Configuration Release` to the run command. The runner reads from `bin\x64\<Configuration>` for x64 and `bin\<Configuration>` for x86. An absolute script path works from any working directory.

## Choose a scenario

Omit `-Scenario` to run `All`. To focus on one area, append the corresponding argument to the run command, for example `-Scenario TabClosing`.

| Area | Scenario | What it covers |
| --- | --- | --- |
| Navigation and tabs | `AddressBar` | Native Enter and Ctrl+Enter search with navigation intercepted locally. |
| | `Loading`, `TabHistory`, `TabRouting` | Reload and stop behavior, tab history, and routing new pages to tabs or windows. |
| | `TabClosing` | Docked DevTools width and restored focus, Ctrl+W cancellation and retry, opener removal, and reload/close ordering. |
| | `ContextMenu`, `ViewSource`, `Audio` | Page menu composition and routing, focused source-view checks, and native mute state with menus and shortcuts. |
| | `BrowserDisposal`, `Lifecycle`, `Auxiliary` | Disposal during a frame callback, navigation before native hosting, window shutdown, and popup and SWF player behavior. |
| | `PageSwfs` | Flash-enabled SWF discovery and page context in the browser and the SWF player. |
| Icons and favorites | `BrowserIcon`, `Favicons` | Data URLs and HTTP image caching. `Favicons` also checks retry after image failure and updates across the favorites UI. |
| Downloads | `DownloadManager`, `BrowserDownloads`, `Downloads` | Shared download windows and file actions, browser downloads with POST and Blob responses, and userscript download permissions and cleanup. |
| | `DownloadRestart` | Standalone cross-process recovery. Two STA child processes share an isolated profile. The check verifies persisted Range offsets, cookies, and final file bytes. |
| Website compatibility | `Polyfills` | First-script behavior with userscripts disabled across CSP, local HTML, frames, special URLs, reloads, and a popup. |
| | `PolyfillsDisabled` | Standalone startup check for the saved Advanced setting that disables website compatibility. |
| Userscripts | `Manager`, `UserScriptSettings` | Manager list and editor, installation and updates, execution order, settings, and preferences persistence. |
| | `UserScriptSeams`, `UserScripts` | Real CEF host and worker readiness, asynchronous binding, first-page execution, storage initialization, reload, and stable tab identity. |
| | `Closing`, `Menus`, `ScriptTabs` | GM calls after canceled closes, manual menu callbacks, and userscript tab handles and cleanup. |
| | `Interactions` | Clipboard text and CF_HTML with clipboard restoration, notifications, and image-loading cancellation. |
| | `Network`, `Frames`, `Recovery` | Native cookies and request rules, frame injection and storage events, and offline recovery of installed scripts and cached assets. |

Run `DownloadRestart` and `PolyfillsDisabled` separately when changing these paths. Run `Favicons` separately to include the HTTP failure-retry check. `All` also runs shared checks such as language switching, favorites persistence, proxy settings, and standalone tab controls.

## Diagnose failures

- The runner prints an isolated directory named `%TEMP%\CefFlashBrowser-regression-<guid>`. Inspect the retained `app.log`, `cef.log`, fixtures, and database there. Process and build checks can fail before the directory is printed.
- `DownloadRestart` keeps its shared profile and child process logs under that run directory. `Manager` writes light and dark screenshots to `%TEMP%\cfb-manager-{Light,Dark}-{x64,x86}.png`.
- A zero exit code means both checks and cleanup passed. When a check fails, use the first error to locate the failing assertion. Later cleanup warnings are reported separately.
- Release runs extract embedded Costura assemblies into the test directory so the PowerShell probes can compile against physical DLLs. If a dependency is missing, check the matching application build.

## Maintain scenarios

- [Run.ps1](Run.ps1) loads the supporting scripts and defines the focused scenarios and the order of `All`. Register new top-level scenarios there. Keep the suite serial and keep checks that share saved state, such as zoom and DevTools width, in order. The full suite checks WPF setup before starting CEF once.
- [Environment.ps1](Environment.ps1) owns build validation, isolated state, the WPF/CEF lifecycle, and cleanup. [Helpers.ps1](Helpers.ps1) holds reusable assertions, Dispatcher waits, and browser operations.
- Add assertions to the relevant file under `Scenarios`. The manager starts in [UserScriptManager.ps1](Scenarios/UserScriptManager.ps1), with separate files for its [editor](Scenarios/UserScriptManagerEditor.ps1), [installation](Scenarios/UserScriptManagerInstallation.ps1), and [batch updates](Scenarios/UserScriptManagerBatchUpdate.ps1). Scenario files define functions when loaded. Pass the run context to functions that need shared resources and keep windows and browsers local to the owning scenario.

## Check dependencies

`Dependencies.ps1` verifies the pinned MonkeySharp and CefSharp versions, typed JSON, embedded bridge resources, and the AvalonEdit JavaScript definition without starting CEF. It loads managed dependencies from the selected build output and its Costura resources.

Run this command from the repository root in Command Prompt after building Debug x64.

```cmd
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File CefFlashBrowser.Tests\BrowserRegression\Dependencies.ps1
```

Use the matching PowerShell architecture and pass `-Platform x86` or `-Configuration Release` as needed. Pass `-ApplicationPath` to point to the directory containing the executable in an extracted release.

## Smoke-test release archives

Run `publish` from the repository root in Command Prompt to create the versioned zip files in `bin\Publish`. Then run the following from the repository root in Windows PowerShell. Each check starts a fresh STA process and uses the version that `publish.ps1` reads from the project.

```powershell
$project = [xml](Get-Content -LiteralPath 'CefFlashBrowser\CefFlashBrowser.csproj' -Raw)
$version = $project.Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File CefFlashBrowser.Tests\BrowserRegression\PackageSmoke.ps1 -ArchivePath "bin\Publish\FlashBrowser_x64_v$version.zip" -Platform x64
& "$env:SystemRoot\SysWOW64\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File CefFlashBrowser.Tests\BrowserRegression\PackageSmoke.ps1 -ArchivePath "bin\Publish\FlashBrowser_x86_v$version.zip" -Platform x86
```

The smoke check uses only the extracted archive. It verifies native CEF, Flash, SQLite and VC++ deployment, Costura assembly resolution, lazy service initialization, and the [packaged command proxy](../CommandProxyRegression/README.md). It also checks offline userscript source and asset restoration, real isolated-world GM reads and writes, first-script polyfills in the packaged renderer, and shutdown. Extracted files, the temporary profile, and logs remain under the printed `%TEMP%\CefFlashBrowser-package-<guid>` directory.
