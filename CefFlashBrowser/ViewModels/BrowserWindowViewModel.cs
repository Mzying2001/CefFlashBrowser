using CefFlashBrowser.Browser;
using CefFlashBrowser.Data;
using CefFlashBrowser.FlashBrowser;
using CefFlashBrowser.Models;
using CefFlashBrowser.Services;
using CefFlashBrowser.Utils;
using Mzying2001.SimpleMvvm;
using Mzying2001.SimpleMvvm.Command;
using Mzying2001.SimpleMvvm.Ioc;
using Mzying2001.SimpleMvvm.Messaging;
using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Collections.Specialized;
using System.IO;
using System.Text;

namespace CefFlashBrowser.ViewModels
{
    public class BrowserWindowViewModel : ViewModelBase
    {
        public DelegateCommand OpenUserScriptManagerCommand { get; set; }
        public DelegateCommand ShowMainWindowCommand { get; set; }
        public DelegateCommand ViewSourceCommand { get; set; }
        public DelegateCommand OpenInDefaultBrowserCommand { get; set; }
        public DelegateCommand SearchAddressCommand { get; }
        public DelegateCommand CreateShortcutCommand { get; set; }
        public DelegateCommand AddFavoriteCommand { get; set; }
        public DelegateCommand ToggleLoadingStateCommand { get; set; }
        public DelegateCommand OpenInSwfPlayerCommand { get; set; }
        public DelegateCommand DownloadPageSwfCommand { get; set; }
        public DelegateCommand NewBrowserWindowCommand { get; set; }
        public DelegateCommand OpenTabInNewWindowCommand { get; set; }
        public DelegateCommand AddBrowserCommand { get; set; }
        public DelegateCommand CloseBrowserCommand { get; set; }
        public DelegateCommand CloseOtherBrowsersCommand { get; set; }
        public DelegateCommand DuplicateBrowserCommand { get; set; }
        public DelegateCommand SelectNextBrowserCommand { get; set; }
        public DelegateCommand SelectPreviousBrowserCommand { get; set; }
        public DelegateCommand ToggleDevToolsCommand { get; set; }
        public DelegateCommand ToggleFullscreenCommand { get; set; }
        public DelegateCommand ToggleMuteCommand { get; set; }
        public DelegateCommand OpenFindPopupCommand { get; set; }
        public DelegateCommand CloseFindPopupCommand { get; set; }
        public DelegateCommand FindNextTextCommand { get; set; }
        public DelegateCommand FindPrevTextCommand { get; set; }



        private readonly ObservableCollection<BrowserViewModel> _browsers;
        public ReadOnlyObservableCollection<BrowserViewModel> Browsers { get; }

        private readonly Dictionary<BrowserViewModel, BrowserViewModel> _browserOpeners;

        private bool _isClosing;
        public bool IsClosing
        {
            get => _isClosing;
            internal set => UpdateValue(ref _isClosing, value);
        }

        private BrowserViewModel _currentBrowser;
        public BrowserViewModel CurrentBrowser
        {
            get => _currentBrowser;
            set
            {
                if (ReferenceEquals(_currentBrowser, value))
                    return;

                if (value == null ? _browsers.Count != 0 : !_browsers.Contains(value))
                    throw new ArgumentException("The current browser must belong to this window.", nameof(value));

                _currentBrowser?.StopFinding(true);
                _currentBrowser?.ExitFullScreen();
                ShowFindPopup = false;

                if (value == null)
                    Fullscreen = false;

                UpdateValue(ref _currentBrowser, value);
            }
        }

        private bool _showFindPopup = false;
        public bool ShowFindPopup
        {
            get => _showFindPopup;
            set => UpdateValue(ref _showFindPopup, value);
        }

        private string _textToFind = string.Empty;
        public string TextToFind
        {
            get => _textToFind;
            set => UpdateValue(ref _textToFind, value);
        }

