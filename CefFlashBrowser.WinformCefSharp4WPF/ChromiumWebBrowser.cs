using CefFlashBrowser.WinformCefSharp4WPF.Internals;
using CefSharp;
using CefSharp.Internals;
using Mzying2001.SimpleMvvm.Command;
using System;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;

namespace CefFlashBrowser.WinformCefSharp4WPF
{
    public class ChromiumWebBrowser : HwndHost, IWebBrowserInternal, IWebBrowser, IWpfWebBrowser, IDisposable
    {
        /// <summary>
        /// Flag used to determine whether the address change is notified by the base browser
        /// </summary>
        private bool onNotifyAddressChanged = false;
        private readonly object onNotifyAddressChangedLock = new object();

        /// <summary>
        /// The base browser
        /// </summary>
        private readonly CefSharp.WinForms.ChromiumWebBrowser browser;

        private bool isHosted;
        private string pendingAddress;
        private volatile bool isBrowserInitialized;
        private CancellationTokenSource navigationCancellation;
        private long navigationVersion;
        private volatile bool hasInitialBlank;
        private Task disposalTask;
        private bool disposalPrepared;
        private bool downloadRetained;

        public Func<Task> BeforeDisposeAsync { get; set; }

        public Task DisposalCompletion => disposalTask ?? Task.CompletedTask;

        /// <summary>Transfers native ownership to a hidden download host while the WPF host closes.</summary>
        public IDisposable RetainNativeHost(IntPtr parentHandle)
        {
            Dispatcher.VerifyAccess();
            if (browser.IsDisposed || downloadRetained)
                throw new InvalidOperationException("The native browser cannot be retained.");

            Win32.SetParent(browser.Handle, parentHandle);
            browser.Visible = false;
            downloadRetained = true;
            return new NativeDownloadLease(() =>
            {
                Dispatcher.VerifyAccess();
                downloadRetained = false;
                browser.Dispose();
            });
        }

        private sealed class NativeDownloadLease : IDisposable
        {
            private Action release;

            public NativeDownloadLease(Action releaseAction)
            {
                release = releaseAction;
            }

            public void Dispose()
            {
                Interlocked.Exchange(ref release, null)?.Invoke();
            }
        }

        // Set before hosting. The callback owns preparation and navigation; history
        // and page-initiated navigation continue to be handled by CEF.
        public Func<string, CancellationToken, Task> NavigationHandler { get; set; }

        public event EventHandler<NavigationFailedEventArgs> NavigationFailed;

        public bool IsNativeControlCreated => browser.IsHandleCreated;



        private const double ZOOMLEVELMAX = 4d; // 500%
        private const double ZOOMLEVELMIN = -4d; // 20%
        private const double ZOOMLEVELDEFAULT = 0d;
        private const double ZOOMLEVELINCREMENTDEFAULT = 0.1d;



        public event EventHandler<JavascriptMessageReceivedEventArgs> JavascriptMessageReceived;
        public event EventHandler<ConsoleMessageEventArgs> ConsoleMessage;
        public event EventHandler<StatusMessageEventArgs> StatusMessage;
        public event EventHandler<FrameLoadStartEventArgs> FrameLoadStart;
        public event EventHandler<FrameLoadEndEventArgs> FrameLoadEnd;
        public event EventHandler<LoadErrorEventArgs> LoadError;
        public event EventHandler<LoadingStateChangedEventArgs> LoadingStateChanged;

        public event EventHandler<AddressChangedEventArgs> AddressChanged;
        public event EventHandler<TitleChangedEventArgs> TitleChanged;
        public event EventHandler IsBrowserInitializedChanged;



        public IJavascriptObjectRepository JavascriptObjectRepository
        {
            get => browser.JavascriptObjectRepository;
        }

        private IAudioHandler audioHandler;
        public virtual IAudioHandler AudioHandler
        {
            get => audioHandler;
            set
            {
                audioHandler = value;
                browser.AudioHandler = value == null ? null : new AudioHandlerWrapper(audioHandler, this);
            }
        }

        private IDialogHandler dialogHandler = null;
        public virtual IDialogHandler DialogHandler
        {
            get => dialogHandler;
            set
            {
                dialogHandler = value;
                browser.DialogHandler = value == null ? null : new DialogHandlerWrapper(dialogHandler, this);
            }
        }

