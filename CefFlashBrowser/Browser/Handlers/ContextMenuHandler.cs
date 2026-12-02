using CefFlashBrowser.Browser.UserScripts;
using CefFlashBrowser.Data;
using CefFlashBrowser.Models;
using CefFlashBrowser.Services;
using CefFlashBrowser.Utils;
using CefFlashBrowser.Views.Custom;
using CefFlashBrowser.WinformCefSharp4WPF;
using CefSharp;
using Mzying2001.SimpleMvvm.Command;
using Mzying2001.SimpleMvvm.Ioc;
using SharpVectors.Converters;
using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;

namespace CefFlashBrowser.Browser.Handlers
{
    public class ContextMenuHandler : FlashBrowser.Handlers.ContextMenuHandler
    {
        private static LanguageService LanguageService
        {
            get => SimpleIoc.Global.GetInstance<LanguageService>();
        }

        public const CefMenuCommand OpenInNewWindow = CefMenuCommand.UserLast - 3;
        public const CefMenuCommand Search = CefMenuCommand.UserLast - 2;
        public const CefMenuCommand OpenSelectedUrl = CefMenuCommand.UserLast - 1;
        public const CefMenuCommand OpenInNewTab = CefMenuCommand.UserLast;

        public int LastMenuItemCount { get; private set; }

        public override void OnBeforeContextMenu(IWebBrowser chromiumWebBrowser, IBrowser browser, IFrame frame, IContextMenuParams parameters, IMenuModel model)
        {
            if (GlobalData.Settings.DisableBrowserContextMenu)
            {
                model.Clear();
                LastMenuItemCount = 0;
                return;
            }

            int count = 0;
            var selectionText = parameters.SelectionText;

            if (!string.IsNullOrWhiteSpace(selectionText))
            {
                var displayText = ReplaceLineBreaksWithSpaces(selectionText);
                var header = LanguageService.GetFormattedString("browser_searchFor", displayText);
                model.InsertItemAt(0, Search, header);
                count++;

                if (UrlHelper.IsUrl(selectionText))
                {
                    header = LanguageService.GetFormattedString("browser_openSelectedUrl", displayText);
                    model.InsertCheckItemAt(0, OpenSelectedUrl, header);
                    count++;
                }
            }

            if (!string.IsNullOrWhiteSpace(parameters.LinkUrl))
            {
                var header = LanguageService.GetString("browser_openInNewWindow");
                model.InsertCheckItemAt(0, OpenInNewWindow, header);
                count++;

                header = LanguageService.GetString("browser_openInNewTab");
                model.InsertItemAt(0, OpenInNewTab, header);
                count++;
            }

            if (count > 0)
            {
                model.InsertSeparatorAt(count);
            }

            LastMenuItemCount = model.Count;
        }

        public override bool OnContextMenuCommand(IWebBrowser chromiumWebBrowser, IBrowser browser, IFrame frame, IContextMenuParams parameters, CefMenuCommand commandId, CefEventFlags eventFlags)
        {
            var result = false;
            var linkUrl = parameters.LinkUrl;
            var selectionText = parameters.SelectionText;

            ((IWpfWebBrowser)chromiumWebBrowser).Dispatcher.Invoke(delegate
            {
                switch (commandId)
                {
                    case CefMenuCommand.ViewSource:
                        {
                            if (!chromiumWebBrowser.IsBrowserInitialized)
                                break;

                            var behavior = GlobalData.Settings.NewPageBehavior == NewPageBehavior.NewWindow
                                ? NewPageBehavior.NewWindow : NewPageBehavior.NewTab;

                            OpenPage(chromiumWebBrowser, browser,
                                UrlHelper.GetViewSourceAddress(chromiumWebBrowser.Address), behavior);
                            result = true;
                            break;
                        }
                    case Search:
                        {
                            var url = UrlHelper.GetSearchUrl(GlobalData.Settings.SearchEngine, selectionText);
                            OpenPage(chromiumWebBrowser, browser, url);
                            result = true;
                            break;
                        }
                    case OpenInNewTab:
                        {
                            OpenPage(chromiumWebBrowser, browser, linkUrl, NewPageBehavior.NewTab);
                            result = true;
                            break;
                        }
                    case OpenInNewWindow:
                        {
                            WindowManager.ShowBrowser(linkUrl);
                            result = true;
                            break;
                        }
                    case OpenSelectedUrl:
                        {
                            OpenPage(chromiumWebBrowser, browser, selectionText);
                            result = true;
                            break;
                        }
                }
            });
            return result;
        }

        protected virtual void OpenPage(IWebBrowser chromiumWebBrowser, IBrowser browser, string url,
            NewPageBehavior? behaviorOverride = null)
        {
            WindowManager.ShowBrowser(url);
        }

        public override void OnContextMenuDismissed(IWebBrowser chromiumWebBrowser, IBrowser browser, IFrame frame)
        {
            ((IWpfWebBrowser)chromiumWebBrowser).Dispatcher.Invoke(delegate
            {
                ((FrameworkElement)chromiumWebBrowser).ContextMenu = null;
            });
        }