        private bool _fullscreen = false;
        public bool Fullscreen
        {
            get => _fullscreen;
            set
            {
                if (UpdateValue(ref _fullscreen, value))
                {
                    Messenger.Global.Send(MessageTokens.FULLSCREEN_CHANGED, this);
                }
            }
        }

        public bool ShowTabStrip
        {
            get => GlobalData.Settings.AlwaysShowTabStrip || Browsers.Count > 1;
        }


        public void ShowMainWindow()
        {
            WindowManager.ShowMainWindow();
        }

        public void ViewSource(BrowserViewModel browser)
        {
            if (IsClosing || !IsBrowserReady(browser) || !_browsers.Contains(browser))
                return;

            var behavior = GlobalData.Settings.NewPageBehavior == NewPageBehavior.NewWindow
                ? NewPageBehavior.NewWindow : NewPageBehavior.NewTab;

            if (behavior == NewPageBehavior.NewWindow)
                browser.ExitFullScreen();

            OnNewPage(browser, UrlHelper.GetViewSourceAddress(browser.Address), behaviorOverride: behavior);
        }

        public void OpenInDefaultBrowser(string url)
        {
            WindowManager.OpenInDefaultBrowser(url);
        }

        private void SearchAddress(string text)
        {
            var current = CurrentBrowser;
            var browser = current?.Browser;

            if (IsClosing || string.IsNullOrWhiteSpace(text) || browser == null || current.IsClosing || browser.IsDisposed)
                return;

            browser.Load(UrlHelper.GetSearchUrl(GlobalData.Settings.SearchEngine, text.Trim()));
        }

        private static bool IsBrowserReady(BrowserViewModel browser)
        {
            return browser?.IsBrowserReady() ?? false;
        }

        private static string ReplaceInvalidFileNameChars(string str, char replaceChar = '_')
        {
            if (string.IsNullOrEmpty(str))
                return str;

            var builder = new StringBuilder(str);
            var invalidChars = new HashSet<char>(Path.GetInvalidFileNameChars());

            if (invalidChars.Contains(replaceChar))
                replaceChar = '_';

            for (int i = 0; i < builder.Length; i++)
            {
                if (invalidChars.Contains(builder[i]))
                    builder[i] = replaceChar;
            }

            return builder.ToString();
        }

        public void CreateShortcut(BrowserViewModel browser)
        {
            if (!IsBrowserReady(browser))
                return;

            var title = ReplaceInvalidFileNameChars(browser.Title);

            var sfd = new Microsoft.Win32.SaveFileDialog()
            {
                FileName = title,
                Filter = $"{SimpleIoc.Global.GetInstance<LanguageService>().GetString("common_shortcut")}|*.lnk",
            };

            if (sfd.ShowDialog() == true)
            {
                var path = GetType().Assembly.Location;
                var arg = browser.Address;
                var fileName = sfd.FileName;

                try
                {
                    ShortcutHelper.Create(fileName, path, arg);
                }
                catch (Exception e)
                {
                    LogHelper.LogError($"Failed to create shortcut: {fileName}", e);
                    WindowManager.ShowError(e.Message);
                }
            }
        }

        public void AddFavorite(BrowserViewModel browser)
        {
            if (!IsBrowserReady(browser))
                return;

            var vm = new AddFavoriteDialogViewModel
            {
                Name = browser.Title,
                Url = browser.Address,
            };

            if (WindowManager.ShowAddFavoriteDialog(vm))
            {
                SimpleIoc.Global.GetInstance<FavoritesService>().Favorites.Add(vm.Website.Clone());
            }
        }

        public void ToggleLoadingState(BrowserViewModel browser)
        {
            if (!IsBrowserReady(browser))
                return;

            var webBrowser = browser.Browser;

            if (webBrowser.IsLoading)
            {
                _ = WinformCefSharp4WPF.CefBrowserNavigation.RunAsync(
                    webBrowser, nativeBrowser => nativeBrowser.StopLoad());
            }
            else
            {
                _ = WinformCefSharp4WPF.CefBrowserNavigation.RunAsync(webBrowser, nativeBrowser =>
                {
                    if (nativeBrowser.GetHost()?.GetVisibleNavigationEntry()?.IsValid == true)
                        nativeBrowser.Reload(false);
                });
            }
        }

