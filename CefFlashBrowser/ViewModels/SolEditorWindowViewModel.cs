using CefFlashBrowser.Models.Sol;
using CefFlashBrowser.Services;
using CefFlashBrowser.Sol;
using CefFlashBrowser.Utils;
using Mzying2001.SimpleMvvm;
using Mzying2001.SimpleMvvm.Command;
using Mzying2001.SimpleMvvm.Ioc;
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Xml;

namespace CefFlashBrowser.ViewModels
{
    public enum SolEditorStatus
    {
        Ready,
        Error,
        Modified,
        Saved
    }

    public class SolEditorWindowViewModel : ViewModelBase
    {
        private LanguageService LanguageService
        {
            get => SimpleIoc.Global.GetInstance<LanguageService>();
        }

        public DelegateCommand SelectNodeCommand { get; set; }
        public DelegateCommand SaveFileCommand { get; set; }
        public DelegateCommand SaveAsFileCommand { get; set; }
        public DelegateCommand RemoveItemCommand { get; set; }
        public DelegateCommand AddChildCommand { get; set; }
        public DelegateCommand EditTextCommand { get; set; }
        public DelegateCommand ImportBinaryCommand { get; set; }
        public DelegateCommand ExportBinaryCommand { get; set; }
        public DelegateCommand RenameItemCommand { get; set; }
        public DelegateCommand MoveUpCommand { get; set; }
        public DelegateCommand MoveDownCommand { get; set; }
        public DelegateCommand MoveToTopCommand { get; set; }
        public DelegateCommand MoveToBottomCommand { get; set; }


        private readonly SolFileWrapper _file;
        public SolNodeViewModel Root { get; }

        public SolNodeViewModel[] RootNodes
        {
            get => new SolNodeViewModel[] { Root };
        }

        private SolNodeViewModel _selectedNode;
        public SolNodeViewModel SelectedNode
        {
            get => _selectedNode;
            set => UpdateValue(ref _selectedNode, value);
        }

        public string SolName
        {
            get => _file.SolName;
        }

        public string FilePath
        {
            get => _file.Path;
        }

        public SolVersion FileFormat
        {
            get => _file.Version;
        }

        private SolEditorStatus _status = SolEditorStatus.Ready;
        public SolEditorStatus Status
        {
            get => _status;
            set => UpdateValue(ref _status, value);
        }


        public SolEditorWindowViewModel(SolFileWrapper file)
        {
            InitializeCommands();

            _file = file;
            Root = new SolNodeViewModel(file);
            Root.NodeChanged += OnNodeChanged;
        }

        [Obsolete("Designer only", true)]
        public SolEditorWindowViewModel()
        {
            InitializeCommands();
        }

        private void InitializeCommands()
        {
            SelectNodeCommand = new DelegateCommand<SolNodeViewModel>(UpdateSelectedNode);
            SaveFileCommand = new DelegateCommand(SaveFileCmdImpl);
            SaveAsFileCommand = new DelegateCommand(SaveAsFile);
            RemoveItemCommand = new DelegateCommand<SolNodeViewModel>(RemoveItem);
            AddChildCommand = new DelegateCommand<SolNodeViewModel>(AddChild);
            EditTextCommand = new DelegateCommand<SolNodeViewModel>(EditText);
            ImportBinaryCommand = new DelegateCommand<SolNodeViewModel>(ImportBinary);
            ExportBinaryCommand = new DelegateCommand<SolNodeViewModel>(ExportBinary);
            RenameItemCommand = new DelegateCommand<SolNodeViewModel>(RenameItem);
            MoveUpCommand = new DelegateCommand<SolNodeViewModel>(MoveUp);
            MoveDownCommand = new DelegateCommand<SolNodeViewModel>(MoveDown);
            MoveToTopCommand = new DelegateCommand<SolNodeViewModel>(MoveToTop);
            MoveToBottomCommand = new DelegateCommand<SolNodeViewModel>(MoveToBottom);
        }

        private void UpdateSolData()
        {
            _file.SolName = Root.Name?.ToString() ?? string.Empty;
            SolHelper.SetAllValues(_file, Root.GetAllValues());
        }

        private void UpdateSelectedNode(SolNodeViewModel node)
        {
            SelectedNode = node;
        }

