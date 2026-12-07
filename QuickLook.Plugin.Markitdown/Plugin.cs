using QuickLook.Common.Plugin;
using System;
using System.IO;
using System.Windows;

namespace QuickLook.Plugin.ChmViewer;

public sealed class Plugin : IViewer
{
    private ChmWebpagePanel _panel;

    /// <summary>
    /// The implementation of this plugin is better than following
    /// https://github.com/emako/QuickLook.Plugin.SumatraPDFReader
    /// </summary>
    public int Priority => 2;

    public void Init()
    {
    }

    public bool CanHandle(string path)
    {
        return !Directory.Exists(path)
            && Path.GetExtension(path).Equals(".chm", StringComparison.OrdinalIgnoreCase);
    }

    public void Prepare(string path, ContextObject context)
    {
        context.PreferredSize = new Size(1280, 720);
    }

    public void View(string path, ContextObject context)
    {
        _panel = new ChmWebpagePanel();
        _panel.PreviewCompiledHtmlHelp(path);

        context.ViewerContent = _panel;
        context.Title = Path.GetFileName(path);
        context.IsBusy = false;
    }

    public void Cleanup()
    {
        _panel?.Dispose();
        _panel = null;
        GC.SuppressFinalize(this);
    }
}
