using CefFlashBrowser.Models.Downloads;
using CefFlashBrowser.Utils;
using System;
using System.IO;
using System.Threading;

namespace CefFlashBrowser.Services.Downloads
{
    public static class DownloadFiles
    {
        public static string DirectoryOrDefault(string directory)
        {
            try
            {
                if (string.IsNullOrWhiteSpace(directory) || !Path.IsPathRooted(directory))
                    return UserScriptDownloadPaths.DefaultDirectory();

                var fullPath = Path.GetFullPath(directory);
                Directory.CreateDirectory(fullPath);
                return fullPath;
            }
            catch (Exception error) when (error is ArgumentException || error is NotSupportedException
                || error is IOException || error is UnauthorizedAccessException || error is System.Security.SecurityException)
            {
                return UserScriptDownloadPaths.DefaultDirectory();
            }
        }

        public static string AvailablePath(string path)
        {
            var directory = Path.GetDirectoryName(path);
            var name = Path.GetFileNameWithoutExtension(path);
            var extension = Path.GetExtension(path);

            for (int suffix = 0; suffix < 10000; suffix++)
            {
                var candidate = suffix == 0 ? path : Path.Combine(directory, name + " (" + suffix + ")" + extension);

                if (!File.Exists(candidate) && !Directory.Exists(candidate))
                    return candidate;
            }

            throw new IOException("No unused download file name was available.");
        }

        public static string Commit(string partial, string destination, bool overwrite)
        {
            return Commit(partial, destination, overwrite, null);
        }

        internal static string Commit(string partial, string destination, bool overwrite, Action<string> checkAttachment)
        {
            if (overwrite)
            {
                string backup = null;
                if (File.Exists(destination))
                {
                    if (checkAttachment != null)
                        backup = destination + $".{Guid.NewGuid()}.backup";

                    File.Replace(partial, destination, backup);
                }
                else
                {
                    File.Move(partial, destination);
                }

                CheckAttachment(destination, backup, checkAttachment);
                return destination;
            }

            for (int attempt = 0; attempt < 10000; attempt++)
            {
                var available = AvailablePath(destination);
                try
                {
                    File.Move(partial, available);
                }
                catch (IOException) when (File.Exists(available)) { continue; }

                CheckAttachment(available, null, checkAttachment);
                return available;
            }

            throw new IOException("No unused download file name was available.");
        }

        private static void CheckAttachment(string path, string backup, Action<string> checkAttachment)
        {
            if (checkAttachment == null)
                return;

            try
            {
                checkAttachment(path);
                if (!File.Exists(path))
                    throw new IOException("Windows Attachment Services removed the downloaded file.");
            }
            catch (Exception error)
            {
                try
                {
                    File.Delete(path);
                    if (backup != null)
                        File.Move(backup, path);
                }
                catch (Exception rollbackError)
                {
                    throw new AttachmentRollbackException(path, backup, error, rollbackError);
                }

                throw;
            }

            if (backup != null)
            {
                try { File.Delete(backup); }
                catch (Exception error) { LogHelper.LogError($"Failed to delete download backup: {backup}", error); }
            }
        }

        internal static void CommitRecord(DownloadRecord record, CancellationToken token)
        {
            Action<string> checkAttachment = null;
            if (record.Source == "manual")
                checkAttachment = path => DownloadAttachmentService.Save(path, record.Url);

            token.ThrowIfCancellationRequested();
            string destination = Commit(record.PartialPath, record.FilePath, record.Overwrite, checkAttachment);

            lock (record.SyncRoot)
            {
                record.FilePath = destination;
                record.FileName = Path.GetFileName(destination);
                record.PartialPath = null;
                record.State = DownloadState.Completed;
                record.Finished = DateTime.UtcNow;
                record.FileMissing = false;
                record.Speed = 0;
            }
        }

        internal sealed class AttachmentRollbackException : IOException
        {
            public string Destination { get; }
            internal DownloadRecord PreviousOwner { get; set; }

            internal AttachmentRollbackException(string destination, string backup, Exception checkError, Exception rollbackError)
                : base(backup == null
                    ? $"Could not remove the rejected download at '{destination}'."
                    : $"Could not restore the previous file. Its backup is at '{backup}'.",
                    new AggregateException(checkError, rollbackError))
            {
                Destination = destination;
            }
        }

        public static void DeletePartial(string path)
        {
            if (!string.IsNullOrEmpty(path) && File.Exists(path))
                File.Delete(path);
        }
    }
}