        private IRequestHandler requestHandler = null;
        public virtual IRequestHandler RequestHandler
        {
            get => requestHandler;
            set
            {
                requestHandler = value;
                browser.RequestHandler = value == null ? null : new RequestHandlerWrapper(requestHandler, this);
            }
        }

        private IDisplayHandler displayHandler = null;
        public virtual IDisplayHandler DisplayHandler
        {
            get => displayHandler;
            set
            {
                displayHandler = value;
                browser.DisplayHandler = value == null ? null : new DisplayHandlerWrapper(displayHandler, this);
            }
        }

        private ILoadHandler loadHandler = null;
        public virtual ILoadHandler LoadHandler
        {
            get => loadHandler;
            set
            {
                loadHandler = value;
                browser.LoadHandler = value == null ? null : new LoadHandlerWrapper(loadHandler, this);
            }
        }

        private ILifeSpanHandler lifeSpanHandler = null;
        public virtual ILifeSpanHandler LifeSpanHandler
        {
            get => lifeSpanHandler;
            set
            {
                lifeSpanHandler = value;
                browser.LifeSpanHandler = value == null ? null : new LifeSpanHandlerWrapper(lifeSpanHandler, this);
            }
        }

        private IKeyboardHandler keyboardHandler = null;
        public virtual IKeyboardHandler KeyboardHandler
        {
            get => keyboardHandler;
            set
            {
                keyboardHandler = value;
                browser.KeyboardHandler = value == null ? null : new KeyboardHandlerWrapper(keyboardHandler, this);
            }
        }

        private IJsDialogHandler jsDialogHandler = null;
        public virtual IJsDialogHandler JsDialogHandler
        {
            get => jsDialogHandler;
            set
            {
                jsDialogHandler = value;
                browser.JsDialogHandler = value == null ? null : new JsDialogHandlerWrapper(jsDialogHandler, this);
            }
        }

        private IDragHandler dragHandler = null;
        public virtual IDragHandler DragHandler
        {
            get => dragHandler;
            set
            {
                dragHandler = value;
                browser.DragHandler = value == null ? null : new DragHandlerWrapper(dragHandler, this);
            }
        }

        private IDownloadHandler downloadHandler = null;
        public virtual IDownloadHandler DownloadHandler
        {
            get => downloadHandler;
            set
            {
                downloadHandler = value;
                browser.DownloadHandler = value == null ? null : new DownloadHandlerWrapper(downloadHandler, this);
            }
        }

        private IContextMenuHandler menuHandler = null;
        public virtual IContextMenuHandler MenuHandler
        {
            get => menuHandler;
            set
            {
                menuHandler = value;
                browser.MenuHandler = value == null ? null : new ContextMenuHandlerWrapper(menuHandler, this);
            }
        }

        private IFocusHandler focusHandler = null;
        public virtual IFocusHandler FocusHandler
        {
            get => focusHandler;
            set
            {
                focusHandler = value;
                browser.FocusHandler = value == null ? null : new FocusHandlerWrapper(focusHandler, this);
            }
        }

        private IResourceRequestHandlerFactory resourceRequestHandlerFactory = null;
        public virtual IResourceRequestHandlerFactory ResourceRequestHandlerFactory
        {
            get => resourceRequestHandlerFactory;
            set
            {
                resourceRequestHandlerFactory = value;
                browser.ResourceRequestHandlerFactory = value == null ? null : new ResourceRequestHandlerFactoryWrapper(resourceRequestHandlerFactory, this);
            }
        }

        private IRenderProcessMessageHandler renderProcessMessageHandler = null;
        public virtual IRenderProcessMessageHandler RenderProcessMessageHandler
        {
            get => renderProcessMessageHandler;
            set
            {
                renderProcessMessageHandler = value;
                browser.RenderProcessMessageHandler = value == null ? null : new RenderProcessMessageHandlerWrapper(renderProcessMessageHandler, this);
            }
        }

        private IFindHandler findHandler = null;
        public virtual IFindHandler FindHandler
        {
            get => findHandler;
            set
            {
                findHandler = value;
                browser.FindHandler = value == null ? null : new FindHandlerWrapper(findHandler, this);
            }
        }

        public string TooltipText
        {
            get => browser.TooltipText;
        }

