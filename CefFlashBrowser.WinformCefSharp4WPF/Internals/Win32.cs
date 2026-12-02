using System;
using System.Runtime.InteropServices;

namespace CefFlashBrowser.WinformCefSharp4WPF.Internals
{
    internal static class Win32
    {
        [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
        public static extern IntPtr SetParent(IntPtr hWndChild, IntPtr hWndNewParent);
    }
}
