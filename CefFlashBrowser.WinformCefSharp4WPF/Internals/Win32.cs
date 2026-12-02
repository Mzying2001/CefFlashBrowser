using System;
using System.Runtime.InteropServices;

namespace CefFlashBrowser.WinformCefSharp4WPF.Internals
{
    internal static class Win32
    {
        internal const int WM_SETFOCUS = 0x0007;
        internal const int WM_MOUSEACTIVATE = 0x0021;

        [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
        public static extern IntPtr SetParent(IntPtr hWndChild, IntPtr hWndNewParent);
    }
}