        public bool CanExecuteJavascriptInMainFrame
        {
            get => browser.CanExecuteJavascriptInMainFrame;
        }

        public IRequestContext RequestContext
        {
            get => browser.RequestContext;
        }

        public bool IsBrowserInitialized
        {
            get => isBrowserInitialized;
        }

        public bool IsDisposed
        {
            get => browser.IsDisposed;
        }

        public bool IsLoading
        {
            get => (bool)GetValue(IsLoadingProperty);
        }

        public bool CanGoBack
        {
            get => (bool)GetValue(CanGoBackProperty);
        }

        public bool CanGoForward
        {
            get => (bool)GetValue(CanGoForwardProperty);
        }

        public string Address
        {
            get => (string)GetValue(AddressProperty);
            set => SetValue(AddressProperty, value);
        }

        public string Title
        {
            get => (string)GetValue(TitleProperty);
        }

        public string StatusText
        {
            get => (string)GetValue(StatusTextProperty);
        }

        public double ZoomLevel
        {
            get => (double)GetValue(ZoomLevelProperty);
            set => SetValue(ZoomLevelProperty, Math.Min(ZOOMLEVELMAX, Math.Max(ZOOMLEVELMIN, value)));
        }

        public double ZoomLevelIncrement
        {
            get => (double)GetValue(ZoomLevelIncrementProperty);
            set => SetValue(ZoomLevelIncrementProperty, value);
        }

        IBrowserAdapter IWebBrowserInternal.BrowserAdapter
        {
            get => ((IWebBrowserInternal)browser).BrowserAdapter;
        }

        bool IWebBrowserInternal.HasParent
        {
            get => ((IWebBrowserInternal)browser).HasParent;
            set => ((IWebBrowserInternal)browser).HasParent = value;
        }



        public ICommand BackCommand { get; }

        public ICommand ForwardCommand { get; }

        public ICommand ReloadCommand { get; }

        public ICommand PrintCommand { get; }

        public ICommand ZoomInCommand { get; }

        public ICommand ZoomOutCommand { get; }

        public ICommand ZoomResetCommand { get; }

        public ICommand ViewSourceCommand { get; }

        public ICommand StopCommand { get; }

        public ICommand CutCommand { get; }

        public ICommand CopyCommand { get; }

        public ICommand PasteCommand { get; }

        public ICommand SelectAllCommand { get; }

        public ICommand UndoCommand { get; }

        public ICommand RedoCommand { get; }




        public static readonly DependencyProperty CanGoBackProperty;

        public static readonly DependencyProperty CanGoForwardProperty;

        public static readonly DependencyProperty AddressProperty;

        public static readonly DependencyProperty IsLoadingProperty;

        public static readonly DependencyProperty IsBrowserInitializedProperty;

        public static readonly DependencyProperty TitleProperty;

        public static readonly DependencyProperty ZoomLevelProperty;

        public static readonly DependencyProperty ZoomLevelIncrementProperty;

        public static readonly DependencyProperty StatusTextProperty;



        private static void OnZoomLevelPropertyChanged(DependencyObject sender, DependencyPropertyChangedEventArgs e)
        {
            (sender as ChromiumWebBrowser)?.OnZoomLevelChanged(e);
        }

        private static void OnAddressPropertyChanged(DependencyObject sender, DependencyPropertyChangedEventArgs e)
        {
            (sender as ChromiumWebBrowser)?.OnAddressChanged(e);
        }



        static ChromiumWebBrowser()
        {
            CanGoBackProperty = DependencyProperty.Register(
                nameof(CanGoBack), typeof(bool), typeof(ChromiumWebBrowser));

            CanGoForwardProperty = DependencyProperty.Register(
                nameof(CanGoForward), typeof(bool), typeof(ChromiumWebBrowser));

            AddressProperty = DependencyProperty.Register(
                nameof(Address), typeof(string), typeof(ChromiumWebBrowser), new UIPropertyMetadata(null, OnAddressPropertyChanged));

            IsLoadingProperty = DependencyProperty.Register(
                nameof(IsLoading), typeof(bool), typeof(ChromiumWebBrowser), new PropertyMetadata(false));

            IsBrowserInitializedProperty = DependencyProperty.Register(
                nameof(IsBrowserInitialized), typeof(bool), typeof(ChromiumWebBrowser), new PropertyMetadata(false));

            TitleProperty = DependencyProperty.Register(
                nameof(Title), typeof(string), typeof(ChromiumWebBrowser), new PropertyMetadata(null));

            ZoomLevelProperty = DependencyProperty.Register(
                nameof(ZoomLevel), typeof(double), typeof(ChromiumWebBrowser), new UIPropertyMetadata(ZOOMLEVELDEFAULT, OnZoomLevelPropertyChanged));

            ZoomLevelIncrementProperty = DependencyProperty.Register(
                nameof(ZoomLevelIncrement), typeof(double), typeof(ChromiumWebBrowser), new PropertyMetadata(ZOOMLEVELINCREMENTDEFAULT));

            StatusTextProperty = DependencyProperty.Register(
                nameof(StatusText), typeof(string), typeof(ChromiumWebBrowser), new PropertyMetadata(null));
        }