        public void SaveFile()
        {
            UpdateSolData();
            _file.Save();
            Status = SolEditorStatus.Saved;
        }

        private void SaveFileCmdImpl()
        {
            try
            {
                if (Status != SolEditorStatus.Ready &&
                    Status != SolEditorStatus.Saved)
                {
                    SaveFile();
                }
            }
            catch (Exception e)
            {
                LogHelper.LogError("Error saving SOL file", e);
                WindowManager.ShowError(e.Message);
            }
        }

        private void SaveAsFile()
        {
            string oldPath = _file.Path;
            SolVersion oldVersion = _file.Version;

            try
            {
                const int INDEX_DEF = 1;
                const int INDEX_AMF0 = 2;
                const int INDEX_AMF3 = 3;

                var dicIndexToVersion = new Dictionary<int, SolVersion>
                {
                    { INDEX_DEF, oldVersion },
                    { INDEX_AMF0, SolVersion.AMF0 },
                    { INDEX_AMF3, SolVersion.AMF3 },
                };

                var sfd = new Microsoft.Win32.SaveFileDialog
                {
                    Filter = $"{LanguageService.GetString("common_solFile")}|*.sol|" +
                             $"{LanguageService.GetString("solEditor_amf0SolFile")}|*.sol|" +
                             $"{LanguageService.GetString("solEditor_amf3SolFile")}|*.sol",
                    FileName = SolName,
                };

                if (sfd.ShowDialog() == true)
                {
                    UpdateSolData();
                    _file.Path = sfd.FileName;
                    _file.Version = dicIndexToVersion[sfd.FilterIndex];
                    _file.Save();
                    RaisePropertyChanged(nameof(FilePath));
                    RaisePropertyChanged(nameof(FileFormat));
                    Status = SolEditorStatus.Saved;
                }
            }
            catch (Exception e)
            {
                LogHelper.LogError($"Save SOL file failed: {_file.Path}", e);

                _file.Path = oldPath;
                _file.Version = oldVersion;
                WindowManager.ShowError(e.Message);
            }
        }

        private void RemoveItem(SolNodeViewModel target)
        {
            var msg = LanguageService.GetFormattedString("message_removeItem", target.DisplayName);

            WindowManager.Confirm(msg, callback: result =>
            {
                if (result == true)
                    target.Remove();
            });
        }

        private bool VerifyItemName(SolNodeViewModel parent, string name, SolNodeViewModel renamedItem = null)
        {
            if (string.IsNullOrEmpty(name))
            {
                WindowManager.ShowError(LanguageService.GetString("error_keyOrPropEmpty"));
                return false;
            }
            if (parent.Children.Any(item => item != renamedItem && item.Name is string itemName && itemName == name))
            {
                WindowManager.ShowError(LanguageService.GetFormattedString("error_keyOrPropAreadyExists", name));
                return false;
            }
            return true;
        }

        private void AddChild(SolNodeViewModel target)
        {
            var nameVerifier = new Func<string, bool>(name => VerifyItemName(target, name));

            var addItemCallback = new Action<bool?, string, SolTypeDesc>((result, name, typeDesc) =>
            {
                if (result == true)
                    target.AddChild(name, typeDesc.CreateInstance());
            });

            if (target.Value is SolFileWrapper || target.Value is SolObject)
            {
                WindowManager.ShowAddSolItemDialog(
                    verifyName: nameVerifier,
                    callback: addItemCallback);
            }
            else if (target.Value is SolArray arr)
            {
                if (arr.AssocPortion.Count == 0 && arr.DensePortion.Count == 0)
                { // empty array
                    WindowManager.ShowAddSolArrayItem(
                        canChangeArrayType: true,
                        isAssocArrayItem: false,
                        verifyName: name => name == null || nameVerifier(name), // name is null when adding items to dense array
                        callback: addItemCallback);
                }
                else if (arr.AssocPortion.Count != 0)
                { // assoc array
                    WindowManager.ShowAddSolArrayItem(
                        canChangeArrayType: false,
                        isAssocArrayItem: true,
                        verifyName: nameVerifier,
                        callback: addItemCallback);
                }
                else
                { // dense array
                    WindowManager.ShowAddSolArrayItem(
                        canChangeArrayType: false,
                        isAssocArrayItem: false,
                        callback: addItemCallback);
                }
            }
        }