        public void OpenInSwfPlayer(string url)
        {
            WindowManager.ShowSwfPlayer(url);
        }

        private async void OpenPageSwf(SwfResourceRecord resource)
        {
            if (IsClosing || resource == null || !(CurrentBrowser?.Browser is ChromiumFlashBrowser browser)
                || !browser.PageSwfs.Contains(resource))
                return;

            var context = await SwfPageContext.TryReadAsync(browser, resource);

            if (!IsClosing && !browser.Dispatcher.HasShutdownStarted)
            {
                WindowManager.ShowSwfPlayer(resource.Url, context);
            }
        }

        private void DownloadPageSwf(SwfResourceRecord resource)
        {
            var current = CurrentBrowser;

            if (IsClosing || resource == null || !IsBrowserReady(current)
                || !(current.Browser is ChromiumFlashBrowser browser) || !browser.PageSwfs.Contains(resource))
                return;

            _ = WinformCefSharp4WPF.CefBrowserNavigation.RunAsync(browser, nativeBrowser =>
            {
                var host = nativeBrowser.GetHost();
                if (host != null && !host.IsDisposed)
                    host.StartDownload(resource.Url);
            });
        }

        private void NewBrowserWindowCommandImpl()
        {
            if (!IsClosing)
            {
                WindowManager.ShowBrowser(GetDefaultNewTabAddress());
            }
        }

        public void NewBrowserWindow(string url)
        {
            if (!IsClosing)
            {
                WindowManager.ShowBrowser(string.IsNullOrEmpty(url) ? "about:blank" : url);
            }
        }

        private BrowserViewModel InsertBrowser(int index, string address, bool activate, BrowserViewModel source = null)
        {
            if (IsClosing)
            {
                throw new InvalidOperationException(
                    "Cannot add a browser while the window is closing.");
            }

            var browser = SimpleIoc.Global.GetInstance<BrowserViewModel>(address);

            if (source != null)
            {
                _browserOpeners.Add(browser, source);
            }

            _browsers.Insert(index, browser);

            if (activate || CurrentBrowser == null)
            {
                CurrentBrowser = browser;
            }

            return browser;
        }

        public BrowserViewModel AddBrowser(string address = "about:blank", bool activate = true)
        {
            return InsertBrowser(_browsers.Count, address, activate);
        }

        internal BrowserViewModel OpenUserScriptTab(BrowserViewModel source, string address, bool active,
            bool insert, bool setParent, int? insertIndex)
        {
            if (source != null && !_browsers.Contains(source))
                throw new InvalidOperationException("The source tab is no longer available.");

            var index = insertIndex.HasValue ? Math.Min(insertIndex.Value, _browsers.Count)
                : insert && source != null ? _browsers.IndexOf(source) + 1 : _browsers.Count;

            return InsertBrowser(index, address, active, setParent ? source : null);
        }

        private void AddBrowserCommandImpl(string address)
        {
            if (!IsClosing)
            {
                AddBrowser(address ?? GetDefaultNewTabAddress());
            }
        }

        private static string GetDefaultNewTabAddress()
        {
            var settings = GlobalData.Settings;
            var configuredAddress = settings.NewTabAddress;

            return string.IsNullOrWhiteSpace(configuredAddress)
                ? UrlHelper.GetSearchEngineHomepage(settings.SearchEngine) : configuredAddress;
        }

        public void CloseBrowser(BrowserViewModel browser)
        {
            if (!IsClosing && browser != null && _browsers.Contains(browser))
            {
                Messenger.Global.Send(MessageTokens.CLOSE_BROWSER, browser);
            }
        }