        public ChromiumWebBrowser() : this(false)
        {
        }

        public ChromiumWebBrowser(bool deferNativeCreation)
        {
#pragma warning disable CS0618 // type or member is obsolete
            browser = new CefSharp.WinForms.ChromiumWebBrowser();
            if (!deferNativeCreation) browser.CreateControl();
#pragma warning restore CS0618 // type or member is obsolete

            Cef.AddDisposable(this);
            Focusable = true;
            FocusVisualStyle = null;

            BackCommand = new DelegateCommand(Back) { CanExecute = false };
            ForwardCommand = new DelegateCommand(Forward) { CanExecute = false };
            ReloadCommand = new DelegateCommand(() => Reload()) { CanExecute = false };
            PrintCommand = new DelegateCommand(this.Print);
            ZoomOutCommand = new DelegateCommand(ZoomOut);
            ZoomInCommand = new DelegateCommand(ZoomIn);
            ZoomResetCommand = new DelegateCommand(ZoomReset);
            ViewSourceCommand = new DelegateCommand(this.ViewSource);
            StopCommand = new DelegateCommand(Stop) { CanExecute = false };
            CutCommand = new DelegateCommand(this.Cut);
            CopyCommand = new DelegateCommand(this.Copy);
            PasteCommand = new DelegateCommand(this.Paste);
            SelectAllCommand = new DelegateCommand(this.SelectAll);
            UndoCommand = new DelegateCommand(this.Undo);
            RedoCommand = new DelegateCommand(this.Redo);

            browser.JavascriptMessageReceived += OnJavascriptMessageReceived;
            browser.ConsoleMessage += OnConsoleMessage;
            browser.StatusMessage += OnStatusMessage;
            browser.FrameLoadStart += OnFrameLoadStart;
            browser.FrameLoadEnd += OnFrameLoadEnd;
            browser.LoadError += OnLoadError;
            browser.LoadingStateChanged += OnLoadingStateChanged;
            browser.AddressChanged += OnAddressChanged;
            browser.TitleChanged += OnTitleChanged;
            browser.IsBrowserInitializedChanged += OnIsBrowserInitializedChanged;
            isBrowserInitialized = browser.IsBrowserInitialized;
        }



        protected override HandleRef BuildWindowCore(HandleRef hwndParent)
        {
            browser.CreateControl();
            Win32.SetParent(browser.Handle, hwndParent.Handle);
            isHosted = true;
            LoadPendingAddress();
            return new HandleRef(this, browser.Handle);
        }

        protected override void DestroyWindowCore(HandleRef hwnd)
        {
            isHosted = false;
            isBrowserInitialized = false;
            pendingAddress = null;
            navigationVersion++;
            navigationCancellation?.Cancel();

            if (!browser.IsDisposed && !downloadRetained)
            {
                browser.Dispose();
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && !disposalPrepared && BeforeDisposeAsync != null)
            {
                if (disposalTask != null)
                    return;

                var preparation = BeforeDisposeAsync();

                if (!preparation.IsCompleted)
                {
                    // A CEF callback can be waiting for this Dispatcher. Return
                    // from it before awaiting native cleanup or destroying HWNDs.
                    disposalTask = CompleteDisposalAsync(preparation);
                    return;
                }

                preparation.GetAwaiter().GetResult();
                disposalPrepared = true;
            }

            isHosted = false;
            isBrowserInitialized = false;
            pendingAddress = null;
            navigationVersion++;
            navigationCancellation?.Cancel();

            if (!browser.IsDisposed)
            {
                browser.JavascriptMessageReceived -= OnJavascriptMessageReceived;
                browser.ConsoleMessage -= OnConsoleMessage;
                browser.StatusMessage -= OnStatusMessage;
                browser.FrameLoadStart -= OnFrameLoadStart;
                browser.FrameLoadEnd -= OnFrameLoadEnd;
                browser.LoadError -= OnLoadError;
                browser.LoadingStateChanged -= OnLoadingStateChanged;
                browser.AddressChanged -= OnAddressChanged;
                browser.TitleChanged -= OnTitleChanged;
                browser.IsBrowserInitializedChanged -= OnIsBrowserInitializedChanged;

                if (!downloadRetained)
                    browser.Dispose();
            }

            Cef.RemoveDisposable(this);
            base.Dispose(disposing);
        }

