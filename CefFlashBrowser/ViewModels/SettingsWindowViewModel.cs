using CefFlashBrowser.Data;
using CefFlashBrowser.Models;
using CefFlashBrowser.Services;
using CefFlashBrowser.Utils;
using Mzying2001.SimpleMvvm;
using Mzying2001.SimpleMvvm.Command;
using Mzying2001.SimpleMvvm.Ioc;
using Mzying2001.SimpleMvvm.Messaging;
using System;
using System.Collections.Generic;

namespace CefFlashBrowser.ViewModels
{
    public class SettingsWindowViewModel : ViewModelBase
    {
        private LanguageService LanguageService
        {
            get => SimpleIoc.Global.GetInstance<LanguageService>();
        }

        public DelegateCommand DeleteCacheCommand { get; set; }
        public DelegateCommand PopupAboutCefCommand { get; set; }
        public DelegateCommand AskRestartAppCommand { get; set; }

        public List<ItemViewModel<NavigationType>> NavigationTypes { get; } = new List<ItemViewModel<NavigationType>>
        {
            new ItemViewModel<NavigationType>(NavigationType.Automatic, "navigationType_auto"),
            new ItemViewModel<NavigationType>(NavigationType.SearchOnly, "navigationType_searchOnly"),
            new ItemViewModel<NavigationType>(NavigationType.NavigateOnly, "navigationType_navigateOnly")
        };

        public NavigationType CurrentNavigationType
        {
            get => GlobalData.Settings.NavigationType;
            set
            {
                if (GlobalData.Settings.NavigationType != value)
                {
                    GlobalData.Settings.NavigationType = value;
                    RaisePropertyChanged();
                }
            }
        }

        public List<ItemViewModel<SearchEngine>> SearchEngines { get; } = new List<ItemViewModel<SearchEngine>>
        {
            new ItemViewModel<SearchEngine>(SearchEngine.Baidu, "searchEngine_baidu"),
            new ItemViewModel<SearchEngine>(SearchEngine.DuckDuckGo, "searchEngine_duckDuckGo"),
            new ItemViewModel<SearchEngine>(SearchEngine.Google, "searchEngine_google"),
            new ItemViewModel<SearchEngine>(SearchEngine.Bing, "searchEngine_bing"),
            //new ItemViewModel<SearchEngine>(SearchEngine.Sogou, "searchEngine_sogou"),
            //new ItemViewModel<SearchEngine>(SearchEngine.So360, "searchEngine_so360"),
            new ItemViewModel<SearchEngine>(SearchEngine.Yandex, "searchEngine_yandex"),
            new ItemViewModel<SearchEngine>(SearchEngine.Bilibili, "searchEngine_bilibili"),
            new ItemViewModel<SearchEngine>(SearchEngine.Game4399, "searchEngine_game4399")
        };

        public SearchEngine CurrentSearchEngine
        {
            get => GlobalData.Settings.SearchEngine;
            set
            {
                if (GlobalData.Settings.SearchEngine != value)
                {
                    GlobalData.Settings.SearchEngine = value;
                    RaisePropertyChanged();
                }
            }
        }

        public List<ItemViewModel<NewPageBehavior>> NewPageBehaviors { get; } = new List<ItemViewModel<NewPageBehavior>>
        {
            new ItemViewModel<NewPageBehavior>(NewPageBehavior.NewTab, "newPageBehavior_newTab"),
            new ItemViewModel<NewPageBehavior>(NewPageBehavior.NewWindow, "newPageBehavior_newWindow"),
            new ItemViewModel<NewPageBehavior>(NewPageBehavior.OriginalWindow, "newPageBehavior_originalWindow")
        };

        public NewPageBehavior CurrentNewPageBehavior
        {
            get => GlobalData.Settings.NewPageBehavior;
            set
            {
                if (GlobalData.Settings.NewPageBehavior != value)
                {
                    GlobalData.Settings.NewPageBehavior = value;
                    RaisePropertyChanged();
                }
            }
        }

