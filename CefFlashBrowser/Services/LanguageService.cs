using CefFlashBrowser.Data;
using CefFlashBrowser.Infrastructure.Wpf;
using CefFlashBrowser.Log;
using Mzying2001.SimpleMvvm.Messaging;
using System;
using System.Collections;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Threading;
using System.Windows;

namespace CefFlashBrowser.Services
{
    public class LanguageService : INotifyPropertyChanged
    {
        private readonly ILogger _logger;
        private readonly Dictionary<string, ResourceDictionary> _languageDictionaries = new Dictionary<string, ResourceDictionary>();
        private string _currentLocale;

        public event PropertyChangedEventHandler PropertyChanged;

        public string CurrentLanguage { get; private set; }

        // CEF menu callbacks read the locale outside the WPF dispatcher.
        internal string CurrentLocale => Volatile.Read(ref _currentLocale);


        public LanguageService(ILogger logger)
        {
            _logger = logger ?? throw new ArgumentNullException(nameof(logger));

            var languages = new ResourceDictionary
            {
                Source = new Uri("pack://application:,,,/CefFlashBrowser;component/Assets/Language/langs.xaml")
            };

            foreach (DictionaryEntry entry in languages)
            {
                if (entry.Key is string language && entry.Value is ResourceDictionary dictionary)
                {
                    _languageDictionaries.Add(language,
                        new NamedResourceDictionary(dictionary) { Name = "Language" });
                }
            }

            SetCurrentLanguage(GlobalData.Settings.Language);

            if (CurrentLanguage == null)
                _currentLocale = GetCurrentLanguageDictionary()?["locale"]?.ToString();
        }

        private ResourceDictionary GetCurrentLanguageDictionary()
        {
            return Application.Current.Resources.MergedDictionaries
                .OfType<NamedResourceDictionary>()
                .FirstOrDefault(dictionary => dictionary.Name == "Language");
        }

        private void SetCurrentLanguageDictionary(ResourceDictionary dictionary)
        {
            var oldDictionary = GetCurrentLanguageDictionary();

            foreach (var key in oldDictionary.Keys)
            {
                if (!dictionary.Contains(key))
                    dictionary[key] = oldDictionary[key];
            }

            var mergedDictionaries = Application.Current.Resources.MergedDictionaries;
            mergedDictionaries[mergedDictionaries.IndexOf(oldDictionary)] = dictionary;
        }

        public string[] GetSupportedLanguage()
        {
            return _languageDictionaries.Keys.OrderBy(GetLanguageName).ToArray();
        }

        public bool IsSupportedLanguage(string language)
        {
            return language != null && _languageDictionaries.ContainsKey(language);
        }

        public void SetCurrentLanguage(string language)
        {
            if (language == null || !_languageDictionaries.TryGetValue(language, out var dictionary))
            {
                _logger.Log(LogLevel.Error, $"Language '{language}' is not supported.");
                return;
            }

            SetCurrentLanguageDictionary(dictionary);
            GlobalData.Settings.Language = language;

            CurrentLanguage = language;
            Volatile.Write(ref _currentLocale, GetLocale(language));
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(CurrentLanguage)));

            Messenger.Global.Send(MessageTokens.LANGUAGE_CHANGED, language);
        }

        public string GetString(string language, string key)
        {
            if (language == null || !_languageDictionaries.TryGetValue(language, out var dictionary))
            {
                dictionary = GetCurrentLanguageDictionary();
                _logger.Log(LogLevel.Error, $"Language '{language}' is not supported. Falling back to current language.");
            }

            return dictionary.Contains(key) ? dictionary[key].ToString() : string.Empty;
        }

        public string GetString(string key)
        {
            return GetString(GlobalData.Settings.Language, key);
        }

        public string GetLanguageName(string language)
        {
            return GetString(language, "language_name");
        }

        public string GetLocale(string language)
        {
            return GetString(language, "locale");
        }

        public string GetFormattedString(string key, params object[] args)
        {
            var str = GetString(key);
            return string.IsNullOrEmpty(str) ? str : string.Format(str, args);
        }
    }
}
