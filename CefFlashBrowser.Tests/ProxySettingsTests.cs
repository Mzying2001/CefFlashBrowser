using CefFlashBrowser.Data;
using CefFlashBrowser.Models;
using CefFlashBrowser.Utils;
using Microsoft.VisualStudio.TestTools.UnitTesting;
using System;
using System.Net;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace CefFlashBrowser.Tests
{
    [TestClass]
    public class ProxySettingsTests
    {
        [TestMethod]
        public void CreateWebProxy_UsesConfiguredAddressAndCredentials()
        {
            var settings = new ProxySettings
            {
                IP = "127.0.0.1",
                Port = "8080",
                UserName = "example-user",
                PlainPassword = "example-password"
            };

            var proxy = settings.CreateWebProxy();

            Assert.AreEqual(new Uri("http://127.0.0.1:8080"), proxy.Address);
            var credentials = (NetworkCredential)proxy.Credentials;
            Assert.AreEqual(settings.UserName, credentials.UserName);
            Assert.AreEqual(settings.PlainPassword, credentials.Password);
        }

        [DataTestMethod]
        [DataRow("", "8080")]
        [DataRow("http://example.test", "8080")]
        [DataRow("example.test", "0")]
        [DataRow("example.test", "65536")]
        public void CreateWebProxy_RejectsInvalidConfiguration(string host, string port)
        {
            var settings = new ProxySettings { IP = host, Port = port };

            Assert.ThrowsException<ArgumentException>(() => settings.CreateWebProxy());
        }

        [TestMethod]
        public void SerializeAndDeserialize_Settings_StoresOnlyCiphertextAndRestoresPassword()
        {
            const string password = "proxy-secret-\u5bc6\u7801";
            var settings = new Settings();
            settings.ProxySettings.EnableProxy = true;
            settings.ProxySettings.IP = "127.0.0.1";
            settings.ProxySettings.Port = "8080";
            settings.ProxySettings.UserName = "proxy-user";
            settings.ProxySettings.PlainPassword = password;

            string json = SettingsJson.Serialize(settings);
            var proxyJson = JsonNode.Parse(json)["ProxySettings"].AsObject();

            Assert.AreEqual(settings.ProxySettings.Password, (string)proxyJson["Password"]);
            StringAssert.StartsWith((string)proxyJson["Password"], "dpapi:v1:");
            Assert.IsFalse(proxyJson.ContainsKey("PlainPassword"));
            Assert.IsFalse(json.Contains(password));

            var restored = SettingsJson.Deserialize(json);
            Assert.AreEqual(password, restored.ProxySettings.PlainPassword);
            Assert.AreEqual(settings.ProxySettings.Password, restored.ProxySettings.Password);
            Assert.AreEqual("127.0.0.1", restored.ProxySettings.IP);
            Assert.AreEqual("8080", restored.ProxySettings.Port);
            Assert.AreEqual("proxy-user", restored.ProxySettings.UserName);
            Assert.IsTrue(restored.ProxySettings.EnableProxy);
        }

        [DataTestMethod]
        [DataRow(null)]
        [DataRow("")]
        [DataRow("legacy-plaintext-secret")]
        [DataRow("dpapi:v1:invalid-base64!")]
        [DataRow("dpapi:v1:AQID")]
        public void Deserialize_UnreadablePassword_ClearsStoredValueAndPreservesOtherSettings(string password)
        {
            var json = new JsonObject
            {
                ["Language"] = "en-US",
                ["ProxySettings"] = new JsonObject
                {
                    ["EnableProxy"] = true,
                    ["IP"] = "127.0.0.1",
                    ["Port"] = "8080",
                    ["UserName"] = "proxy-user",
                    ["Password"] = password
                }
            };

            var settings = SettingsJson.Deserialize(json.ToJsonString());

            Assert.AreEqual(string.Empty, settings.ProxySettings.Password);
            Assert.AreEqual(string.Empty, settings.ProxySettings.PlainPassword);
            Assert.AreEqual("en-US", settings.Language);
            Assert.IsTrue(settings.ProxySettings.EnableProxy);
            Assert.AreEqual("127.0.0.1", settings.ProxySettings.IP);
            Assert.AreEqual("8080", settings.ProxySettings.Port);
            Assert.AreEqual("proxy-user", settings.ProxySettings.UserName);
            Assert.AreEqual(string.Empty, (string)JsonNode.Parse(SettingsJson.Serialize(settings))["ProxySettings"]["Password"]);
        }

        [TestMethod]
        public void Deserialize_PlainPasswordProperty_IsIgnored()
        {
            string password = PasswordProtector.Protect("original-password");
            var json = new JsonObject
            {
                ["Password"] = password,
                ["PlainPassword"] = "unexpected-plaintext"
            };

            var settings = json.Deserialize<ProxySettings>();

            Assert.AreEqual(password, settings.Password);
            Assert.AreEqual("original-password", settings.PlainPassword);
            Assert.IsFalse(JsonSerializer.Serialize(settings).Contains("unexpected-plaintext"));
        }

        [TestMethod]
        public void Merge_RemovesPlaintextAliasesAndPreservesOtherProxyFields()
        {
            const string existing = @"{ ""proxysettings"": {
                ""PlainPassword"": ""legacy-secret"", ""plainPassword"": ""another-secret"", ""future"": true
            } }";

            var merged = SettingsJson.Merge(existing, Settings.Default);
            var proxy = JsonNode.Parse(merged)["ProxySettings"].AsObject();

            Assert.IsFalse(merged.Contains("secret"));
            Assert.IsFalse(proxy.ContainsKey("PlainPassword"));
            Assert.IsFalse(proxy.ContainsKey("plainPassword"));
            Assert.IsTrue(proxy["future"].GetValue<bool>());
        }

        [DataTestMethod]
        [DataRow(null)]
        [DataRow("")]
        public void PlainPassword_Cleared_RemovesCiphertext(string password)
        {
            var settings = new ProxySettings { PlainPassword = "previous-password" };

            settings.PlainPassword = password;

            Assert.AreEqual(string.Empty, settings.Password);
            Assert.AreEqual(string.Empty, settings.PlainPassword);
        }
    }
}