        private async Task CompleteDisposalAsync(Task preparation)
        {
            await preparation;
            disposalPrepared = true;
            Dispose(true);
        }

        public Task DisposeAsync()
        {
            Dispose();
            return DisposalCompletion;
        }

        protected override bool TabIntoCore(TraversalRequest request)
        {
            if (browser.IsBrowserInitialized)
            {
                var host = browser.GetBrowserHost();
                host?.SetFocus(true);
                return true;
            }

            return base.TabIntoCore(request);
        }

        protected override void OnGotKeyboardFocus(KeyboardFocusChangedEventArgs e)
        {
            if (!e.Handled)
            {
                if (browser.IsBrowserInitialized)
                {
                    var host = browser.GetBrowserHost();
                    host?.SetFocus(true);
                }
            }

            base.OnGotKeyboardFocus(e);
        }

        protected override void OnLostFocus(RoutedEventArgs e)
        {
            if (!e.Handled)
            {
                if (browser.IsBrowserInitialized)
                {
                    var host = browser.GetBrowserHost();
                    host?.SetFocus(false);
                }
            }

            base.OnLostFocus(e);
        }

        protected override IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            switch (msg)
            {
                case 0x0007: // WM_SETFOCUS
                case 0x0021: // WM_MOUSEACTIVATE
                    {
                        if (browser.IsBrowserInitialized)
                        {
                            var host = browser.GetBrowserHost();
                            host?.SetFocus(true);
                            handled = true;
                            return IntPtr.Zero;
                        }
                        break;
                    }
            }
            return base.WndProc(hwnd, msg, wParam, lParam, ref handled);
        }



        private void InvokeOnUIThread(Action action, bool invokeAsync = true)
        {
            if (action == null)
                return;

            if (invokeAsync)
            {
                Dispatcher.InvokeAsync(action);
            }
            else
            {
                if (Dispatcher.CheckAccess())
                {
                    action();
                }
                else
                {
                    Dispatcher.Invoke(action);
                }
            }
        }

        protected virtual void OnZoomLevelChanged(DependencyPropertyChangedEventArgs e)
        {
            if (browser.IsBrowserInitialized)
            {
                browser.SetZoomLevel((double)e.NewValue);
            }
        }

        protected virtual void OnAddressChanged(DependencyPropertyChangedEventArgs e)
        {
            if (onNotifyAddressChanged || browser.IsDisposed)
            {
                return;
            }

            var url = (string)e.NewValue;

            if (string.IsNullOrEmpty(url))
            {
                url = e.OldValue as string ?? "about:blank";
            }

            // Keep only the latest request until WPF attaches the native browser.
            pendingAddress = url;
            LoadPendingAddress();
        }

        private async void LoadPendingAddress()
        {
            if (!isHosted || browser.IsDisposed || pendingAddress == null)
                return;

            var url = pendingAddress;
            pendingAddress = null;

            var version = ++navigationVersion;

            navigationCancellation?.Cancel();
            navigationCancellation?.Dispose();

            var cancellation = navigationCancellation = new CancellationTokenSource();
            var token = cancellation.Token;

            try
            {
                if (NavigationHandler == null)
                    browser.Load(url);
                else
                    await NavigationHandler(url, token);
            }
            catch (OperationCanceledException) when (token.IsCancellationRequested)
            {
            }
            catch (Exception e)
            {
                if (!browser.IsDisposed && version == navigationVersion)
                    NavigationFailed?.Invoke(this, new NavigationFailedEventArgs(url, e));
            }
        }

