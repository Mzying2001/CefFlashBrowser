using CefFlashBrowser.Infrastructure.Collections;
using CefFlashBrowser.Models.Sol;
using CefFlashBrowser.Services;
using CefFlashBrowser.Utils;
using Mzying2001.SimpleMvvm;
using Mzying2001.SimpleMvvm.Command;
using Mzying2001.SimpleMvvm.Ioc;
using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

namespace CefFlashBrowser.ViewModels
{
    public class SaveMgrWorkspaceViewModel : ViewModelBase
    {
        private LanguageService LanguageService
        {
            get => SimpleIoc.Global.GetInstance<LanguageService>();
        }

        private CancellationTokenSource
            _reloadCancellationTokenSource = new CancellationTokenSource();

        public DelegateCommand ReloadSolFilesCommand { get; }
        public DelegateCommand CancelReloadCommand { get; }
        public DelegateCommand ShowInExplorerCommand { get; }
        public DelegateCommand ExportSolCommand { get; }
        public DelegateCommand ImportSolCommand { get; }
        public DelegateCommand DeleteSolCommand { get; }
        public DelegateCommand EditSolCommand { get; }


        private string _workspaceDir;
        public string WorkspaceDir
        {
            get => _workspaceDir;
            set => UpdateValue(ref _workspaceDir, value);
        }

        private RangeObservableCollection<SolFileInfo> _solFiles;
        public RangeObservableCollection<SolFileInfo> SolFiles
        {
            get => _solFiles;
            set => UpdateValue(ref _solFiles, value);
        }


        private async Task ReloadSolFilesAsync()
        {
            var token = _reloadCancellationTokenSource.Token;
            await ReloadSolFilesAsync(token);
        }

        private async Task ReloadSolFilesAsync(CancellationToken token)
        {
            SolFiles = new RangeObservableCollection<SolFileInfo>();

            await Task.Run(async () =>
            {
                int batch = 50;
                var buffer = new List<SolFileInfo>(batch);

                void addToUI()
                {
                    if (buffer.Count > 0)
                    {
                        InvokeOnUIThread(() => SolFiles.AddRange(buffer));
                        buffer.Clear();
                    }
                }

                foreach (var solFile in EnumerateSolFiles())
                {
                    if (token.IsCancellationRequested)
                        break;
                    else
                    {
                        buffer.Add(solFile);

                        if (buffer.Count >= batch)
                            addToUI();

                        await Task.Yield();
                    }
                }

                addToUI();
            }, token);
        }

        private IEnumerable<SolFileInfo> EnumerateSolFiles()
        {
            foreach (var websitePath in Directory.GetDirectories(WorkspaceDir))
            {
                foreach (var filePath in Directory
                    .EnumerateFiles(websitePath, "*.sol", SearchOption.AllDirectories))
                {
                    yield return new SolFileInfo
                    {
                        FilePath = filePath,
                        FileName = Path.GetFileName(filePath),
                        WebsiteFolderName = Path.GetFileName(websitePath),
                        PathInWebsiteFolder = filePath.Substring(websitePath.Length)
                    };
                }
            }
        }

        public void CancelReload()
        {
            _reloadCancellationTokenSource.Cancel();
            _reloadCancellationTokenSource = new CancellationTokenSource();
        }

        private void ShowInExplorer(SolFileInfo solFile)
        {
            try
            {
                ExplorerHelper.SelectFile(solFile.FilePath);
            }
            catch (Exception e)
            {
                LogHelper.LogError("Failed to open explorer", e);
                WindowManager.ShowError(e.Message);
            }
        }

        private void ExportSol(SolFileInfo solFile)
        {
            try
            {
                var sfd = new Microsoft.Win32.SaveFileDialog
                {
                    FileName = solFile.FileName,
                    Filter = $"{LanguageService.GetString("common_solFile")}|*.sol",
                };

                if (sfd.ShowDialog() == true)
                {
                    File.Copy(solFile.FilePath, sfd.FileName, true);
                    WindowManager.Alert(LanguageService.GetString("message_exported"));
                }
            }
            catch (Exception e)
            {
                LogHelper.LogError("Failed to export sol file", e);
                WindowManager.ShowError(e.Message);
            }
        }

        private void ImportSol(SolFileInfo solFile)
        {
            var ofd = new Microsoft.Win32.OpenFileDialog
            {
                Filter = $"{LanguageService.GetString("common_solFile")}|*.sol",
            };

            if (ofd.ShowDialog() == true)
            {
                ImportSol(solFile, ofd.FileName);
            }
        }

        public bool ImportSol(SolFileInfo solFile, string importFile)
        {
            try
            {
                if (string.Equals(Path.GetFullPath(solFile.FilePath), Path.GetFullPath(importFile), StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }

                if (!UrlHelper.IsLocalSolFile(importFile))
                {
                    var errmsg = LanguageService.GetFormattedString("error_notSolFile", importFile);
                    throw new ArgumentException(errmsg, nameof(importFile));
                }

                var msg = LanguageService.GetFormattedString(
                        "message_askImportFile", importFile, solFile.FileName);

                if (SolHelper.TryImportFile(importFile, solFile.FilePath, () =>
                {
                    bool confirmed = false;
                    WindowManager.Confirm(msg, callback: result => confirmed = result == true);
                    return confirmed;
                }))
                {
                    WindowManager.Alert(LanguageService.GetString("message_imported"));
                }

                return true;
            }
            catch (Exception e)
            {
                LogHelper.LogError("Failed to import sol file", e);
                WindowManager.ShowError(e.Message);
                return false;
            }
        }

        private void DeleteSol(SolFileInfo solFile)
        {
            try
            {
                string msg = LanguageService.GetFormattedString("message_deleteFile", solFile.FileName);

                WindowManager.Confirm(msg, callback: result =>
                {
                    if (result == true)
                    {
                        File.Delete(solFile.FilePath);
                        SolFiles.Remove(solFile);
                        WindowManager.Alert(LanguageService.GetString("message_deleted"));
                    }
                });
            }
            catch (Exception e)
            {
                LogHelper.LogError("Failed to delete sol file", e);
                WindowManager.ShowError(e.Message);
            }
        }

        private void EditSolFile(SolFileInfo solFile)
        {
            WindowManager.ShowSolEditorWindow(solFile.FilePath);
        }

        public SaveMgrWorkspaceViewModel(string directory)
        {
            WorkspaceDir = directory;

            var reloadCommand = new AsyncDelegateCommand(ReloadSolFilesAsync);
            reloadCommand.ExecutionFailed += (_, e) =>
            {
                LogHelper.LogError("Failed to reload SOL files", e.Exception);
                WindowManager.ShowError(e.Exception.Message);
            };
            ReloadSolFilesCommand = reloadCommand;
            CancelReloadCommand = new DelegateCommand(CancelReload);
            ShowInExplorerCommand = new DelegateCommand<SolFileInfo>(ShowInExplorer);
            ExportSolCommand = new DelegateCommand<SolFileInfo>(ExportSol);
            ImportSolCommand = new DelegateCommand<SolFileInfo>(ImportSol);
            DeleteSolCommand = new DelegateCommand<SolFileInfo>(DeleteSol);
            EditSolCommand = new DelegateCommand<SolFileInfo>(EditSolFile);

            ReloadSolFilesCommand.Execute(null);
        }
    }
}
