using Mzying2001.SimpleMvvm;
using Mzying2001.SimpleMvvm.Command;
using System;

namespace CefFlashBrowser.ViewModels
{
    public sealed class UserScriptMenuCommand : ViewModelBase
    {
        public DelegateCommand InvokeCommand { get; }


        public string ScriptKey { get; }
        public string Name { get; }
        public string Description { get; }
        public string ScriptIconUrl { get; }
        public string ScriptIconInitial => UserScriptItemViewModel.GetIconInitial(ScriptName);

        private string _scriptName;
        public string ScriptName
        {
            get => _scriptName;
            internal set
            {
                if (UpdateValue(ref _scriptName, value))
                    RaisePropertyChanged(nameof(ScriptIconInitial));
            }
        }

        private bool _staysOpenOnClick;
        public bool StaysOpenOnClick
        {
            get => _staysOpenOnClick;
            internal set => UpdateValue(ref _staysOpenOnClick, value);
        }

        public UserScriptMenuCommand(string scriptKey, string scriptName, string name, string description,
            Action<UserScriptMenuCommand> invoke, string scriptIconUrl = null)
        {
            ScriptKey = scriptKey;
            _scriptName = scriptName;
            Name = name;
            Description = description;
            ScriptIconUrl = scriptIconUrl;
            InvokeCommand = new DelegateCommand(() => invoke(this));
        }
    }
}