        // Navigation handlers use this only after their preparation has completed.
        // Calling Load would re-enter the handler through the Address binding.
        public void LoadPrepared(string url)
        {
            if (isHosted && !browser.IsDisposed)
                browser.Load(url);
        }

        // Loading about:blank starts the renderer so MonkeySharp can
        // prepare its isolated userscript runtime before the first target navigation.
        public void LoadInitialBlank()
        {
            if (!isHosted || browser.IsDisposed)
                return;

            hasInitialBlank = true;
            browser.Load("about:blank");
        }

        private void OnJavascriptMessageReceived(object sender, JavascriptMessageReceivedEventArgs e)
        {
            InvokeOnUIThread(delegate { OnJavascriptMessageReceived(e); });
        }

        protected virtual void OnJavascriptMessageReceived(JavascriptMessageReceivedEventArgs e)
        {
            JavascriptMessageReceived?.Invoke(this, e);
        }

        private void OnConsoleMessage(object sender, ConsoleMessageEventArgs e)
        {
            InvokeOnUIThread(delegate { OnConsoleMessage(e); });
        }

        protected virtual void OnConsoleMessage(ConsoleMessageEventArgs e)
        {
            ConsoleMessage?.Invoke(this, e);
        }

        private void OnStatusMessage(object sender, StatusMessageEventArgs e)
        {
            InvokeOnUIThread(delegate { OnStatusMessage(e); });
        }

        protected virtual void OnStatusMessage(StatusMessageEventArgs e)
        {
            SetCurrentValue(StatusTextProperty, e.Value);
            StatusMessage?.Invoke(this, e);
        }

        private void OnFrameLoadStart(object sender, FrameLoadStartEventArgs e)
        {
            double zoomLevel = 0;

            InvokeOnUIThread(delegate
            {
                OnFrameLoadStart(e);
                zoomLevel = ZoomLevel;
            }, invokeAsync: false);

            if (e.Frame.IsMain)
            {
                // sync the zoom level when the main frame starts loading
                try
                {
                    browser.SetZoomLevel(zoomLevel);
                }
                catch (ObjectDisposedException)
                {
                    // The frame callback can dispose the browser before the zoom update runs.
                }
            }
        }

        protected virtual void OnFrameLoadStart(FrameLoadStartEventArgs e)
        {
            FrameLoadStart?.Invoke(this, e);
        }

        private void OnFrameLoadEnd(object sender, FrameLoadEndEventArgs e)
        {
            InvokeOnUIThread(delegate { OnFrameLoadEnd(e); }, invokeAsync: false);
        }

        protected virtual void OnFrameLoadEnd(FrameLoadEndEventArgs e)
        {
            FrameLoadEnd?.Invoke(this, e);
        }

        private void OnLoadError(object sender, LoadErrorEventArgs e)
        {
            // A committed error page can also be the first target in history.
            if (hasInitialBlank && !browser.IsDisposed && !e.Browser.IsDisposed
                && e.Frame.IsMain && e.ErrorCode != CefErrorCode.Aborted && e.FailedUrl != "about:blank"
                && TryRemoveInitialBlank(e.Browser.GetHost(), e.FailedUrl))
            {
                hasInitialBlank = false;
            }

            InvokeOnUIThread(delegate { OnLoadError(e); }, invokeAsync: false);
        }

        protected virtual void OnLoadError(LoadErrorEventArgs e)
        {
            LoadError?.Invoke(this, e);
        }

        private void OnLoadingStateChanged(object sender, LoadingStateChangedEventArgs e)
        {
            InvokeOnUIThread(delegate { OnLoadingStateChanged(e); });
        }

        protected virtual void OnLoadingStateChanged(LoadingStateChangedEventArgs e)
        {
            SetCurrentValue(CanGoForwardProperty, e.CanGoForward);
            SetCurrentValue(CanGoBackProperty, e.CanGoBack);
            SetCurrentValue(IsLoadingProperty, e.IsLoading);
            ((DelegateCommand)ForwardCommand).CanExecute = e.CanGoForward;
            ((DelegateCommand)BackCommand).CanExecute = e.CanGoBack;
            ((DelegateCommand)ReloadCommand).CanExecute = e.CanReload;
            ((DelegateCommand)StopCommand).CanExecute = !e.CanReload;
            LoadingStateChanged?.Invoke(this, e);
        }

