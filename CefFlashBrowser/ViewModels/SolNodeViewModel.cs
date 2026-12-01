using CefFlashBrowser.Models.Sol;
using CefFlashBrowser.Services;
using CefFlashBrowser.Sol;
using CefFlashBrowser.Utils;
using Mzying2001.SimpleMvvm;
using Mzying2001.SimpleMvvm.Ioc;
using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;

namespace CefFlashBrowser.ViewModels
{
    public enum SolNodeChangeType
    {
        Added,
        Removed,
        NameChanged,
        ValueChanged
    }

    public class SolNodeViewModel : ViewModelBase
    {
        private LanguageService LanguageService
        {
            get => SimpleIoc.Global.GetInstance<LanguageService>();
        }

        /// <summary>
        /// Occurs when this node or any descendant node changes.
        /// This event is only raised on the root node.
        /// </summary>
        public event EventHandler<SolNodeChangeType> NodeChanged;

        public SolNodeViewModel Parent { get; }

        private object _name;
        public object Name
        {
            get => _name;
            set
            {
                if (!EqualityComparer<object>.Default.Equals(_name, value))
                {
                    if (Parent?.Value is SolArray arr)
                    {
                        if (value is string key)
                        {
                            if (arr.AssocPortion.ContainsKey(key))
                                throw new ArgumentException(LanguageService.GetFormattedString("error_arrKeyAreadyExists", key));
                        }
                        else if (value is int index)
                        {
                            if (index < 0 || index >= arr.DensePortion.Count)
                                throw new IndexOutOfRangeException();
                        }
                    }
                    else if (Parent?.Value is SolFileWrapper || Parent?.Value is SolObject)
                    {
                        if (value is string key)
                        {
                            if (Parent.Children.Any(node => key.Equals(node.Name)))
                                throw new ArgumentException(LanguageService.GetFormattedString("error_objPropAreadyExists", key));
                        }
                    }
                    var oldName = _name;
                    _name = value;
                    RaisePropertyChanged();
                    RaisePropertyChanged(nameof(DisplayName));
                    Parent?.OnChildrenNameChanged(this, oldName);
                    RaiseNodeChanged(SolNodeChangeType.NameChanged);
                }
            }
        }

        private object _value;
        public object Value
        {
            get => _value;
            set
            {
                if (!EqualityComparer<object>.Default.Equals(_value, value))
                {
                    UpdateValue(ref _value, value);
                    RaisePropertyChanged(nameof(TypeString));
                    UpdateChildren();
                    Parent?.OnChildrenValueChanged(this);
                    RaiseNodeChanged(SolNodeChangeType.ValueChanged);
                }
            }
        }

        private bool _isSelected = false;
        public bool IsSelected
        {
            get => _isSelected;
            set => UpdateValue(ref _isSelected, value);
        }

        private bool _isRemoved = false;
        public bool IsRemoved
        {
            get => _isRemoved;
            private set => UpdateValue(ref _isRemoved, value);
        }

        private ObservableCollection<SolNodeViewModel> _children;
        public ObservableCollection<SolNodeViewModel> Children
        {
            get => _children;
            set => UpdateValue(ref _children, value);
        }

        public string TypeString
        {
            get => SolHelper.GetTypeString(Value);
        }

        public bool IsArrayItem
        {
            get => Parent != null && Parent.Value is SolArray;
        }

        public string DisplayName
        {
            get
            {
                string name = Name == null ? "null" : Name.ToString();
                return IsArrayItem ? $"[{name}]" : name;
            }
        }

        public bool CanAddChild
        {
            get => Value is SolFileWrapper || Value is SolArray || Value is SolObject;
        }

        public bool CanRemove
        {
            get => Parent != null && !IsRemoved;
        }

        public bool CanRename
        {
            get => Name is string;
        }

        public bool CanMove
        {
            get => IsArrayItem && Name is int;
        }


        public void UpdateChildren()
        {
            var children = new ObservableCollection<SolNodeViewModel>();

            if (Value is SolFileWrapper file)
            {
                foreach (var pair in SolHelper.GetAllValues(file))
                {
                    children.Add(new SolNodeViewModel(this, pair.Key, pair.Value));
                }
            }
            else if (Value is SolArray arr)
            {
                foreach (var pair in arr.AssocPortion)
                {
                    children.Add(new SolNodeViewModel(this, pair.Key, pair.Value));
                }
                for (int i = 0; i < arr.DensePortion.Count; i++)
                {
                    children.Add(new SolNodeViewModel(this, i, arr.DensePortion[i]));
                }
            }
            else if (Value is SolObject obj)
            {
                foreach (var pair in obj.Properties)
                {
                    children.Add(new SolNodeViewModel(this, pair.Key, pair.Value));
                }
            }

            Children = children;
        }