        public override bool RunContextMenu(IWebBrowser chromiumWebBrowser, IBrowser browser, IFrame frame, IContextMenuParams parameters, IMenuModel model, IRunContextMenuCallback callback)
        {
            var menuItemInfoList = CefMenuItemInfo.GetMenuItemInfoList(model,
                chromiumWebBrowser.MenuHandler as UserScriptContextMenuHandler);

            ((IWpfWebBrowser)chromiumWebBrowser).Dispatcher.Invoke(() =>
            {
                var menu = new ContextMenu
                {
                    IsOpen = true,
                    VerticalOffset = -8,
                    HorizontalOffset = -8,
                    ItemsSource = GetMenuItems(menuItemInfoList, callback)
                };

                void menuClosedHandler(object s, RoutedEventArgs e)
                {
                    menu.Closed -= menuClosedHandler;
                    if (!callback.IsDisposed) callback.Cancel();
                }

                menu.Closed += menuClosedHandler;
                ((FrameworkElement)chromiumWebBrowser).ContextMenu = menu;
            });

            return true;
        }

        private static IEnumerable<Control> GetMenuItems(IList<CefMenuItemInfo> subMenuItemInfos, IRunContextMenuCallback callback)
        {
            if (subMenuItemInfos == null)
            {
                yield break;
            }

            foreach (var item in subMenuItemInfos)
            {
                if (item.CommandID == CefMenuCommand.NotFound)
                {
                    yield return new Separator();
                    continue;
                }

                var command = item.SubMenuItemInfos != null ? null : new DelegateCommand
                {
                    CanExecute = item.IsEnable,
                    Execute = delegate { callback.Continue(item.CommandID, CefEventFlags.None); }
                };

                var menuItem = new MenuItem
                {
                    Header = GetHeader(item),
                    Icon = GetIcon(item),
                    Padding = new Thickness(10, 5, 10, 5),
                    IsChecked = item.IsChecked,
                    IsEnabled = item.IsEnable,
                    Command = command,
                    ItemsSource = GetMenuItems(item.SubMenuItemInfos, callback)
                };

                if (item.IsUserScript || item.CommandID == Search || item.CommandID == OpenSelectedUrl)
                    menuItem.SetResourceReference(MenuItem.HeaderTemplateProperty, "TrimmedContextMenuHeaderTemplate");

                yield return menuItem;
            }
        }

        private static FrameworkElement GetIcon(CefMenuItemInfo item)
        {
            if (item.ScriptIcon != null)
            {
                var icon = new BrowserIcon
                {
                    Width = 16,
                    Height = 16,
                    FaviconUrl = item.ScriptIcon.Url,
                    DefaultIcon = item.ScriptIcon.Initial
                };
                icon.SetResourceReference(FrameworkElement.StyleProperty, BrowserIcon.TextFallbackStyleKey);
                return icon;
            }

            string resourceKey;
            double size;

            switch (item.CommandID)
            {
                case OpenInNewTab:
                    resourceKey = "NewTabIconUri";
                    size = 12;
                    break;
                case OpenInNewWindow:
                    resourceKey = "PageIconUri";
                    size = 14;
                    break;
                default:
                    return null;
            }

            return new SvgIcon
            {
                Width = size,
                Height = size,
                UriSource = (Uri)Application.Current.FindResource(resourceKey)
            };
        }

        private static string ReplaceLineBreaksWithSpaces(string text)
        {
            return text.Replace("\r\n", " ").Replace('\r', ' ').Replace('\n', ' ');
        }

        private static string GetHeader(CefMenuItemInfo menuItemInfo)
        {
            if (_menuItemHeaderKeys.TryGetValue(menuItemInfo.CommandID, out string key))
            {
                return LanguageService.GetString(key);
            }
            else
            {
                return menuItemInfo.Header;
            }
        }

        private static readonly Dictionary<CefMenuCommand, string> _menuItemHeaderKeys = new Dictionary<CefMenuCommand, string>()
        {
            [CefMenuCommand.Back] = "browser_back",
            [CefMenuCommand.Forward] = "browser_forward",
            [CefMenuCommand.Cut] = "common_cut",
            [CefMenuCommand.Copy] = "common_copy",
            [CefMenuCommand.Paste] = "common_paste",
            [CefMenuCommand.Print] = "browser_print",
            [CefMenuCommand.ViewSource] = "browser_viewSource",
            [CefMenuCommand.Undo] = "common_undo",
            [CefMenuCommand.StopLoad] = "browser_stop",
            [CefMenuCommand.SelectAll] = "common_selectAll",
            [CefMenuCommand.Redo] = "common_redo",
            [CefMenuCommand.Find] = "common_find",
            [CefMenuCommand.AddToDictionary] = "browser_addToDictionary",
            [CefMenuCommand.Reload] = "browser_reload",
            [CefMenuCommand.ReloadNoCache] = "browser_reloadNoCache",
        };
    }
}
