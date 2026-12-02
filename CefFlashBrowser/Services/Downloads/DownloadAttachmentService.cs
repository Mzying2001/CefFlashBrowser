using CefFlashBrowser.Utils;
using System;
using System.Runtime.ExceptionServices;
using System.Runtime.InteropServices;
using System.Threading;

namespace CefFlashBrowser.Services.Downloads
{
    internal static class DownloadAttachmentService
    {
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

            var instance = Activator.CreateInstance(Type.GetTypeFromCLSID(Win32.AttachmentServicesClassId, throwOnError: true));
            try
            {
                var attachment = (Win32.IAttachmentExecute)instance;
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
    }
}
