using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using PrintPilotProxy.App.ViewModels;

namespace PrintPilotProxy.App.Views;

public partial class MainWindow : Window
{
    public MainWindow(MainViewModel mainViewModel)
    {
        InitializeComponent();
        DataContext = mainViewModel;
    }

    /// <summary>Matches the system title bar to the dark theme. Windows versions without an attribute ignore the call.</summary>
    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);

        var handle = new WindowInteropHelper(this).Handle;
        SetAttribute(handle, DwmUseImmersiveDarkMode, 1);

        // Windows 11 only: the exact sidebar and text colours instead of the generic dark grey.
        SetAttribute(handle, DwmCaptionColor, ColorRef("DarkBackgroundColor"));
        SetAttribute(handle, DwmTextColor, ColorRef("TextColor"));
    }

    private const int DwmUseImmersiveDarkMode = 20;
    private const int DwmCaptionColor = 35;
    private const int DwmTextColor = 36;

    // COLORREF is 0x00BBGGRR.
    private int ColorRef(string resourceKey)
    {
        var color = (System.Windows.Media.Color)FindResource(resourceKey);
        return color.R | (color.G << 8) | (color.B << 16);
    }

    private static void SetAttribute(IntPtr window, int attribute, int value)
        => _ = DwmSetWindowAttribute(window, attribute, ref value, sizeof(int));

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
}
