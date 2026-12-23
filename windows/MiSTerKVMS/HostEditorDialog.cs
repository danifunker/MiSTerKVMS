using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using MiSTerKVMS.Core;

namespace MiSTerKVMS;

/// <summary>Add or edit a host: where its video comes from (a capture server
/// stream or a capture card on this PC), the MiSTer, mouse options.</summary>
public sealed class HostEditorDialog : ContentDialog
{
    private readonly KvmsCore _core;
    private readonly TextBox _name = new() { Header = "Name", PlaceholderText = "As the capture server calls it" };

    private static readonly (string Kind, string Label)[] Sources =
    [
        ("capture", "MiSTerKVMS Capture (a stream on the network)"),
        ("local", "A capture card on this PC, a JetKVM or a PiKVM"),
    ];
    private readonly ComboBox _source = new() { Header = "Video & audio from", HorizontalAlignment = HorizontalAlignment.Stretch };

    // Capture server stream
    private readonly ComboBox _stream = new() { Header = "Stream", IsEditable = true, PlaceholderText = "Choose, or type mkvm://pc/stream", HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly Button _findStreams = new() { Content = "Find", VerticalAlignment = VerticalAlignment.Bottom };
    private readonly ProgressRing _searchingStreams = new() { Width = 16, Height = 16, IsActive = false, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(0, 0, 0, 8) };
    private readonly TextBlock _streamResult = Caption();
    private readonly ComboBox _quality = new() { Header = "Quality", HorizontalAlignment = HorizontalAlignment.Stretch };
    private static readonly (string Value, string Label)[] Qualities =
    [
        ("auto", "Automatic"),
        ("best", "Best (full size, for wired networks)"),
        ("balanced", "Balanced (up to 1080p)"),
        ("low", "Low (up to 720p, for slow Wi-Fi)"),
    ];
    private List<FoundStream> _foundStreams = [];

    // Capture card on this PC
    private readonly ComboBox _card = new() { Header = "Capture card", PlaceholderText = "Choose a card", HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly ComboBox _format = new() { Header = "Format", HorizontalAlignment = HorizontalAlignment.Stretch, Visibility = Visibility.Collapsed };
    private readonly ComboBox _audio = new() { Header = "Audio", HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly Button _findCards = new() { Content = "Refresh", VerticalAlignment = VerticalAlignment.Bottom };
    private readonly TextBlock _cardResult = Caption();
    private List<CaptureCard> _cards = [];

    // A JetKVM as the "card": its password (Credential Manager), where input
    // goes, and an address to add one the scan didn't find.
    private readonly StackPanel _jetkvmPanel = new() { Spacing = 12 };
    private readonly PasswordBox _jetkvmPassword = new() { Header = "JetKVM password", PlaceholderText = "None" };
    private readonly ComboBox _input = new() { Header = "Keyboard & mouse", HorizontalAlignment = HorizontalAlignment.Stretch };
    private static readonly (string Value, string Label)[] Inputs =
    [
        ("auto", "Through the JetKVM's USB (a real USB keyboard and mouse)"),
        ("mrext", "Through mrext Remote"),
    ];
    private readonly TextBox _jetkvmAddress = new() { Header = "JetKVM not listed? Its address", PlaceholderText = "192.168.1.60" };
    private readonly Button _addJetkvm = new() { Content = "Add", VerticalAlignment = VerticalAlignment.Bottom };
    // The same for a PiKVM.
    private readonly StackPanel _pikvmPanel = new() { Spacing = 12 };
    private readonly TextBox _pikvmUser = new() { Header = "PiKVM username", PlaceholderText = PiKvmLogins.DefaultUser };
    private readonly PasswordBox _pikvmPassword = new() { Header = "PiKVM password", PlaceholderText = "None" };
    private readonly ComboBox _pikvmInput = new() { Header = "Keyboard & mouse", HorizontalAlignment = HorizontalAlignment.Stretch };
    private static readonly (string Value, string Label)[] PiKvmInputs =
    [
        ("auto", "Through the PiKVM's USB (a real USB keyboard and mouse)"),
        ("mrext", "Through mrext Remote"),
    ];
    private readonly TextBox _pikvmAddress = new() { Header = "PiKVM not listed? Its address", PlaceholderText = "192.168.1.27" };
    private readonly Button _addPikvm = new() { Content = "Add", VerticalAlignment = VerticalAlignment.Bottom };
    /// <summary>This PC's audio inputs; the chosen device's own sound is
    /// listed before them.</summary>
    private List<AudioInput> _audioInputs = [];
    private readonly TextBlock _misterHeader = Section("MiSTer (keyboard & mouse via mrext Remote)");

    // MiSTer
    private readonly TextBox _misterHost = new() { Header = "MiSTer IP or hostname", PlaceholderText = "192.168.1.50" };
    private readonly NumberBox _misterPort = new() { Header = "mrext port", Minimum = 1, Maximum = 65535, SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Hidden };

    private readonly Slider _sensitivity = new() { Header = "Mouse sensitivity", Minimum = 0.1, Maximum = 4, StepFrequency = 0.05, TickFrequency = 0.5 };
    private readonly CheckBox _altClick = new() { Content = "Alt + click sends a middle click" };
    private readonly ToggleSwitch _rawMouse = new() { Header = "Raw mouse input", OnContent = "On", OffContent = "Off" };

    private readonly StackPanel _streamPanel = new() { Spacing = 12 };
    private readonly StackPanel _localPanel = new() { Spacing = 12 };
    private readonly StackPanel _misterPanel = new() { Spacing = 12 };
    private readonly TextBlock _misterViaServer = Caption("Keyboard and mouse go through the capture server, which knows this MiSTer's address.");

    private int _searchId;

    public HostProfile Profile { get; }

    public HostEditorDialog(KvmsCore core, HostProfile profile)
    {
        _core = core;
        Profile = profile;
        // While editing a PiKVM is one id; its sound (LocalAudio) says
        // whether that goes over SSH, and saving puts it back in the id.
        if (profile.PiKvmAddress is { } pikvm)
        {
            if (profile.LocalAudio.Length > 0 && profile.LocalVideo.StartsWith("pikvm-ssh://", StringComparison.OrdinalIgnoreCase))
                profile.LocalAudio = $"card:pikvm-ssh://{pikvm}";
            profile.LocalVideo = $"pikvm://{pikvm}";
        }
        bool isNew = profile.MisterHost.Length == 0 && profile.Stream.Length == 0 && profile.LocalVideo.Length == 0;
        Title = isNew ? "Add host" : "Edit host";
        PrimaryButtonText = "Save";
        CloseButtonText = "Cancel";
        DefaultButton = ContentDialogButton.Primary;

        _name.Text = profile.Name;
        _source.ItemsSource = Sources.Select(s => s.Label).ToList();
        // New hosts start on the capture server; old ones keep what they use.
        string kind = isNew ? "capture" : profile.SourceKind;
        _source.SelectedIndex = Array.FindIndex(Sources, s => s.Kind == kind);
        _stream.Text = profile.Stream;
        _quality.ItemsSource = Qualities.Select(q => q.Label).ToList();
        _quality.SelectedIndex = Math.Max(0, Array.FindIndex(Qualities, q => q.Value == profile.Quality));
        _misterHost.Text = profile.MisterHost;
        _misterPort.Value = profile.MisterPort;
        _sensitivity.Value = profile.MouseSensitivity;
        _altClick.IsChecked = profile.AltClickIsMiddle;
        _rawMouse.IsOn = profile.RawMouse;
        _input.ItemsSource = Inputs.Select(i => i.Label).ToList();
        _input.SelectedIndex = profile.Input == "mrext" ? 1 : 0;
        _pikvmInput.ItemsSource = PiKvmInputs.Select(i => i.Label).ToList();
        _pikvmInput.SelectedIndex = profile.Input == "mrext" ? 1 : 0;

        _source.SelectionChanged += (_, _) => ShowSource();
        // The server's name for the stream, unless one was typed (empty
        // also works: the core fills it in and keeps it in step).
        _stream.SelectionChanged += (_, _) =>
        {
            if (_stream.SelectedItem is FoundStream f && (Profile.NameFromServer || _name.Text.Trim().Length == 0))
                _name.Text = f.Name;
        };
        _findStreams.Click += (_, _) => FindStreams();
        _findCards.Click += (_, _) => FindCards();
        _card.SelectionChanged += (_, _) =>
        {
            if (_card.SelectedItem is CaptureCard c)
            {
                // The device's own sound; else the input chosen before,
                // unless that was another device's own.
                string chosen = (_audio.SelectedItem as AudioInput)?.Id ?? "";
                FillAudio(c.Audio.Length > 0 ? c.Audio : chosen.StartsWith("card:") ? "" : chosen);
            }
            ShowFormats();
            ShowKvm();
        };
        _input.SelectionChanged += (_, _) => ShowKvm();
        _addJetkvm.Click += (_, _) => AddJetKvm();
        _pikvmInput.SelectionChanged += (_, _) => ShowKvm();
        _addPikvm.Click += (_, _) => AddPiKvm();
        Opened += (_, _) => ShowSource(search: true);
        PrimaryButtonClick += (_, _) => Save();

        _streamPanel.Children.Add(SearchRow(_stream, _searchingStreams, _findStreams));
        _streamPanel.Children.Add(_streamResult);
        _streamPanel.Children.Add(_quality);
        _streamPanel.Children.Add(Caption("Streams come from MiSTerKVMS Capture running on the PC with the capture card. Several people can watch; one at a time controls the MiSTer."));

        _localPanel.Children.Add(SearchRow(_card, null, _findCards));
        _localPanel.Children.Add(_format);
        _localPanel.Children.Add(_audio);
        _localPanel.Children.Add(_cardResult);
        _localPanel.Children.Add(SearchRow(_jetkvmAddress, null, _addJetkvm));
        _localPanel.Children.Add(SearchRow(_pikvmAddress, null, _addPikvm));
        _localPanel.Children.Add(Caption("Only one program can use a capture card at a time: close OBS or MiSTerKVMS Capture if they have it open."));

        _jetkvmPanel.Children.Add(Section("JetKVM"));
        _jetkvmPanel.Children.Add(_jetkvmPassword);
        _jetkvmPanel.Children.Add(_input);
        _jetkvmPanel.Children.Add(Caption("The password is kept in Windows Credential Manager. A JetKVM v2 takes 1080p at 60 Hz. A JetKVM Mini only takes 1080p at 30 Hz (set it in MiSTer.ini) and has no HDMI sound: choose the input the MiSTer's sound goes to under Audio. One viewer at a time: opening the JetKVM's web page disconnects this PC."));
        _localPanel.Children.Add(_jetkvmPanel);

        _pikvmPanel.Children.Add(Section("PiKVM"));
        _pikvmPanel.Children.Add(_pikvmUser);
        _pikvmPanel.Children.Add(_pikvmPassword);
        _pikvmPanel.Children.Add(_pikvmInput);
        _pikvmPanel.Children.Add(Caption("The login is the one for the PiKVM's web page; it's kept in Windows Credential Manager. Several people can watch at once."));
        _localPanel.Children.Add(_pikvmPanel);

        _misterPanel.Children.Add(_misterHeader);
        _misterPanel.Children.Add(Row(_misterHost, _misterPort, 120));

        var rawNote = Caption("Sends your mouse's own movement without Windows pointer acceleration, so only the vintage OS accelerates it, like a mouse plugged straight in.");

        Content = new ScrollViewer
        {
            Content = new StackPanel
            {
                Spacing = 12,
                MinWidth = 460,
                Children =
                {
                    _name,
                    Section("Video & audio"),
                    _source,
                    _streamPanel,
                    _localPanel,
                    _misterViaServer,
                    _misterPanel,
                    Section("Mouse"),
                    _sensitivity,
                    _altClick,
                    _rawMouse,
                    rawNote,
                },
            },
        };
        ShowSource();
    }

    private string Kind => Sources[Math.Max(0, _source.SelectedIndex)].Kind;

    private void ShowSource(bool search = false)
    {
        string kind = Kind;
        _streamPanel.Visibility = kind == "capture" ? Visibility.Visible : Visibility.Collapsed;
        _localPanel.Visibility = kind == "local" ? Visibility.Visible : Visibility.Collapsed;
        _misterPanel.Visibility = kind == "capture" ? Visibility.Collapsed : Visibility.Visible;
        _misterViaServer.Visibility = kind == "capture" ? Visibility.Visible : Visibility.Collapsed;
        if (kind == "capture" && (search || _foundStreams.Count == 0)) FindStreams();
        if (kind == "local" && (search || _cards.Count == 0)) FindCards();
        ShowKvm();
    }

    private string ChosenVideo => _card.SelectedItem is CaptureCard c ? c.Id : Profile.LocalVideo;
    private bool IsJetKvm => ChosenVideo.StartsWith("jetkvm://", StringComparison.OrdinalIgnoreCase);
    private bool IsPiKvm => HostProfile.IsPiKvm(ChosenVideo);
    private string _passwordFor = "";
    private string _pikvmLoginFor = "";

    /// <summary>The JetKVM's or PiKVM's own settings, when one is chosen.</summary>
    private void ShowKvm()
    {
        bool jet = Kind == "local" && IsJetKvm;
        bool pi = Kind == "local" && IsPiKvm;
        _pikvmPanel.Visibility = pi ? Visibility.Visible : Visibility.Collapsed;
        if (pi && _pikvmLoginFor != ChosenVideo)
        {
            _pikvmLoginFor = ChosenVideo;
            (_pikvmUser.Text, _pikvmPassword.Password) = PiKvmLogins.Load(ChosenVideo);
        }
        _jetkvmPanel.Visibility = jet ? Visibility.Visible : Visibility.Collapsed;
        _misterHeader.Text = (jet && _input.SelectedIndex != 1) || (pi && _pikvmInput.SelectedIndex != 1)
            ? "MiSTer (optional: mrext Remote for the core's name)"
            : "MiSTer (keyboard & mouse via mrext Remote)";
        // Load the saved password once per JetKVM chosen.
        if (jet && _passwordFor != ChosenVideo)
        {
            _passwordFor = ChosenVideo;
            _jetkvmPassword.Password = JetKvmPasswords.Load(ChosenVideo);
        }
    }

    /// <summary>A JetKVM the scan didn't find (another network), by address.</summary>
    private void AddJetKvm()
    {
        var key = JetKvmPasswords.Key(_jetkvmAddress.Text);
        if (key.Length == 0) return;
        var id = $"jetkvm://{key}";
        var card = _cards.FirstOrDefault(c => c.Id == id);
        if (card == null)
        {
            card = new CaptureCard { Id = id, Name = $"JetKVM ({key})" };
            _cards = [.. _cards, card];
            _card.ItemsSource = _cards;
        }
        _card.SelectedItem = card;
        _jetkvmAddress.Text = "";
        ShowKvm();
    }

    /// <summary>A PiKVM the scan didn't find, by address.</summary>
    private void AddPiKvm()
    {
        var key = PiKvmLogins.Key(_pikvmAddress.Text);
        if (key.Length == 0) return;
        var id = $"pikvm://{key}";
        var card = _cards.FirstOrDefault(c => c.Id == id);
        if (card == null)
        {
            card = new CaptureCard { Id = id, Name = $"PiKVM ({key})", Audio = $"card:{id}" };
            _cards = [.. _cards, card];
            _card.ItemsSource = _cards;
        }
        _card.SelectedItem = card;
        _pikvmAddress.Text = "";
        ShowKvm();
    }

    private static TextBlock Caption(string text = "") => new()
    {
        Text = text,
        TextWrapping = TextWrapping.Wrap,
        Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
    };

    private static TextBlock Section(string text) => new()
    {
        Text = text,
        Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"],
        Margin = new Thickness(0, 8, 0, 0),
    };

    private static Grid Row(FrameworkElement wide, FrameworkElement narrow, double narrowWidth)
    {
        var grid = new Grid { ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(narrowWidth) });
        grid.Children.Add(wide);
        Grid.SetColumn(narrow, 1);
        grid.Children.Add(narrow);
        return grid;
    }

    private static Grid SearchRow(FrameworkElement field, ProgressRing? ring, Button button)
    {
        var row = new Grid { ColumnSpacing = 8 };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        row.Children.Add(field);
        if (ring != null)
        {
            Grid.SetColumn(ring, 1);
            row.Children.Add(ring);
        }
        Grid.SetColumn(button, 2);
        row.Children.Add(button);
        return row;
    }

    /// <summary>Capture server streams on the network (mDNS, a couple of
    /// seconds, off the UI thread).</summary>
    private async void FindStreams()
    {
        int id = ++_searchId;
        _searchingStreams.IsActive = true;
        _findStreams.IsEnabled = false;
        _streamResult.Text = "Looking for streams…";
        List<FoundStream> found = [];
        await Task.Run(() =>
        {
            try
            {
                found = _core.Call<List<FoundStream>>("findStreams", new { waitMs = 2500 });
            }
            catch (CoreException)
            {
            }
        });
        if (id != _searchId) return;
        _searchingStreams.IsActive = false;
        _findStreams.IsEnabled = true;
        _foundStreams = found;
        string typed = _stream.Text;
        _stream.ItemsSource = found;
        var current = found.FirstOrDefault(f => f.Address == typed || f.Name == Profile.StreamName);
        if (current != null) _stream.SelectedItem = current;
        else _stream.Text = typed;
        if (found.Count == 0)
            _streamResult.Text = "No streams found. Is MiSTerKVMS Capture running on the capture PC, with a stream set up? You can also type its address.";
        else
        {
            _streamResult.Text = found.Count == 1 ? "Found 1 stream." : $"Found {found.Count} streams.";
            if (typed.Length == 0 && found.Count == 1) _stream.SelectedItem = found[0];
        }
    }

    private async void FindCards()
    {
        _findCards.IsEnabled = false;
        _cardResult.Text = "Looking for capture cards, JetKVMs and PiKVMs…";
        List<CaptureCard> cards = [];
        List<AudioInput> audio = [];
        await Task.Run(() =>
        {
            try
            {
                cards = _core.Call<List<CaptureCard>>("captureCards");
                audio = _core.Call<List<AudioInput>>("audioInputs");
            }
            catch (CoreException)
            {
            }
        });
        _findCards.IsEnabled = true;
        _cards = cards;
        _card.ItemsSource = cards;
        _audioInputs = audio;
        _card.SelectedItem = cards.FirstOrDefault(c => c.Id == Profile.LocalVideo) ?? (cards.Count == 1 && Profile.LocalVideo.Length == 0 ? cards[0] : null);
        FillAudio(Profile.LocalVideo.Length > 0 ? Profile.LocalAudio : (_card.SelectedItem as CaptureCard)?.Audio ?? "");
        _cardResult.Text = cards.Count == 0 ? "No capture cards, JetKVMs or PiKVMs found." : "";
        ShowKvm();
    }

    /// <summary>The chosen card's sizes and frame rates, plus "Automatic";
    /// the saved one stays chosen while it's the same card.</summary>
    private void ShowFormats()
    {
        var card = _card.SelectedItem as CaptureCard;
        var list = new List<CardFormat> { new() { Spec = "", Label = "Automatic (the card's best)" } };
        if (card != null) list.AddRange(card.Formats);
        string want = card != null && card.Id == Profile.LocalVideo ? Profile.LocalFormat : "";
        if (want.Length > 0 && !list.Any(f => f.Spec == want)) list.Add(new CardFormat { Spec = want, Label = want });
        _format.ItemsSource = list;
        _format.SelectedItem = list.First(f => f.Spec == want);
        _format.Visibility = card != null && card.Formats.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    /// <summary>The sound to choose from: none, the chosen device's own,
    /// this PC's inputs; with <paramref name="id"/> chosen.</summary>
    private void FillAudio(string id)
    {
        var list = new List<AudioInput> { new() { Id = "", Name = "No audio" } };
        if (IsPiKvm)
        {
            var key = PiKvmLogins.Key(ChosenVideo);
            list.Add(new() { Id = $"card:pikvm://{key}", Name = "PiKVM HDMI sound" });
            list.Add(new() { Id = $"card:pikvm-ssh://{key}", Name = "PiKVM HDMI sound, uncompressed (over SSH)" });
        }
        else if (IsJetKvm)
        {
            list.Add(new() { Id = $"card:{ChosenVideo}", Name = "JetKVM v2 HDMI sound (over SSH)" });
        }
        list.AddRange(_audioInputs);
        _audio.ItemsSource = list;
        _audio.SelectedItem = list.FirstOrDefault(a => a.Id == id) ?? list[0];
    }

    private void Save()
    {
        Profile.Name = _name.Text.Trim();
        Profile.Source = Kind;
        Profile.Stream = _stream.SelectedItem is FoundStream f ? f.Address : _stream.Text.Trim();
        Profile.Quality = Qualities[Math.Max(0, _quality.SelectedIndex)].Value;
        if (_card.SelectedItem is CaptureCard card)
        {
            Profile.LocalVideo = card.Id;
            Profile.LocalFormat = card.Formats.Count > 0 ? (_format.SelectedItem as CardFormat)?.Spec ?? "" : "";
        }
        // Not listed yet (still looking): keep the saved one.
        if (_audio.SelectedItem is AudioInput sound) Profile.LocalAudio = sound.Id;
        Profile.MisterHost = _misterHost.Text.Trim();
        Profile.MisterPort = double.IsNaN(_misterPort.Value) ? (ushort)8182 : (ushort)_misterPort.Value;
        Profile.MouseSensitivity = Math.Round(_sensitivity.Value, 2);
        Profile.AltClickIsMiddle = _altClick.IsChecked == true;
        Profile.RawMouse = _rawMouse.IsOn;
        Profile.Input = IsPiKvm ? PiKvmInputs[Math.Max(0, _pikvmInput.SelectedIndex)].Value : Inputs[Math.Max(0, _input.SelectedIndex)].Value;
        if (Kind == "local" && IsJetKvm) JetKvmPasswords.Save(_core, Profile.LocalVideo, _jetkvmPassword.Password);
        if (Kind == "local" && IsPiKvm)
        {
            PiKvmLogins.Save(_core, Profile.LocalVideo, _pikvmUser.Text, _pikvmPassword.Password);
            if (Profile.LocalAudio.StartsWith("card:pikvm-ssh://", StringComparison.OrdinalIgnoreCase))
                Profile.LocalVideo = Profile.LocalAudio["card:".Length..];
        }
    }
}
