using CefFlashBrowser.Utils;
using Microsoft.VisualStudio.TestTools.UnitTesting;
using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

namespace CefFlashBrowser.Tests
{
    [TestClass]
    public class DirectoryHelperTests
    {
        private string _testDirectory;

        [TestInitialize]
        public void Setup()
        {
            _testDirectory = Path.Combine(
                Path.GetTempPath(),
                "DirectoryHelperTests_" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(_testDirectory);
        }

        [TestCleanup]
        public void Cleanup()
        {
            if (Directory.Exists(_testDirectory))
                Directory.Delete(_testDirectory, true);
        }

        [TestMethod]
        public void CanReadAndWriteDirectory_WritableDirectory_ReturnsTrueWithoutLeavingProbeFile()
        {
            bool result = DirectoryHelper.CanReadAndWriteDirectory(_testDirectory);

            Assert.IsTrue(result);
            Assert.AreEqual(0, Directory.GetFileSystemEntries(_testDirectory).Length);
        }

        [TestMethod]
        public void CanReadAndWriteDirectory_MissingDirectory_ReturnsFalseWithoutCreatingDirectory()
        {
            string missingDirectory = Path.Combine(_testDirectory, "missing");

            bool result = DirectoryHelper.CanReadAndWriteDirectory(missingDirectory);

            Assert.IsFalse(result);
            Assert.IsFalse(Directory.Exists(missingDirectory));
        }

        [TestMethod]
        public async Task MoveDirectoryContentsToPendingDelete_PreservesSharedObjectsThroughCleanup()
        {
            string caches = Path.Combine(_testDirectory, "Caches");
            string flash = Path.Combine(caches, "Pepper Data", "Shockwave Flash", "WritableRoot");
            string saves = Path.Combine(flash, "#SharedObjects");
            string workspace = Path.Combine(saves, "Workspace");
            string cache = Path.Combine(caches, "Cache");
            Directory.CreateDirectory(workspace);
            Directory.CreateDirectory(cache);

            string save = Path.Combine(workspace, "game.sol");
            File.WriteAllText(save, "save");
            File.WriteAllText(Path.Combine(cache, "cache.bin"), "cache");
            File.WriteAllText(Path.Combine(flash, "other.bin"), "other");
            File.WriteAllText(Path.Combine(caches, "root.bin"), "root");

            DirectoryHelper.MoveDirectoryContentsToPendingDelete(caches, saves);
            var pending = DirectoryHelper.GetPendingDeleteDirectories(caches);

            Assert.AreEqual(1, pending.Length);
            Assert.IsFalse(Directory.Exists(cache));
            Assert.IsFalse(File.Exists(Path.Combine(flash, "other.bin")));
            Assert.IsFalse(File.Exists(Path.Combine(caches, "root.bin")));
            Assert.AreEqual("cache", File.ReadAllText(Path.Combine(pending[0], "Cache", "cache.bin")));

            await DirectoryHelper.DeletePendingDeleteDirectoriesAsync(caches, CancellationToken.None);

            Assert.AreEqual(0, DirectoryHelper.GetPendingDeleteDirectories(caches).Length);
            Assert.AreEqual("save", File.ReadAllText(save));
        }

        [TestMethod]
        public void CanReadAndWriteDirectory_FilePath_ReturnsFalse()
        {
            string filePath = Path.Combine(_testDirectory, "file.txt");
            File.WriteAllText(filePath, "test");

            Assert.IsFalse(DirectoryHelper.CanReadAndWriteDirectory(filePath));
        }
    }
}
