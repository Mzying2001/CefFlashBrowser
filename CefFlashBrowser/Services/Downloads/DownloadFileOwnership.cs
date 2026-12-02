using CefFlashBrowser.Models.Downloads;
using CefFlashBrowser.Utils;
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace CefFlashBrowser.Services.Downloads
{
    internal sealed class DownloadFileOwnership
    {
        private readonly SemaphoreSlim _gate = new SemaphoreSlim(1, 1);
        private readonly Dictionary<string, DownloadRecord> _owners = new Dictionary<string, DownloadRecord>(StringComparer.OrdinalIgnoreCase);

        internal IEnumerable<DownloadRecord> Restore(IEnumerable<DownloadRecord> records)
        {
            var paths = records.Where(record => record.State == DownloadState.Completed)
                .GroupBy(record => GetOwnershipPath(NormalizePath(record.FilePath)), StringComparer.OrdinalIgnoreCase);

            foreach (var group in paths)
            {
                var ordered = group.OrderByDescending(record => record.Finished).ToArray();
                DownloadRecord owner = null;

                if (group.Key != null && (ordered.Length == 1
                    || (ordered[0].Finished.HasValue && ordered[0].Finished > ordered[1].Finished.GetValueOrDefault())))
                {
                    owner = ordered[0];
                    _owners[group.Key] = owner;
                }

                foreach (var record in ordered.Where(record => record != owner))
                {
                    record.State = DownloadState.Replaced;
                    yield return record;
                }
            }
        }

        internal async Task<DownloadRecord> CommitAsync(DownloadRecord record, CancellationToken token)
        {
            await _gate.WaitAsync(token).ConfigureAwait(false);
            try
            {
                try
                {
                    DownloadFiles.CommitRecord(record, token);
                }
                catch (DownloadFiles.AttachmentRollbackException error)
                {
                    error.PreviousOwner = ReplaceOwner(GetOwnershipPath(Path.GetFullPath(error.Destination)), null);
                    throw;
                }

                return ReplaceOwner(GetOwnershipPath(Path.GetFullPath(record.FilePath)), record);
            }
            finally
            {
                _gate.Release();
            }
        }

        private DownloadRecord ReplaceOwner(string path, DownloadRecord record)
        {
            _owners.TryGetValue(path, out var previous);

            if (record == null)
                _owners.Remove(path);
            else
                _owners[path] = record;

            if (previous == null || previous == record)
                return null;

            lock (previous.SyncRoot)
            {
                if (previous.State != DownloadState.Completed)
                    return null;

                previous.State = DownloadState.Replaced;
            }

            return previous;
        }

        internal async Task<bool> TryUseAsync(DownloadRecord record, Action<string> action)
        {
            await _gate.WaitAsync();
            try
            {
                string path = NormalizePath(record.FilePath);

                if (record.State != DownloadState.Completed || path == null
                    || (_owners.TryGetValue(GetOwnershipPath(path), out var owner) && owner != record))
                    return false;

                if (!File.Exists(path))
                {
                    record.FileMissing = true;
                    return false;
                }

                action(path);
                return true;
            }
            finally
            {
                _gate.Release();
            }
        }

        internal async Task ForgetAsync(DownloadRecord record)
        {
            await _gate.WaitAsync().ConfigureAwait(false);
            try
            {
                var path = GetOwnershipPath(NormalizePath(record.FilePath));
                if (path != null && _owners.TryGetValue(path, out var owner) && owner == record)
                    _owners.Remove(path);
            }
            finally
            {
                _gate.Release();
            }
        }

        private static string NormalizePath(string path)
        {
            if (string.IsNullOrEmpty(path))
                return null;

            try
            {
                return Path.GetFullPath(path);
            }
            catch (Exception e) when (e is ArgumentException || e is NotSupportedException || e is IOException)
            {
                return null;
            }
        }

        private static string GetOwnershipPath(string path)
        {
            if (path == null)
                return null;

            // Resolve junctions and short names while keeping the final directory entry distinct from its link target.
            var finalPath = Win32.TryGetFinalPath(path, followReparsePoint: false);
            if (finalPath != null)
                return finalPath;

            // The file may already be gone when ownership is forgotten or an attachment rollback fails.
            var parent = Path.GetDirectoryName(path);
            var finalParent = parent == null ? null : Win32.TryGetFinalPath(parent, followReparsePoint: true);
            return finalParent == null ? path : Path.Combine(finalParent, Path.GetFileName(path));
        }
    }
}
