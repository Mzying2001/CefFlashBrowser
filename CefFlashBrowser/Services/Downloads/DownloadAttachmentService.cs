using System;
using System.Runtime.ExceptionServices;
using System.Runtime.InteropServices;
using System.Threading;

namespace CefFlashBrowser.Services.Downloads
{
    internal static class DownloadAttachmentService
    {
        private static readonly Guid AttachmentServicesClass = new Guid("4125DD96-E03A-4103-8F70-E0597D803B9C");
        private static readonly Guid ClientId = new Guid("8B5B99AC-E4A2-4F17-9A11-87BFC456604B");

        internal static void Save(string path, string source)
        {
            ExceptionDispatchInfo error = null;
            var thread = new Thread(() =>
            {
                try { SaveInApartment(path, source); }
                catch (Exception exception) { error = ExceptionDispatchInfo.Capture(exception); }
            })
            {
                IsBackground = true
            };

            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            thread.Join();

            error?.Throw();
        }

        private static void SaveInApartment(string path, string source)
        {
            var uri = new Uri(source, UriKind.Absolute);
            var sourceUrl = uri.GetComponents(UriComponents.SchemeAndServer | UriComponents.PathAndQuery, UriFormat.UriEscaped);

            var instance = Activator.CreateInstance(Type.GetTypeFromCLSID(AttachmentServicesClass, throwOnError: true));
            try
            {
                var attachment = (IAttachmentExecute)instance;
                var clientId = ClientId;
                Marshal.ThrowExceptionForHR(attachment.SetClientGuid(ref clientId));
                Marshal.ThrowExceptionForHR(attachment.SetLocalPath(path));
                Marshal.ThrowExceptionForHR(attachment.SetSource(sourceUrl));
                Marshal.ThrowExceptionForHR(attachment.Save());
            }
            finally
            {
                Marshal.FinalReleaseComObject(instance);
            }
        }

        [ComImport]
        [Guid("73DB1241-1E85-4581-8E4F-A81E1D0F8C57")]
        [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IAttachmentExecute
        {
            [PreserveSig] int SetClientTitle([MarshalAs(UnmanagedType.LPWStr)] string title);
            [PreserveSig] int SetClientGuid(ref Guid clientId);
            [PreserveSig] int SetLocalPath([MarshalAs(UnmanagedType.LPWStr)] string path);
            [PreserveSig] int SetFileName([MarshalAs(UnmanagedType.LPWStr)] string fileName);
            [PreserveSig] int SetSource([MarshalAs(UnmanagedType.LPWStr)] string source);
            [PreserveSig] int SetReferrer([MarshalAs(UnmanagedType.LPWStr)] string referrer);
            [PreserveSig] int CheckPolicy();
            [PreserveSig] int Prompt(IntPtr owner, int prompt, out int action);
            [PreserveSig] int Save();
        }
    }
}