        private void OnAddressChanged(object sender, AddressChangedEventArgs e)
        {
            bool isInitialBlank;

            try
            {
                if (browser.IsDisposed || e.Browser.IsDisposed)
                    return;

                var host = e.Browser.GetHost();
                var hadInitialBlank = hasInitialBlank;
                isInitialBlank = hadInitialBlank && e.Address == "about:blank";

                if (hadInitialBlank && !isInitialBlank)
                {
                    hasInitialBlank = false;
                    TryRemoveInitialBlank(host, e.Address);
                }

                var entry = host?.GetVisibleNavigationEntry();

                // CEF reports the underlying URL for source pages. Read the visible
                // entry on the CEF UI thread before dispatching to WPF.
                if (entry != null && entry.IsValid && entry.Url == e.Address
                    && entry.DisplayUrl?.StartsWith("view-source:", StringComparison.OrdinalIgnoreCase) == true)
                {
                    e = new AddressChangedEventArgs(e.Browser, entry.DisplayUrl);
                }
            }
            catch (ObjectDisposedException)
            {
                return;
            }

            InvokeOnUIThread(delegate
            {
                // Keep the requested address visible while the renderer warms up.
                if (!isInitialBlank || Address == "about:blank")
                    OnAddressChanged(e);
            });
        }

        private static bool TryRemoveInitialBlank(IBrowserHost host, string address)
        {
            if (host == null)
                return false;

            // CEF adds the warm-up to history. The reset keeps only the current entry.
            // Verify synchronously on the CEF UI thread that the warm-up and the first
            // target are the entire history.
            var history = new InitialBlankHistoryVisitor(address);
            host.GetNavigationEntries(history, false);

            return history.CanRemoveInitialBlank && host.ExecuteDevToolsMethod(0, "Page.resetNavigationHistory", "{}") > 0;
        }

        private sealed class InitialBlankHistoryVisitor : INavigationEntryVisitor
        {
            private readonly string _address;

            public InitialBlankHistoryVisitor(string address) => _address = address;

            public bool CanRemoveInitialBlank { get; private set; }

            public bool Visit(NavigationEntry entry, bool current, int index, int total)
            {
                if (total != 2 || !entry.IsValid)
                    return false;

                if (index == 0)
                    return !current && entry.Url == "about:blank";

                CanRemoveInitialBlank = current && entry.Url == _address;
                return false;
            }

            public void Dispose() { }
        }

        protected virtual void OnAddressChanged(AddressChangedEventArgs e)
        {
            // Initial CEF notifications must not replace an unhosted navigation request.
            if (!isHosted || browser.IsDisposed || pendingAddress != null)
                return;

            SetDocumentAddress(e.Address);
            AddressChanged?.Invoke(this, e);
        }

        public void RestoreAddressAfterCanceledNavigation(string address)
        {
            Dispatcher.VerifyAccess();

            if (isHosted && !browser.IsDisposed && pendingAddress == null)
                SetDocumentAddress(string.IsNullOrEmpty(address) ? "about:blank" : address);
        }

        private void SetDocumentAddress(string address)
        {
            lock (onNotifyAddressChangedLock)
            {
                onNotifyAddressChanged = true;
                try
                {
                    SetCurrentValue(AddressProperty, address);
                }
                finally
                {
                    onNotifyAddressChanged = false;
                }
            }
        }

        private void OnTitleChanged(object sender, TitleChangedEventArgs e)
        {
            InvokeOnUIThread(delegate { OnTitleChanged(e); });
        }

        protected virtual void OnTitleChanged(TitleChangedEventArgs e)
        {
            SetCurrentValue(TitleProperty, e.Title);
            TitleChanged?.Invoke(this, e);
        }

        private void OnIsBrowserInitializedChanged(object sender, EventArgs e)
        {
            // CEF and worker threads must never read WPF dependency properties.
            isBrowserInitialized = !browser.IsDisposed && browser.IsBrowserInitialized;
            InvokeOnUIThread(delegate { OnIsBrowserInitializedChanged(e); });
        }

