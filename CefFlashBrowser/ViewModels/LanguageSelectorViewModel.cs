using CefFlashBrowser.Services;
using Mzying2001.SimpleMvvm;
using Mzying2001.SimpleMvvm.Command;
using Mzying2001.SimpleMvvm.Ioc;
using System.Collections.Generic;

namespace CefFlashBrowser.ViewModels
{
    public class LanguageSelectorViewModel : ViewModelBase
    {
        private LanguageService LanguageService
        {
            get => SimpleIoc.Global.GetInstance<LanguageService>();
        }

        public DelegateCommand SetLanguageCommand { get; set; }

        public ICollection<string> LanguageList { get; }

        public LanguageSelectorViewModel()
        {
            LanguageList = LanguageService.GetSupportedLanguage();
            SetLanguageCommand = new DelegateCommand<string>(SetLanguage);
        }

        private void SetLanguage(string language)
        {
            if (language != null)
            {
                LanguageService.SetCurrentLanguage(language);
            }
        }
    }
}
