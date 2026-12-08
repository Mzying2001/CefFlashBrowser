using System;
using System.IO;

namespace CefFlashBrowser.Tests
{
    internal sealed class SolTestFiles : IDisposable
    {
        private readonly string _directory;

        public SolTestFiles(string directoryPrefix)
        {
            _directory = Path.Combine(Path.GetTempPath(), directoryPrefix + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(_directory);
        }

        public string GetTemporaryPath(string fileName = "test.sol")
        {
            return Path.Combine(_directory, fileName);
        }

        public static string GetSamplePath(string fileName)
        {
            return Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "TestData", fileName);
        }

        public void Dispose()
        {
            try
            {
                if (Directory.Exists(_directory))
                    Directory.Delete(_directory, true);
            }
            catch
            {
                // Keep any cleanup error from obscuring the test result.
            }
        }
    }
}
