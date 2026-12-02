using CefFlashBrowser.Log;
using CefFlashBrowser.Models.Downloads;
using CefFlashBrowser.Utils;
using CefFlashBrowser.ViewModels;
using CefFlashBrowser.Views.Dialogs;
using CefSharp;
using Mzying2001.MonkeySharp.CefSharp;
using Mzying2001.MonkeySharp.Core.Apis;
using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;

namespace CefFlashBrowser.Services.Downloads
{
    public sealed class DownloadManagerService
    {
        internal enum DestinationChoice
        {
            Cancelled,
            Application,
            System
        }

        private readonly Application _application;
        private readonly Dispatcher _dispatcher;
        private readonly DatabaseService _database;
        private readonly ILogger _logger;
        private readonly LanguageService _language;
        private readonly DownloadFileOwnership _files = new DownloadFileOwnership();
        private readonly Dictionary<string, IDownloadTransfer> _transfers = new Dictionary<string, IDownloadTransfer>();
        private readonly List<Task> _cleanup = new List<Task>();
        private readonly DispatcherTimer _timer;
        private readonly SemaphoreSlim _dialogs = new SemaphoreSlim(1, 1);
        private readonly SemaphoreSlim _saves = new SemaphoreSlim(1, 1);
        private readonly CancellationTokenSource _lifetime = new CancellationTokenSource();
        private CefSharpHttpRequestService _http;
        private IRequestContext _context;
        private Task _stop;
        // A null record represents a pending deletion for that ID.
        private Dictionary<string, DownloadRecord> _pending = new Dictionary<string, DownloadRecord>();
        private int _ticks;
        private bool _checkingFiles;
        private HwndSource _nativeHost;
        private readonly HashSet<WinformCefSharp4WPF.ChromiumWebBrowser> _retainedBrowsers = new HashSet<WinformCefSharp4WPF.ChromiumWebBrowser>();

        public ObservableCollection<DownloadItemViewModel> Items { get; } = new ObservableCollection<DownloadItemViewModel>();
        public bool IsStopping => _stop != null;
        public event EventHandler Refreshed;

        public DownloadManagerService(DatabaseService database, ILogger logger, LanguageService language, Application application)
        {
            _database = database ?? throw new ArgumentNullException(nameof(database));
            _logger = logger ?? throw new ArgumentNullException(nameof(logger));
            _language = language ?? throw new ArgumentNullException(nameof(language));
            _application = application ?? throw new ArgumentNullException(nameof(application));
            _dispatcher = _application.Dispatcher;
            _dispatcher.VerifyAccess();

            try
            {
                var records = _database.GetDownloadsAsync().GetAwaiter().GetResult();

                foreach (var record in _files.Restore(records))
                    _pending[record.Id] = record;

                foreach (var record in records)
                    Items.Add(CreateItem(record));
            }
            catch (Exception error)
            {
                _logger.Log(LogLevel.Error, "Failed to load download history", error);
            }

            _timer = new DispatcherTimer(TimeSpan.FromMilliseconds(500), DispatcherPriority.Background, Tick, _dispatcher);
        }

        public IHttpRequestService Http
        {
            get
            {
                _dispatcher.VerifyAccess();
                if (_http == null)
                {
                    _context = Cef.GetGlobalRequestContext();
                    _http = new CefSharpHttpRequestService(_context);
                }

                return _http;
            }
        }

        public async Task NewAsync()
        {
            if (IsStopping)
                return;

            var record = new DownloadRecord { Source = "manual" };

            if (!await SelectDestinationAsync(record, _lifetime.Token))
                return;

            var transfer = new HttpDownloadTransfer(record, Http, SelectDestinationAsync);
            Accept(transfer);
            _ = transfer.StartAsync();
        }

        public void Accept(IDownloadTransfer transfer)
        {
            _dispatcher.VerifyAccess();

            if (IsStopping)
                throw new InvalidOperationException("The download manager is stopping.");

            if (transfer is HttpDownloadTransfer http)
                http.CommitFileAsync = CommitFileAsync;

            _transfers[transfer.Record.Id] = transfer;
            transfer.Changed += TransferChanged;
            transfer.Finished += TransferFinished;

            if (!Items.Any(item => item.Record.Id == transfer.Record.Id))
                Items.Insert(0, CreateItem(transfer.Record));

            _pending[transfer.Record.Id] = transfer.Record;
            Refresh();
        }