        private void UpdateDensePortionNodeName()
        {
            if (Value is SolArray)
            {
                int index = 0;

                foreach (var node in Children)
                {
                    if (node.Name is int)
                    {
                        node._name = index++;
                        node.RaisePropertyChanged(nameof(Name));
                        node.RaisePropertyChanged(nameof(DisplayName));
                    }
                }
            }
        }

        protected virtual void OnChildrenValueChanged(SolNodeViewModel node)
        {
            if (Value is SolArray arr)
            {
                if (node.Name is string key)
                {
                    arr.AssocPortion[key] = node.Value;
                }
                else if (node.Name is int index)
                {
                    arr.DensePortion[index] = node.Value;
                }
            }
            else if (Value is SolObject obj)
            {
                obj.Properties[node.Name.ToString()] = node.Value;
            }
        }

        protected virtual void OnChildrenNameChanged(SolNodeViewModel node, object oldName)
        {
            if (Value is SolArray arr)
            {
                if (oldName is string key)
                {
                    arr.AssocPortion.Remove(key);
                    arr.AssocPortion[node.Name.ToString()] = node.Value;
                }
                else
                {
                    int index = (int)oldName;
                    int offset = (int)node.Name - index;

                    arr.DensePortion.RemoveAt(index);
                    arr.DensePortion.Insert(index + offset, node.Value);

                    // make sure the order is correct
                    int nodeIndex = Children.IndexOf(node);
                    Children.Move(nodeIndex, nodeIndex + offset);

                    UpdateDensePortionNodeName();
                }
            }
            else if (Value is SolObject obj)
            {
                string key = (string)oldName;
                obj.Properties.Remove(key);
                obj.Properties[node.Name.ToString()] = node.Value;
            }
        }

        public Dictionary<string, object> GetAllValues()
        {
            return Children.ToDictionary(x => x.Name.ToString(), x => x.Value);
        }

        /// <summary>
        /// Adds a new item to the current node.<br/>
        /// When the current node is Array, value with string key is added to the associative portion,
        /// otherwise it is added to the end of the dense portion.
        /// </summary>
        public void AddChild(object name, object value)
        {
            if (!CanAddChild) // Value is not SolFileWrapper, SolArray or SolObject
                return;

            SolNodeViewModel node = null;
            int insertIndex = 0;

            if (Value is SolFileWrapper)
            {
                node = new SolNodeViewModel(this, name, value);
            }
            else if (Value is SolArray arr)
            {
                if (name is string key)
                {
                    arr.AssocPortion.Add(key, value);
                    node = new SolNodeViewModel(this, key, value);
                }
                else
                {
                    // always insert at the end
                    int index = arr.DensePortion.Count;
                    arr.DensePortion.Insert(index, value);

                    insertIndex = Children.Count;
                    node = new SolNodeViewModel(this, index, value);
                }
            }
            else if (Value is SolObject obj)
            {
                obj.Properties.Add(name.ToString(), value);
                node = new SolNodeViewModel(this, name, value);
            }

            if (node != null)
            {
                Children.Insert(insertIndex, node);
                node.RaiseNodeChanged(SolNodeChangeType.Added);
            }
        }

        public void Remove()
        {
            if (!CanRemove) // Parent is null or already removed
                return;

            bool updateSiblingNames = false;

            if (Parent.Value is SolFileWrapper)
            {
                // do nothing
            }
            else if (Parent.Value is SolArray arr)
            {
                if (Name is string key)
                {
                    arr.AssocPortion.Remove(key);
                }
                else if (Name is int index)
                {
                    updateSiblingNames = true;
                    arr.DensePortion.RemoveAt(index);
                }
            }
            else if (Parent.Value is SolObject obj)
            {
                obj.Properties.Remove(Name.ToString());
            }

            Parent.Children.Remove(this);
            IsRemoved = true;

            if (updateSiblingNames)
                Parent.UpdateDensePortionNodeName();

            RaiseNodeChanged(SolNodeChangeType.Removed);
        }

        public SolNodeViewModel GetRoot()
        {
            var result = this;

            while (result.Parent != null)
                result = result.Parent;

            return result;
        }

        protected void RaiseNodeChanged(SolNodeChangeType type)
        {
            GetRoot().NodeChanged?.Invoke(this, type);
        }

        public SolNodeViewModel(SolNodeViewModel parent, object name, object value)
        {
            Parent = parent;
            _name = name;
            _value = value;
            UpdateChildren();
        }

        public SolNodeViewModel(SolFileWrapper file)
        {
            Parent = null;
            _name = file.SolName;
            _value = file;
            UpdateChildren();
        }
    }
}