        private void EditText(SolNodeViewModel target)
        {
            if (target.Value is string str)
            {
                WindowManager.ShowTextEditor(target.DisplayName, str,
                    callback: (result, text) =>
                    {
                        if (result == true && str != text)
                        {
                            target.Value = text;
                            Status = SolEditorStatus.Modified;
                        }
                    });
                return;
            }

            var xmlVerifier = new Func<string, bool>(text =>
            {
                bool result = true;
                try
                {
                    new XmlDocument().LoadXml(text);
                }
                catch (XmlException e)
                {
                    WindowManager.ShowError(e.Message);
                    result = false;
                }
                return result;
            });

            if (target.Value is SolXmlDoc xmlDoc)
            {
                WindowManager.ShowTextEditor(target.DisplayName, xmlDoc.Data, xmlVerifier,
                    callback: (result, text) =>
                    {
                        if (result == true && xmlDoc.Data != text)
                        {
                            target.Value = new SolXmlDoc(text);
                            Status = SolEditorStatus.Modified;
                        }
                    });
            }
            else if (target.Value is SolXml xml)
            {
                WindowManager.ShowTextEditor(target.DisplayName, xml.Data, xmlVerifier,
                    callback: (result, text) =>
                    {
                        if (result == true && xml.Data != text)
                        {
                            target.Value = new SolXml(text);
                            Status = SolEditorStatus.Modified;
                        }
                    });
            }
        }

        private void ImportBinary(SolNodeViewModel target)
        {
            if (!(target.Value is byte[]))
            {
                return;
            }

            try
            {
                var ofd = new Microsoft.Win32.OpenFileDialog
                {
                    Filter = $"{LanguageService.GetString("common_allFiles")}|*.*"
                };

                if (ofd.ShowDialog() == true)
                {
                    target.Value = File.ReadAllBytes(ofd.FileName);
                    Status = SolEditorStatus.Modified;
                }
            }
            catch (Exception e)
            {
                LogHelper.LogError("Import binary data failed", e);
                WindowManager.ShowError(e.Message);
            }
        }

        private void ExportBinary(SolNodeViewModel target)
        {
            if (!(target.Value is byte[]))
            {
                return;
            }

            try
            {
                var sfd = new Microsoft.Win32.SaveFileDialog
                {
                    Filter = $"{LanguageService.GetString("common_allFiles")}|*.*",
                    FileName = target.DisplayName
                };

                if (sfd.ShowDialog() == true)
                {
                    var data = target.Value as byte[];
                    File.WriteAllBytes(sfd.FileName, data);
                }
            }
            catch (Exception e)
            {
                LogHelper.LogError("Export binary data failed", e);
                WindowManager.ShowError(e.Message);
            }
        }

        private void RenameItem(SolNodeViewModel target)
        {
            if (target.Name is string name)
            {
                var msg = LanguageService.GetFormattedString("message_renameItem", target.DisplayName);

                WindowManager.Prompt(message: msg, defaultInputText: name, callback: (result, newName) =>
                {
                    if (result == true && (target.Parent == null || VerifyItemName(target.Parent, newName, target)))
                    {
                        try { target.Name = newName; }
                        catch (Exception e) { WindowManager.ShowError(e.Message); }
                    }
                });
            }
        }

        private void MoveUp(SolNodeViewModel target)
        {
            if (target.Name is int index
                && target.Parent?.Value is SolArray arr)
            {
                target.Name = Math.Max(0, index - 1);
            }
        }

        private void MoveDown(SolNodeViewModel target)
        {
            if (target.Name is int index
                && target.Parent?.Value is SolArray arr)
            {
                target.Name = Math.Min(arr.DensePortion.Count - 1, index + 1);
            }
        }

        private void MoveToTop(SolNodeViewModel target)
        {
            if (target.Name is int index
                && target.Parent?.Value is SolArray arr)
            {
                target.Name = 0;
            }
        }

        private void MoveToBottom(SolNodeViewModel target)
        {
            if (target.Name is int index
                && target.Parent?.Value is SolArray arr)
            {
                target.Name = arr.DensePortion.Count - 1;
            }
        }

        private void OnNodeChanged(object sender, SolNodeChangeType type)
        {
            Status = SolEditorStatus.Modified;
        }
    }
}
