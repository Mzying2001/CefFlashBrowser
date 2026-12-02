using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace CefFlashBrowser.Utils
{
    public static class DirectoryHelper
    {
        public static bool CanReadAndWriteDirectory(string dir)
        {
            if (string.IsNullOrWhiteSpace(dir) || !Directory.Exists(dir))
                return false;

            string probePath = Path.Combine(
                dir, ".CefFlashBrowser.AccessTest." + Guid.NewGuid().ToString("N") + ".tmp");

            byte probeValue = 0xA5;

            try
            {
                using (var stream = new FileStream(
                    probePath,
                    FileMode.CreateNew,
                    FileAccess.ReadWrite,
                    FileShare.None,
                    1,
                    FileOptions.DeleteOnClose))
                {
                    stream.WriteByte(probeValue);
                    stream.Flush(true);
                    stream.Position = 0;
                    return stream.ReadByte() == probeValue;
                }
            }
            catch (Exception)
            {
                return false;
            }
        }

        public static void EnsureDirectoryExists(string dir)
        {
            if (!Directory.Exists(dir))
            {
                Directory.CreateDirectory(dir);
            }
        }

        public static string GetParentDirectory(string dir)
        {
            if (!Directory.Exists(dir))
                return null;

            dir = dir.TrimEnd(
                Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

            return Directory.GetParent(dir)?.FullName;
        }

        public static string[] GetSiblingDirectories(string dir)
        {
            if (!Directory.Exists(dir))
                return Array.Empty<string>();

            var parentDir = GetParentDirectory(dir);

            if (parentDir == null)
                return Array.Empty<string>();

            return Directory.GetDirectories(parentDir);
        }

        public static string GetDeleteMeDirectoryPath(string dir)
        {
            if (!Directory.Exists(dir))
                ThrowDirectoryNotFoundException(dir);

            var parentDir = GetParentDirectory(dir);

            if (parentDir == null)
                ThrowParentDirectoryNotFoundException(dir);

            var folderName = new DirectoryInfo(dir).Name;
            return Path.Combine(parentDir, $"{folderName}.{Guid.NewGuid()}.DELETEME");
        }

        public static void MoveDirectoryToPendingDelete(string dir, bool recreateEmpty = false)
        {
            if (!Directory.Exists(dir))
                ThrowDirectoryNotFoundException(dir);

            var deleteMePath = GetDeleteMeDirectoryPath(dir);
            Directory.Move(dir, deleteMePath);

            if (recreateEmpty)
            {
                Directory.CreateDirectory(dir);
            }
        }

        public static void MoveDirectoryContentsToPendingDelete(string dir, string preservedDirectory)
        {
            string root = Path.GetFullPath(dir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                + Path.DirectorySeparatorChar;
            string preserved = Path.GetFullPath(preservedDirectory).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

            if (!preserved.StartsWith(root, StringComparison.OrdinalIgnoreCase) || preserved.Length <= root.Length)
                throw new ArgumentException("The preserved directory must be inside the directory being cleared.", nameof(preservedDirectory));

            var segments = preserved.Substring(root.Length).Split(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            var pending = GetDeleteMeDirectoryPath(root);
            var current = root;

            foreach (string segment in segments)
            {
                if (!Directory.Exists(current))
                    break;

                var next = Path.Combine(current, segment);
                foreach (string entry in Directory.EnumerateFileSystemEntries(current).ToArray())
                {
                    if (string.Equals(entry, next, StringComparison.OrdinalIgnoreCase))
                        continue;

                    Directory.CreateDirectory(pending);
                    string destination = Path.Combine(pending, Path.GetFileName(entry));

                    if ((File.GetAttributes(entry) & FileAttributes.Directory) != 0)
                        Directory.Move(entry, destination);
                    else
                        File.Move(entry, destination);
                }

                if (!Directory.Exists(next) || (File.GetAttributes(next) & FileAttributes.ReparsePoint) != 0)
                    break;

                current = next;
                pending = Path.Combine(pending, segment);
            }
        }

        public static string[] GetPendingDeleteDirectories(string dir)
        {
            if (!Directory.Exists(dir))
                ThrowDirectoryNotFoundException(dir);

            var parentDir = GetParentDirectory(dir);

            if (parentDir == null)
                ThrowParentDirectoryNotFoundException(dir);

            var folderName = new DirectoryInfo(dir).Name;
            var deleteMePattern = $"{folderName}.*.DELETEME";

            return Directory.GetDirectories(parentDir, deleteMePattern);
        }

        private static void ThrowDirectoryNotFoundException(string dir)
        {
            throw new DirectoryNotFoundException($"Directory not found: {dir}");
        }

        private static void ThrowParentDirectoryNotFoundException(string dir)
        {
            throw new DirectoryNotFoundException($"The directory '{dir}' does not have a parent directory.");
        }

        public static Task DeletePendingDeleteDirectoriesAsync(string dir, CancellationToken token)
        {
            return Task.Run(() =>
            {
                try
                {
                    var parallelOptions = new ParallelOptions
                    {
                        CancellationToken = token,
                        MaxDegreeOfParallelism = 2
                    };

                    Parallel.ForEach(GetPendingDeleteDirectories(dir), parallelOptions, pendingDir =>
                    {
                        try
                        {
                            Directory.Delete(pendingDir, recursive: true);
                            LogHelper.LogInfo($"Deleted directory: {pendingDir}");
                        }
                        catch (Exception e)
                        {
                            LogHelper.LogError($"Failed to delete directory: {pendingDir}", e);
                        }
                    });
                }
                catch (OperationCanceledException) when (token.IsCancellationRequested)
                {
                }
            }, token);
        }

        public static string GetRedirectDirectory(string baseDir, string folder, string fallbackDir = null)
        {
            string result = null;
            string desire = Path.Combine(baseDir, folder);

            if (string.IsNullOrWhiteSpace(fallbackDir))
            {
                fallbackDir = Environment.GetFolderPath(
                    Environment.SpecialFolder.LocalApplicationData);
            }

            if (Directory.Exists(desire))
            {
                result = desire;
            }
            else
            {
                try
                {
                    string redirect = desire.TrimEnd(
                        Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

                    if (File.Exists(redirect))
                    {
                        result = File.ReadAllText(redirect);
                    }
                }
                catch { }
            }

            if (string.IsNullOrWhiteSpace(result))
            {
                result = Path.Combine(fallbackDir, folder);
            }

            if (!result.EndsWith(Path.DirectorySeparatorChar.ToString()) &&
                !result.EndsWith(Path.AltDirectorySeparatorChar.ToString()))
            {
                result += Path.DirectorySeparatorChar;
            }

            return result;
        }
    }
}