        public List<ItemViewModel<Theme>> Themes { get; } = new List<ItemViewModel<Theme>>
        {
            new ItemViewModel<Theme>(Theme.Light, "theme_light"),
            new ItemViewModel<Theme>(Theme.Dark, "theme_dark")
        };

        public Theme CurrentTheme
        {
            get => GlobalData.Settings.Theme;
            set
            {
                if (GlobalData.Settings.Theme != value)
                {
                    GlobalData.Settings.Theme = value;
                    RaisePropertyChanged();
                    ThemeManager.ChangeTheme(value);
                    Messenger.Global.Send(MessageTokens.REDRAW_ALL_FRAMES, null);
                }
            }
        }

        public bool EnableFakeFlashVersion
        {
            get => GlobalData.Settings.FakeFlashVersionSetting.Enable;
            set
            {
                if (GlobalData.Settings.FakeFlashVersionSetting.Enable != value)
                {
                    GlobalData.Settings.FakeFlashVersionSetting.Enable = value;
                    RaisePropertyChanged();
                }
            }
        }

        public string FakeFlashVersion
        {
            get => GlobalData.Settings.FakeFlashVersionSetting.FlashVersion;
            set
            {
                if (GlobalData.Settings.FakeFlashVersionSetting.FlashVersion != value)
                {
                    GlobalData.Settings.FakeFlashVersionSetting.FlashVersion = value;
                    RaisePropertyChanged();
                }
            }
        }

        private static string ChromeArch
        {
            get => Environment.Is64BitProcess ? "; Win64; x64"
                 : Environment.Is64BitOperatingSystem ? "; WOW64" : "";
        }

        public List<UserAgentPreset> UserAgentPresets { get; } = new List<UserAgentPreset>
        {
            // Internet Explorer
            new UserAgentPreset("Internet Explorer 9",  "Mozilla/5.0 (compatible; MSIE 9.0; Windows NT 6.1; Trident/5.0)"),
            new UserAgentPreset("Internet Explorer 10", "Mozilla/5.0 (compatible; MSIE 10.0; Windows NT 6.1; Trident/6.0)"),
            new UserAgentPreset("Internet Explorer 11", "Mozilla/5.0 (Windows NT 10.0; Trident/7.0; rv:11.0) like Gecko"),
            // Chrome
            new UserAgentPreset("Chrome 69",  $"Mozilla/5.0 (Windows NT 10.0{ChromeArch}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36"),
            new UserAgentPreset("Chrome 87",  $"Mozilla/5.0 (Windows NT 10.0{ChromeArch}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/87.0.4280.141 Safari/537.36"),
            new UserAgentPreset("Chrome 109", $"Mozilla/5.0 (Windows NT 10.0{ChromeArch}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/109.0.0.0 Safari/537.36"),
            // Firefox
            new UserAgentPreset("Firefox 52",  "Mozilla/5.0 (Windows NT 10.0; rv:52.0) Gecko/20100101 Firefox/52.0"),
            new UserAgentPreset("Firefox 78",  "Mozilla/5.0 (Windows NT 10.0; rv:78.0) Gecko/20100101 Firefox/78.0"),
            new UserAgentPreset("Firefox 115", "Mozilla/5.0 (Windows NT 10.0; rv:115.0) Gecko/20100101 Firefox/115.0"),
        };

        public bool EnableCustomUserAgent
        {
            get => GlobalData.Settings.UserAgentSetting.EnableCustom;
            set
            {
                if (GlobalData.Settings.UserAgentSetting.EnableCustom != value)
                {
                    GlobalData.Settings.UserAgentSetting.EnableCustom = value;
                    RaisePropertyChanged();
                }
            }
        }

