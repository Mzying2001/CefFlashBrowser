using System;
using System.IO;

namespace CefFlashBrowser.Utils
{
    internal static class LocalIconPath
    {
        internal static bool TryResolve(Uri uri, out string path)
        {
            path = null;
            if (uri == null || !uri.IsFile || uri.IsUnc || uri.Host.Length != 0)
                return false;

            try
            {
                var candidate = Path.GetFullPath(uri.LocalPath);
                var root = Path.GetPathRoot(candidate);

                if (root.Length != 3 || root[1] != ':' || root[2] != Path.DirectorySeparatorChar
                    || candidate.IndexOf(':', 2) >= 0)
                    return false;

                path = candidate;
                return true;
            }
            catch (Exception e) when (e is ArgumentException || e is NotSupportedException || e is IOException)
            {
                return false;
            }
        }

        internal static Stream OpenRead(Uri uri)
        {
            if (!TryResolve(uri, out var path))
                return null;

            var root = Path.GetPathRoot(path);
            if (new DriveInfo(root).DriveType != DriveType.Fixed)
                return null;

            // Check each component before touching its children.
            var current = root;
            foreach (string segment in path.Substring(root.Length).Split(Path.DirectorySeparatorChar))
            {
                current = Path.Combine(current, segment);
                if ((File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0)
                    return null;
            }

            return File.OpenRead(path);
        }
    }
}
