# Command proxy regression checks

Build the solution for the platform and configuration you want to check. Use the [VS MSBuild commands](../BrowserRegression/README.md#build-and-run).

Run from the repository root in Windows PowerShell 5.1.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File CefFlashBrowser.Tests\CommandProxyRegression\Run.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File CefFlashBrowser.Tests\CommandProxyRegression\Run.ps1 -Platform x86 -Configuration Release
```

The default is Debug x64. The runner looks for `Binaries\CmdProxy\CmdProxy.exe` under the selected build output. Use `-ProxyPath` to test an unpacked executable directly and set `-Platform` to match its architecture. The [release archive smoke check](../BrowserRegression/README.md#smoke-test-release-archives) runs this runner against the packaged proxy.

The runner compiles a temporary .NET Framework fixture and copies the proxy to a directory with spaces and Chinese characters. It checks argument forwarding, pipes and redirection, binary streams, standard input, inherited environment and working directory, and process exit codes against system cmd. CRT `system()` and `_wsystem()` calls exercise COMSPEC. Console reuse and Ctrl+C/Ctrl+Break checks run in a separate hidden console.

The proxy filters only `/c` (or `/C`) followed by the complete `echo NOT SANDBOXED` command, optionally surrounded by one pair of double quotes. Surrounding spaces and tabs are accepted. Additional switches, other letter casing in the command text, redirection, pipes and appended commands are forwarded unchanged. The forwarded cmd receives the inherited environment with COMSPEC restored to its own system path.

For failures, inspect the retained fixture and files in the printed `%TEMP%\CefFlashBrowser-command-proxy-<guid>` directory.