        public IDownloadTransfer Find(DownloadRecord record)
        {
            _dispatcher.VerifyAccess();
            return _transfers.TryGetValue(record.Id, out var transfer) ? transfer : null;
        }

        private DownloadItemViewModel CreateItem(DownloadRecord record)
        {
            return new DownloadItemViewModel(record, () => Find(record)?.CanResume == true || CanRestore(record), _language);
        }

        public bool CanRestore(DownloadRecord record)
        {
            return record.State != DownloadState.Replaced && !record.RequiresScriptRequest && record.Method == "GET"
                && (record.IsLocalBody ? File.Exists(record.BodyPath)
                    : Uri.TryCreate(record.Url, UriKind.Absolute, out var url) && (url.Scheme == "http" || url.Scheme == "https"));
        }

        public async Task ResumeAsync(DownloadRecord record)
        {
            if (IsStopping)
                return;

            var transfer = Find(record);

            if (transfer == null || !transfer.CanResume)
            {
                lock (record.SyncRoot)
                {
                    if (!CanRestore(record))
                        throw new IOException(_language.GetString("downloads_sourceUnavailable"));

                    record.State = DownloadState.Interrupted;
                    record.Finished = null;
                }

                if (transfer != null)
                    Unsubscribe(transfer);

                transfer = new HttpDownloadTransfer(record, Http, SelectDestinationAsync);
                Accept(transfer);
            }

            _ = transfer.StartAsync();
            await SaveRecordAsync(record);
        }

        public async Task PauseAsync(DownloadRecord record)
        {
            var transfer = Find(record);
            if (transfer == null)
                return;

            await transfer.PauseAsync();
            Refresh();
            await SaveRecordAsync(record);
        }

        public async Task CancelAsync(DownloadRecord record)
        {
            await CancelTransferAsync(record);
            Refresh();
            await SaveRecordAsync(record);
        }

        private async Task CancelTransferAsync(DownloadRecord record)
        {
            var transfer = Find(record);
            if (transfer != null)
                await transfer.CancelAsync();
            else
            {
                DownloadFiles.DeletePartial(record.PartialPath);
                DownloadFiles.DeletePartial(record.BodyPath);
                record.State = DownloadState.Cancelled;
            }
        }

        public async Task RemoveAsync(DownloadItemViewModel item)
        {
            if (item.IsActive && !Confirm("downloads_confirmRemoveActive"))
                return;

            if (!item.Record.HasCompleted)
                await CancelTransferAsync(item.Record);

            RemoveItem(item);
            await SaveAsync();
        }

        public async Task DeleteFileAsync(DownloadRecord record)
        {
            if (record.State != DownloadState.Completed || !Confirm("downloads_confirmDeleteFile"))
                return;

            await UseFileAsync(record, File.Delete);
            Refresh();
        }

        internal Task<bool> UseFileAsync(DownloadRecord record, Action<string> action)
        {
            return _files.TryUseAsync(record, action);
        }

        internal async Task CommitFileAsync(DownloadRecord record, CancellationToken token)
        {
            try
            {
                RecordFileReplacement(await _files.CommitAsync(record, token).ConfigureAwait(false), record);
            }
            catch (DownloadFiles.AttachmentRollbackException error)
            {
                RecordFileReplacement(error.PreviousOwner, record);
                _logger.Log(LogLevel.Error, "Failed to roll back download attachment check", error);
                throw;
            }
        }

        private void RecordFileReplacement(DownloadRecord replaced, DownloadRecord record)
        {
            if (replaced == null)
                return;

            Post(() =>
            {
                if (Items.Any(item => ReferenceEquals(item.Record, replaced)))
                    _pending[replaced.Id] = replaced;

                if (Items.Any(item => ReferenceEquals(item.Record, record)))
                    _pending[record.Id] = record;

                Refresh(false);
            });
        }

        public async Task ClearFinishedAsync()
        {
            foreach (var item in Items.Where(item => !item.IsActive && item.Record.State != DownloadState.Interrupted).ToArray())
            {
                if (!item.Record.HasCompleted)
                {
                    DownloadFiles.DeletePartial(item.Record.PartialPath);
                    DownloadFiles.DeletePartial(item.Record.BodyPath);
                }
                RemoveItem(item);
            }

            await SaveAsync();
        }