        public void CloseOtherBrowsers(BrowserViewModel browser)
        {
            if (!IsClosing && browser != null && _browsers.Contains(browser) && _browsers.Count > 1)
            {
                Messenger.Global.Send(MessageTokens.CLOSE_OTHER_BROWSERS, browser);
            }
        }

        public void DuplicateBrowser(BrowserViewModel browser)
        {
            if (IsClosing || browser == null || !_browsers.Contains(browser))
                return;

            InsertBrowser(_browsers.IndexOf(browser) + 1,
                string.IsNullOrEmpty(browser.Address) ? "about:blank" : browser.Address, true, browser);
        }

        public void MoveBrowser(BrowserViewModel browser, int index)
        {
            if (IsClosing || browser == null || index < 0 || index >= _browsers.Count)
                return;

            var oldIndex = _browsers.IndexOf(browser);
            if (oldIndex >= 0 && oldIndex != index)
            {
                _browsers.Move(oldIndex, index);
            }
        }

        public void SelectBrowser(int offset)
        {
            if (IsClosing || _browsers.Count == 0)
                return;

            var index = (_browsers.IndexOf(CurrentBrowser) + offset) % _browsers.Count;

            if (index < 0)
                index += _browsers.Count;

            CurrentBrowser = _browsers[index];
        }

        internal void RemoveBrowser(BrowserViewModel browser)
        {
            var index = _browsers.IndexOf(browser);
            if (index < 0)
                return;

            bool wasCurrent = ReferenceEquals(CurrentBrowser, browser);
            _browserOpeners.TryGetValue(browser, out var opener);

            _browsers.RemoveAt(index);
            _browserOpeners.Remove(browser);

            foreach (var child in _browsers)
            {
                if (_browserOpeners.TryGetValue(child, out var source) && ReferenceEquals(source, browser))
                {
                    _browserOpeners.Remove(child);
                }
            }

            if (wasCurrent)
            {
                CurrentBrowser = (opener != null && _browsers.Contains(opener)) ? opener
                    : (_browsers.Count == 0 ? null : _browsers[Math.Min(index, _browsers.Count - 1)]);
            }

            browser.MarkClosed();
        }

        public void ToggleDevTools(BrowserViewModel browser)
        {
            if (IsBrowserReady(browser))
            {
                browser.ToggleDevTools();
            }
        }

        public void ToggleMute(BrowserViewModel browser)
        {
            if (IsBrowserReady(browser))
            {
                browser.ToggleMute();
            }
        }

        public void ToggleFullscreen(BrowserViewModel browser)
        {
            if (!IsBrowserReady(browser))
                return;

            if (!Fullscreen)
            {
                Fullscreen = true;
            }
            else
            {
                browser.ExitFullScreen();
                Fullscreen = false;
            }
        }

        public void OnNewPage(BrowserViewModel source, string url, bool activate = true, NewPageBehavior? behaviorOverride = null)
        {
            if (IsClosing || source == null || !_browsers.Contains(source))
                return;

            switch (behaviorOverride ?? GlobalData.Settings.NewPageBehavior)
            {
                case NewPageBehavior.NewTab:
                    {
                        InsertBrowser(_browsers.IndexOf(source) + 1, url, activate, source);
                        break;
                    }
                case NewPageBehavior.NewWindow:
                    {
                        if (source == CurrentBrowser)
                            Fullscreen = false;
                        WindowManager.ShowBrowser(url);
                        break;
                    }
                case NewPageBehavior.OriginalWindow:
                    {
                        source.Address = url;
                        break;
                    }
            }
        }

        public void OnPopup(BrowserViewModel source, string url, WindowSizeInfo sizeInfo)
        {
            if (IsClosing || source == null || !_browsers.Contains(source))
                return;

            if (source == CurrentBrowser)
                Fullscreen = false;

            WindowManager.ShowPopupWebPage(url, sizeInfo);
        }

