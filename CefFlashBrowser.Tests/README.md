# Application tests

Run the commands from the repository root. Build with Visual Studio MSBuild because the solution and test project depend on C++/CLI projects.

| Check | When to run it | Required input | Instructions |
| --- | --- | --- | --- |
| MSTest | Changes to application logic, persistence, or supporting libraries | Built test project | [Run unit tests](#run-unit-tests) |
| Browser regression | Changes to WPF windows, CEF, Flash playback, downloads, or userscript integration | Built solution and an interactive Windows desktop | [Build and run](BrowserRegression/README.md#build-and-run) |
| Command proxy regression | Changes to the native command proxy or its deployment | Built solution or an explicit path to the native proxy | [Run command proxy checks](CommandProxyRegression/README.md) |
| Dependency check | Changes to managed dependencies or how the application loads them | Built solution or extracted release | [Check dependencies](BrowserRegression/README.md#check-dependencies) |
| Package smoke | Changes to publishing, native deployment, or Release dependency resolution | Release zip produced by `publish` for the target architecture | [Smoke-test release archives](BrowserRegression/README.md#smoke-test-release-archives) |

The [PR workflow](../.github/workflows/tests.yml) runs Debug x64 unit tests for pull requests targeting `dev` and `master` and uploads TRX results. Run the other checks locally when the change affects their coverage.

## Run unit tests

Run these commands in Command Prompt for Debug x64. Set the path to match your Visual Studio installation.

```cmd
set "DOTNET_MSBUILD_SDK_RESOLVER_CLI_DIR=C:\Program Files\dotnet"
"C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\amd64\MSBuild.exe" CefFlashBrowser.Tests\CefFlashBrowser.Tests.csproj -p:Configuration=Debug -p:Platform=x64 -restore
dotnet test CefFlashBrowser.Tests\CefFlashBrowser.Tests.csproj -p:Platform=x64 --no-build --no-restore
```

For a different configuration or platform, use matching MSBuild properties and pass the same values to `dotnet test` with `-c` and `-p:Platform`. Use `--filter` to run a focused set of tests.

`TestData` holds the SOL sample files copied to the test output. The two regression directories contain standalone runners that compile their C# fixtures at runtime.