        public string UserAgent
        {
            get => GlobalData.Settings.UserAgentSetting.UserAgent;
            set
            {
                if (GlobalData.Settings.UserAgentSetting.UserAgent != value)
                {
                    GlobalData.Settings.UserAgentSetting.UserAgent = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool EnableProxy
        {
            get => GlobalData.Settings.ProxySettings.EnableProxy;
            set
            {
                if (GlobalData.Settings.ProxySettings.EnableProxy != value)
                {
                    GlobalData.Settings.ProxySettings.EnableProxy = value;
                    RaisePropertyChanged();
                }
            }
        }

        public ProxySettings ProxySettings
        {
            get => GlobalData.Settings.ProxySettings;
            set
            {
                if (GlobalData.Settings.ProxySettings != value)
                {
                    GlobalData.Settings.ProxySettings = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool DisableOnBeforeUnloadDialog
        {
            get => GlobalData.Settings.DisableOnBeforeUnloadDialog;
            set
            {
                if (GlobalData.Settings.DisableOnBeforeUnloadDialog != value)
                {
                    GlobalData.Settings.DisableOnBeforeUnloadDialog = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool DisableFullscreen
        {
            get => GlobalData.Settings.DisableFullscreen;
            set
            {
                if (GlobalData.Settings.DisableFullscreen != value)
                {
                    GlobalData.Settings.DisableFullscreen = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool HideMainWindowOnBrowsing
        {
            get => GlobalData.Settings.HideMainWindowOnBrowsing;
            set
            {
                if (GlobalData.Settings.HideMainWindowOnBrowsing != value)
                {
                    GlobalData.Settings.HideMainWindowOnBrowsing = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool FollowSystemTheme
        {
            get => GlobalData.Settings.FollowSystemTheme;
            set
            {
                if (GlobalData.Settings.FollowSystemTheme != value)
                {
                    GlobalData.Settings.FollowSystemTheme = value;
                    RaisePropertyChanged();
                    ThemeManager.ChangeTheme(value ? ThemeManager.GetSystemTheme() : GlobalData.Settings.Theme);
                    Messenger.Global.Send(MessageTokens.REDRAW_ALL_FRAMES, null);
                }
            }
        }

        public bool EnableIntegratedDevTools
        {
            get => GlobalData.Settings.EnableIntegratedDevTools;
            set
            {
                if (GlobalData.Settings.EnableIntegratedDevTools != value)
                {
                    GlobalData.Settings.EnableIntegratedDevTools = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool SaveZoomLevel
        {
            get => GlobalData.Settings.SaveZoomLevel;
            set
            {
                if (GlobalData.Settings.SaveZoomLevel != value)
                {
                    GlobalData.Settings.SaveZoomLevel = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool AlwaysShowTabStrip
        {
            get => GlobalData.Settings.AlwaysShowTabStrip;
            set
            {
                if (GlobalData.Settings.AlwaysShowTabStrip != value)
                {
                    GlobalData.Settings.AlwaysShowTabStrip = value;
                    RaisePropertyChanged();
                    Messenger.Global.Send(MessageTokens.TAB_STRIP_VISIBILITY_CHANGED, null);
                }
            }
        }

        public bool EnableCoreJsPolyfills
        {
            get => GlobalData.Settings.EnableCoreJsPolyfills;
            set
            {
                if (GlobalData.Settings.EnableCoreJsPolyfills != value)
                {
                    GlobalData.Settings.EnableCoreJsPolyfills = value;
                    RaisePropertyChanged();
                }
            }
        }

        public List<ItemViewModel<BrowserGraphicsMode>> BrowserGraphicsModes { get; } = new List<ItemViewModel<BrowserGraphicsMode>>
        {
            new ItemViewModel<BrowserGraphicsMode>(BrowserGraphicsMode.Auto, "browserGraphicsMode_auto"),
            new ItemViewModel<BrowserGraphicsMode>(BrowserGraphicsMode.Direct3D11, "browserGraphicsMode_direct3D11"),
            new ItemViewModel<BrowserGraphicsMode>(BrowserGraphicsMode.OpenGL, "browserGraphicsMode_openGL"),
            new ItemViewModel<BrowserGraphicsMode>(BrowserGraphicsMode.Disabled, "settings_disableGpuAcceleration")
        };

        public BrowserGraphicsMode CurrentBrowserGraphicsMode
        {
            get => GlobalData.Settings.BrowserGraphicsMode;
            set
            {
                if (GlobalData.Settings.BrowserGraphicsMode != value)
                {
                    GlobalData.Settings.BrowserGraphicsMode = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool DisableBrowserContextMenu
        {
            get => GlobalData.Settings.DisableBrowserContextMenu;
            set
            {
                if (GlobalData.Settings.DisableBrowserContextMenu != value)
                {
                    GlobalData.Settings.DisableBrowserContextMenu = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool EnableUserScripts
        {
            get => GlobalData.Settings.EnableUserScripts;
            set
            {
                if (GlobalData.Settings.EnableUserScripts != value)
                {
                    GlobalData.Settings.EnableUserScripts = value;
                    RaisePropertyChanged();
                }
            }
        }

        public bool TrustedUserScriptPageWorld
        {
            get => GlobalData.Settings.TrustedUserScriptPageWorld;
            set
            {
                if (GlobalData.Settings.TrustedUserScriptPageWorld != value)
                {
                    GlobalData.Settings.TrustedUserScriptPageWorld = value;
                    RaisePropertyChanged();
                }
            }
        }

        public List<ItemViewModel<UserScriptPermissionBehavior>> UserScriptPermissionBehaviors { get; } = new List<ItemViewModel<UserScriptPermissionBehavior>>
        {
            new ItemViewModel<UserScriptPermissionBehavior>(UserScriptPermissionBehavior.Prompt, "userScriptPermissionBehavior_prompt"),
            new ItemViewModel<UserScriptPermissionBehavior>(UserScriptPermissionBehavior.Allow, "userScriptPermissionBehavior_allow"),
            new ItemViewModel<UserScriptPermissionBehavior>(UserScriptPermissionBehavior.Deny, "userScriptPermissionBehavior_deny")
        };

        public UserScriptPermissionBehavior DefaultUserScriptPermissionBehavior
        {
            get => GlobalData.Settings.DefaultUserScriptPermissionBehavior;
            set
            {
                if (GlobalData.Settings.DefaultUserScriptPermissionBehavior != value)
                {
                    GlobalData.Settings.DefaultUserScriptPermissionBehavior = value;
                    RaisePropertyChanged();
                }
            }
        }

        private void DeleteCache()
        {
            WindowManager.Confirm(LanguageService.GetString("message_deleteCache"), callback: result =>
            {
                if (result != true)
                    return;

                while (true)
                {
                    try
                    {
                        Messenger.Global.Send(MessageTokens.CLOSE_ALL_BROWSERS, null);
                        Messenger.Global.Send(MessageTokens.CLOSE_MAINWINDOW, null);
                        Program.StopUserScriptsForExit();

                        if (CefSharp.Cef.IsInitialized)
                            CefSharp.Cef.Shutdown();

                        DirectoryHelper.MoveDirectoryContentsToPendingDelete(GlobalData.CachesPath, GlobalData.SharedObjectsPath);
                        break;
                    }
                    catch (Exception e)
                    {
                        LogHelper.LogError("Delete cache failed", e);

                        string msg = string.Format("{0}\n\n{1}:\n{2}",
                            LanguageService.GetString("error_deleteCachesRetry"), LanguageService.GetString("error_message"), e.Message);

                        bool retry = false;
                        WindowManager.Confirm(msg, LanguageService.GetString("common_error"), tmp => retry = tmp ?? false);

                        if (!retry) { break; }
                    }
                }

                Program.Restart();
            });
        }

        private void PopupAboutCef()
        {
            WindowManager.ShowPopupWebPage("chrome://version/");
        }

        private void AskRestartApp()
        {
            WindowManager.Confirm(LanguageService.GetString("message_restart"), callback: result =>
            {
                if (result == true)
                {
                    Messenger.Global.Send(MessageTokens.CLOSE_ALL_BROWSERS, null);
                    Program.Restart();
                }
            });
        }

        public SettingsWindowViewModel()
        {
            DeleteCacheCommand = new DelegateCommand(DeleteCache);
            PopupAboutCefCommand = new DelegateCommand(PopupAboutCef);
            AskRestartAppCommand = new DelegateCommand(AskRestartApp);
        }
    }
}
