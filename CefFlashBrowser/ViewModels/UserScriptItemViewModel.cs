using CefFlashBrowser.Utils;
using Mzying2001.MonkeySharp.Core.Domain;
using Mzying2001.MonkeySharp.Core.Parsing;
using Mzying2001.SimpleMvvm;
using System;
using System.Globalization;
using System.IO;
using System.Linq;

namespace CefFlashBrowser.ViewModels
{
    public class UserScriptItemViewModel : ViewModelBase
    {
        private string _source;
        private string _savedSource;
        private readonly UserScriptMetadata _draftMetadata;
        private string _locale;

        public UserScriptInstallation Installation { get; private set; }

        public Guid EditorRevision { get; private set; }

        public string Origin { get; private set; }

        public string DraftName { get; }

        public bool RequiresConfirmation { get; }

        public bool IsInstalled => Installation != null;

        public bool IsEnabled => Installation?.IsEnabled == true;

        public bool IsReady => Installation?.IsReady == true;

        public string Name => GetName(_locale);

        public string Version => Installation?.Definition.Metadata?.Version;

        public string Problem => Installation == null || Installation.IsReady ? null
            : Installation.Diagnostics.FirstOrDefault()?.Message;

        public bool IsDirty => !IsInstalled || Source != _savedSource;

        public string DirtyMark => IsDirty ? "*" : string.Empty;

        public string Source
        {
            get => _source;
            set
            {
                if (_source == value) return;

                UpdateValue(ref _source, value);
                RaisePropertyChanged(nameof(IsDirty));
                RaisePropertyChanged(nameof(DirtyMark));
            }
        }

        public string IconUrl { get; private set; }

        public string IconInitial => GetIconInitial(Name);

        public UserScriptItemViewModel(string source, string origin, string name, bool requiresConfirmation)
            : this(source, origin, name, requiresConfirmation, null)
        {
        }

        internal UserScriptItemViewModel(string source, string origin, string name, bool requiresConfirmation, string locale)
        {
            _source = source;
            Origin = origin;
            DraftName = name;
            RequiresConfirmation = requiresConfirmation;
            _locale = locale;
            _draftMetadata = new UserScriptMetadataParser().Parse(source).Metadata;
            IconUrl = ResolveIconUrl(_draftMetadata, origin);
        }

        public UserScriptItemViewModel(UserScriptInstallation installation)
            : this(installation, null)
        {
        }

        internal UserScriptItemViewModel(UserScriptInstallation installation, string locale)
            : this(installation.Definition.Source, installation.SourceOrigin, installation.ScriptKey.ToString(), false, locale)
        {
            AcceptSave(installation, installation.Definition.Source);
        }

        internal string GetName(string locale)
        {
            var metadata = IsInstalled ? Installation.Definition.Metadata : _draftMetadata;
            var name = metadata?.GetLocalizedName(locale);

            if (string.IsNullOrWhiteSpace(name) || (!IsInstalled && name == metadata.Name))
                return DraftName;

            return name;
        }

        internal void SetLocale(string locale)
        {
            if (_locale == locale)
                return;

            _locale = locale;
            RaisePropertyChanged(nameof(Name));
            RaisePropertyChanged(nameof(IconInitial));
        }

        public void Synchronize(UserScriptInstallation installation, bool enabledChanged)
        {
            var clean = !IsDirty;
            var sameSource = Installation?.Definition.Source == installation.Definition.Source
                && Origin == installation.SourceOrigin;

            if (clean || (enabledChanged && sameSource && EditorRevision == Installation?.RevisionId))
                EditorRevision = installation.RevisionId;

            Installation = installation;

            if (clean)
            {
                _savedSource = installation.Definition.Source;
                Source = _savedSource;
                Origin = installation.SourceOrigin;
            }

            NotifyInstallation();
        }

        public void AcceptSave(UserScriptInstallation installation, string submittedSource)
        {
            Installation = installation;
            EditorRevision = installation.RevisionId;
            Origin = installation.SourceOrigin;
            _savedSource = submittedSource;
            NotifyInstallation();
        }

        public void RefreshEnabled()
        {
            RaisePropertyChanged(nameof(IsEnabled));
        }

        private void NotifyInstallation()
        {
            IconUrl = ResolveIconUrl(Installation.Definition.Metadata, Installation.SourceOrigin);

            RaisePropertyChanged(nameof(IsInstalled));
            RaisePropertyChanged(nameof(IsEnabled));
            RaisePropertyChanged(nameof(IsReady));
            RaisePropertyChanged(nameof(Name));
            RaisePropertyChanged(nameof(Version));
            RaisePropertyChanged(nameof(Problem));
            RaisePropertyChanged(nameof(IsDirty));
            RaisePropertyChanged(nameof(DirtyMark));
            RaisePropertyChanged(nameof(IconUrl));
            RaisePropertyChanged(nameof(IconInitial));
        }

        internal static string GetIconInitial(string name)
        {
            name = name?.Trim();
            return string.IsNullOrEmpty(name) ? "?" : StringInfo.GetNextTextElement(name);
        }

        internal static string ResolveIconUrl(UserScriptMetadata metadata, string origin)
        {
            var icon = string.IsNullOrWhiteSpace(metadata?.IconUrl) ? metadata?.Icon64Url : metadata.IconUrl;
            if (string.IsNullOrWhiteSpace(icon)) return null;

            icon = icon.Trim();

            if (ImageDataUrl.HasScheme(icon))
            {
                const int maximumInlineIconLength = 256 * 1024;
                return icon.Length <= maximumInlineIconLength && ImageDataUrl.TryParse(icon, out _, out _, out _, out _)
                    ? icon : null;
            }

            Uri.TryCreate(origin, UriKind.Absolute, out var source);
            Uri uri;

            if (Uri.TryCreate(icon, UriKind.Relative, out var relative))
            {
                if (source == null || !Uri.TryCreate(source, relative, out uri)) return null;
            }
            else if (!Uri.TryCreate(icon, UriKind.Absolute, out uri))
            {
                return null;
            }

            if (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps)
                return uri.AbsoluteUri;

            if (!LocalIconPath.TryResolve(source, out var sourcePath) || !LocalIconPath.TryResolve(uri, out var iconPath))
                return null;

            var directory = Path.GetDirectoryName(sourcePath)?.TrimEnd(Path.DirectorySeparatorChar);
            return directory != null && iconPath.StartsWith(directory + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)
                ? uri.AbsoluteUri : null;
        }
    }
}