        protected virtual void OnIsBrowserInitializedChanged(EventArgs e)
        {
            if (browser.IsDisposed)
                return;

            SetCurrentValue(IsBrowserInitializedProperty, isBrowserInitialized);
            IsBrowserInitializedChanged?.Invoke(this, e);
        }



        public void Load(string url)
        {
            SetCurrentValue(AddressProperty, url);
        }

        private void Back()
        {
            _ = BackAsync();
        }

        public Task BackAsync()
        {
            return CefBrowserNavigation.RunAsync(this, nativeBrowser => nativeBrowser.GoBack());
        }

        private void Forward()
        {
            _ = ForwardAsync();
        }

        public Task ForwardAsync()
        {
            return CefBrowserNavigation.RunAsync(this, nativeBrowser => nativeBrowser.GoForward());
        }

        public void Reload(bool ignoreCache = false)
        {
            _ = ReloadAsync(ignoreCache);
        }

        public Task ReloadAsync(bool ignoreCache = false)
        {
            return CefBrowserNavigation.RunAsync(this, nativeBrowser => nativeBrowser.Reload(ignoreCache));
        }

        public void Stop()
        {
            _ = StopAsync();
        }

        public Task StopAsync()
        {
            return CefBrowserNavigation.RunAsync(this, nativeBrowser => nativeBrowser.StopLoad());
        }

        public void ZoomOut()
        {
            SetCurrentZoomLevel(ZoomLevel - ZoomLevelIncrement);
        }

        public void ZoomIn()
        {
            SetCurrentZoomLevel(ZoomLevel + ZoomLevelIncrement);
        }

        public void ZoomReset()
        {
            SetCurrentZoomLevel(ZOOMLEVELDEFAULT);
        }

        public IBrowser GetBrowser()
        {
            return browser.GetBrowser();
        }

        private void SetCurrentZoomLevel(double zoomLevel)
        {
            SetCurrentValue(ZoomLevelProperty, Math.Min(ZOOMLEVELMAX, Math.Max(ZOOMLEVELMIN, zoomLevel)));
        }



        void IWebBrowserInternal.OnAfterBrowserCreated(IBrowser browser)
        {
            ((IWebBrowserInternal)this.browser).OnAfterBrowserCreated(browser);
        }

        void IWebBrowserInternal.SetAddress(AddressChangedEventArgs args)
        {
            ((IWebBrowserInternal)browser).SetAddress(args);
        }

        void IWebBrowserInternal.SetLoadingStateChange(LoadingStateChangedEventArgs args)
        {
            ((IWebBrowserInternal)browser).SetLoadingStateChange(args);
        }

        void IWebBrowserInternal.SetTitle(TitleChangedEventArgs args)
        {
            ((IWebBrowserInternal)browser).SetTitle(args);
        }

        void IWebBrowserInternal.SetTooltipText(string tooltipText)
        {
            ((IWebBrowserInternal)browser).SetTooltipText(tooltipText);
        }

        void IWebBrowserInternal.SetJavascriptMessageReceived(JavascriptMessageReceivedEventArgs args)
        {
            ((IWebBrowserInternal)browser).SetJavascriptMessageReceived(args);
        }

        void IWebBrowserInternal.OnFrameLoadStart(FrameLoadStartEventArgs args)
        {
            ((IWebBrowserInternal)browser).OnFrameLoadStart(args);
        }

        void IWebBrowserInternal.OnFrameLoadEnd(FrameLoadEndEventArgs args)
        {
            ((IWebBrowserInternal)browser).OnFrameLoadEnd(args);
        }

        void IWebBrowserInternal.OnConsoleMessage(ConsoleMessageEventArgs args)
        {
            ((IWebBrowserInternal)browser).OnConsoleMessage(args);
        }

        void IWebBrowserInternal.OnStatusMessage(StatusMessageEventArgs args)
        {
            ((IWebBrowserInternal)browser).OnStatusMessage(args);
        }

        void IWebBrowserInternal.OnLoadError(LoadErrorEventArgs args)
        {
            ((IWebBrowserInternal)browser).OnLoadError(args);
        }

        void IWebBrowserInternal.SetCanExecuteJavascriptOnMainFrame(long frameId, bool canExecute)
        {
            ((IWebBrowserInternal)browser).SetCanExecuteJavascriptOnMainFrame(frameId, canExecute);
        }
    }
}