        private void RemoveItem(DownloadItemViewModel item)
        {
            var id = item.Record.Id;

            if (_transfers.TryGetValue(id, out var transfer))
                Unsubscribe(transfer);

            _transfers.Remove(id);
            _pending[id] = null;
            Items.Remove(item);
            _ = _files.ForgetAsync(item.Record);
        }

        public async Task<bool> SelectDestinationAsync(DownloadRecord record, CancellationToken token)
        {
            return await SelectDestinationAsync(record, token, false).ConfigureAwait(false) == DestinationChoice.Application;
        }

        internal Task<DestinationChoice> SelectBrowserDestinationAsync(DownloadRecord record, CancellationToken token,
            Action confirmDestination)
        {
            return SelectDestinationAsync(record, token, true, confirmDestination);
        }

        private async Task<DestinationChoice> SelectDestinationAsync(DownloadRecord record, CancellationToken token,
            bool offerSystemDownload, Action confirmDestination = null)
        {
            using (var linked = CancellationTokenSource.CreateLinkedTokenSource(token, _lifetime.Token))
            {
                await _dialogs.WaitAsync(linked.Token).ConfigureAwait(false);
                try
                {
                    return await _dispatcher.InvokeAsync(() =>
                    {
                        linked.Token.ThrowIfCancellationRequested();

                        var dialog = WindowManager.CreateWindow<DownloadDialog>();
                        dialog.Initialize(record, offerSystemDownload);
                        dialog.ConfirmDestination = confirmDestination;

                        using (linked.Token.Register(() => _dispatcher.BeginInvoke(new Action(() =>
                        {
                            if (dialog.IsVisible)
                                dialog.Close();
                        }))))
                        {
                            if (DialogHelper.ShowModal(dialog) == true)
                                return DestinationChoice.Application;

                            return dialog.SystemDownloadStarted ? DestinationChoice.System : DestinationChoice.Cancelled;
                        }
                    });
                }
                finally
                {
                    _dialogs.Release();
                }
            }
        }

        internal Task RemoveUnconfirmedBrowserDownloadAsync(NativeDownloadTransfer transfer)
        {
            // Detach the CEF transfer before cancellation so its final updates cannot restore the history entry.
            var item = Items.FirstOrDefault(candidate => ReferenceEquals(candidate.Record, transfer.Record));
            var current = Find(transfer.Record);

            if (item != null && (current == null || ReferenceEquals(current, transfer)))
                RemoveItem(item);

            return RetainUntilAsync(transfer.CancelAsync(), SaveAsync);
        }

        private void TransferChanged(object sender, EventArgs e)
        {
            var transfer = (IDownloadTransfer)sender;

            Post(() =>
            {
                if (!IsCurrentTransfer(transfer))
                    return;

                _pending[transfer.Record.Id] = transfer.Record;
                Refresh(false);
            });
        }

        private void TransferFinished(object sender, EventArgs e)
        {
            var transfer = (IDownloadTransfer)sender;

            Post(() =>
            {
                if (!IsCurrentTransfer(transfer))
                    return;

                Unsubscribe(transfer);
                _transfers.Remove(transfer.Record.Id);
                _pending[transfer.Record.Id] = transfer.Record;
                Refresh(false);

                if (!IsStopping)
                    _ = SaveAsync();
            });
        }

        private bool IsCurrentTransfer(IDownloadTransfer transfer) =>
            _transfers.TryGetValue(transfer.Record.Id, out var current) && ReferenceEquals(current, transfer);

        private void Post(Action action)
        {
            if (!_dispatcher.HasShutdownStarted)
                _dispatcher.BeginInvoke(action);
        }

        private void Tick(object sender, EventArgs e)
        {
            Refresh(false);

            if (++_ticks % 4 == 0)
            {
                if (_application.Windows.OfType<Views.DownloadManagerWindow>().Any(window => window.IsVisible))
                    _ = CheckFilesAsync();

                if (_pending.Count != 0 && _saves.CurrentCount != 0)
                    _ = SaveAsync();
            }
        }

        public void Refresh(bool checkFiles = true)
        {
            foreach (var item in Items)
                item.Refresh();

            Refreshed?.Invoke(this, EventArgs.Empty);

            if (checkFiles)
                _ = CheckFilesAsync();
        }