        private void OpenFindPopup()
        {
            if (!ShowFindPopup)
            {
                ShowFindPopup = true;
            }
            else
            {
                Messenger.Global.Send(MessageTokens.FOCUS_FIND_POPUP, this);
            }
        }

        public void FindText(BrowserViewModel browser, bool forward)
        {
            if (!IsBrowserReady(browser))
                return;

            if (string.IsNullOrEmpty(TextToFind))
            {
                browser.StopFinding(true);
            }
            else
            {
                browser.FindText(TextToFind, forward, false, false);
            }
        }

        public void RefreshTabStripVisibility()
        {
            RaisePropertyChanged(nameof(ShowTabStrip));
        }

        private void OnBrowserCollectionChanged(object sender, NotifyCollectionChangedEventArgs e)
        {
            switch (e.Action)
            {
                case NotifyCollectionChangedAction.Add:
                case NotifyCollectionChangedAction.Remove:
                case NotifyCollectionChangedAction.Reset:
                    RefreshTabStripVisibility();
                    break;
            }
        }

        public BrowserWindowViewModel()
        {
            _browsers = new ObservableCollection<BrowserViewModel>();
            _browserOpeners = new Dictionary<BrowserViewModel, BrowserViewModel>();

            _browsers.CollectionChanged += OnBrowserCollectionChanged;

            Browsers = new ReadOnlyObservableCollection<BrowserViewModel>(_browsers);
            AddBrowser(null);

            OpenUserScriptManagerCommand = new DelegateCommand(WindowManager.ShowUserScriptManager);
            ShowMainWindowCommand = new DelegateCommand(ShowMainWindow);
            ViewSourceCommand = new DelegateCommand<BrowserViewModel>(ViewSource);
            OpenInDefaultBrowserCommand = new DelegateCommand<string>(OpenInDefaultBrowser);
            SearchAddressCommand = new DelegateCommand<string>(SearchAddress);
            CreateShortcutCommand = new DelegateCommand<BrowserViewModel>(CreateShortcut);
            AddFavoriteCommand = new DelegateCommand<BrowserViewModel>(AddFavorite);
            ToggleLoadingStateCommand = new DelegateCommand<BrowserViewModel>(ToggleLoadingState);
            OpenInSwfPlayerCommand = new DelegateCommand<SwfResourceRecord>(OpenPageSwf);
            DownloadPageSwfCommand = new DelegateCommand<SwfResourceRecord>(DownloadPageSwf);
            NewBrowserWindowCommand = new DelegateCommand(NewBrowserWindowCommandImpl);
            OpenTabInNewWindowCommand = new DelegateCommand<string>(NewBrowserWindow);
            AddBrowserCommand = new DelegateCommand<string>(AddBrowserCommandImpl);
            CloseBrowserCommand = new DelegateCommand<BrowserViewModel>(CloseBrowser);
            CloseOtherBrowsersCommand = new DelegateCommand<BrowserViewModel>(CloseOtherBrowsers);
            DuplicateBrowserCommand = new DelegateCommand<BrowserViewModel>(DuplicateBrowser);
            SelectNextBrowserCommand = new DelegateCommand(() => SelectBrowser(1));
            SelectPreviousBrowserCommand = new DelegateCommand(() => SelectBrowser(-1));
            ToggleDevToolsCommand = new DelegateCommand<BrowserViewModel>(ToggleDevTools);
            ToggleFullscreenCommand = new DelegateCommand<BrowserViewModel>(ToggleFullscreen);
            ToggleMuteCommand = new DelegateCommand<BrowserViewModel>(ToggleMute);
            OpenFindPopupCommand = new DelegateCommand(OpenFindPopup);
            CloseFindPopupCommand = new DelegateCommand(() => ShowFindPopup = false);
            FindNextTextCommand = new DelegateCommand<BrowserViewModel>(b => FindText(b, true));
            FindPrevTextCommand = new DelegateCommand<BrowserViewModel>(b => FindText(b, false));
        }
    }
}