        private async Task CheckFilesAsync()
        {
            if (_checkingFiles || IsStopping)
                return;

            _checkingFiles = true;

            try
            {
                var records = Items.Where(item => item.Record.State == DownloadState.Completed)
                    .Select(item => Tuple.Create(item.Record, item.Record.FilePath)).ToArray();
                var missing = await Task.Run(() => records.Select(item => !File.Exists(item.Item2)).ToArray());

                for (int index = 0; index < records.Length; index++)
                {
                    var record = records[index].Item1;

                    if (record.State == DownloadState.Completed && record.FilePath == records[index].Item2)
                        record.FileMissing = missing[index];
                }

                Refresh(false);
            }
            finally
            {
                _checkingFiles = false;
            }
        }

        internal Task SaveRecordAsync(DownloadRecord record)
        {
            _dispatcher.VerifyAccess();

            if (!Items.Any(item => ReferenceEquals(item.Record, record)))
                return Task.CompletedTask;

            _pending[record.Id] = record;
            return SaveAsync();
        }

        private async Task SaveAsync()
        {
            await _saves.WaitAsync();
            var batch = _pending;

            try
            {
                if (batch.Count == 0)
                    return;

                _pending = new Dictionary<string, DownloadRecord>();

                var upserts = batch.Values.Where(record => record != null).ToArray();
                var removedIds = batch.Where(change => change.Value == null).Select(change => change.Key).ToArray();
                await _database.ApplyDownloadChangesAsync(upserts, removedIds);
            }
            catch (Exception error)
            {
                foreach (var change in batch)
                {
                    if (!_pending.ContainsKey(change.Key))
                        _pending.Add(change.Key, change.Value);
                }
                _logger.Log(LogLevel.Error, "Failed to save download history", error);
            }
            finally
            {
                _saves.Release();
            }
        }

        private void Unsubscribe(IDownloadTransfer transfer)
        {
            transfer.Changed -= TransferChanged;
            transfer.Finished -= TransferFinished;
        }

        public Task StopAsync() => _stop ?? (_stop = StopCoreAsync());

        public void RetainUntil(Task completion, Action release)
        {
            RetainUntil(completion, () =>
            {
                release();
                return Task.CompletedTask;
            });
        }

        public void RetainUntil(Task completion, Func<Task> release)
        {
            RetainUntilAsync(completion, release);
        }

        private Task RetainUntilAsync(Task completion, Func<Task> release)
        {
            _dispatcher.VerifyAccess();
            _cleanup.RemoveAll(task => task.Status == TaskStatus.RanToCompletion);

            var cleanup = ReleaseAsync(completion, release);
            _cleanup.Add(cleanup);
            return cleanup;
        }

        public bool RetainBrowser(WinformCefSharp4WPF.ChromiumWebBrowser browser, Browser.Handlers.DownloadHandler handler)
        {
            _dispatcher.VerifyAccess();

            if (_retainedBrowsers.Contains(browser))
                return true;

            if (!handler.HasActiveDownloads || IsStopping)
                return false;

            if (_nativeHost == null)
            {
                _nativeHost = new HwndSource(new HwndSourceParameters("CefFlashBrowser downloads")
                {
                    WindowStyle = unchecked((int)0x80000000),
                    Width = 1,
                    Height = 1
                });
            }

            var lease = browser.RetainNativeHost(_nativeHost.Handle);
            _retainedBrowsers.Add(browser);

            RetainUntil(handler.Retire(), () =>
            {
                lease.Dispose();
                _retainedBrowsers.Remove(browser);
            });
            return true;
        }

        private static async Task ReleaseAsync(Task completion, Func<Task> release)
        {
            try
            {
                await completion;
            }
            finally
            {
                await release();
            }
        }

        private async Task StopCoreAsync()
        {
            await Task.Yield();

            _timer.Stop();
            _lifetime.Cancel();

            await Task.WhenAll(_transfers.Values.Select(transfer => transfer.ShutdownAsync()));
            await Task.WhenAll(_cleanup.ToArray());

            foreach (var transfer in _transfers.Values)
                _pending[transfer.Record.Id] = transfer.Record;

            await SaveAsync();

            _http?.Dispose();

            if (_http != null)
                await Cef.UIThreadTaskFactory.StartNew(() => { });

            _context?.Dispose();
            _nativeHost?.Dispose();
        }

        private bool Confirm(string key)
        {
            bool result = false;
            WindowManager.Confirm(_language.GetString(key), _language.GetString("downloads_title"), value => result = value == true);
            return result;
        }
    }
}
