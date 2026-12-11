using Microsoft.Win32;
using QuickLook.Common.Commands;
using QuickLook.Common.Controls;
using QuickLook.Common.Helpers;
using QuickLook.Common.Plugin;
using QuickLook.Common.Plugin.MoreMenu;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Threading.Tasks;
using System.Windows;

namespace QuickLook.Plugin.Markitdown;

public sealed class Plugin : IViewer, IMoreMenuExtended
{
    private static readonly string[] Extensions =
    [
        ".pdf",
        ".docx", ".doc",
        ".pptx", ".ppt",
        ".xlsx", ".xls",
        ".html", ".htm",
        ".csv", ".json", ".xml",
        ".epub",
        ".msg",
        ".ipynb",
        ".rtf",
        ".odt", ".ods", ".odp",
        ".png", ".jpg", ".jpeg", ".webp", ".gif", ".tif", ".tiff", ".bmp",
        ".wav", ".mp3", ".m4a",
        ".zip",
    ];

    public int Priority => int.MinValue;

    public IEnumerable<IMenuItem> MenuItems => GetMenuItems();

    public void Init()
    {
    }

    public bool CanHandle(string path)
    {
        // Only contribute to the More menu; never become the active viewer.
        return false;
    }

    public void Prepare(string path, ContextObject context)
    {
    }

    public void View(string path, ContextObject context)
    {
        context.IsBusy = false;
    }

    public void Cleanup()
    {
        GC.SuppressFinalize(this);
    }

    private IEnumerable<IMenuItem> GetMenuItems()
    {
        var path = GetInvokedPath();
        if (string.IsNullOrWhiteSpace(path) || !IsSupported(path))
            yield break;

        var translationFile = Path.Combine(
            Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location) ?? string.Empty,
            "Translations.config");

        yield return new MoreMenuItem
        {
            Icon = FontSymbols.SaveAs,
            Header = TranslationHelper.Get("MW_ExportAsMarkdown", translationFile),
            Command = new AsyncRelayCommand(ExportAsMarkdownAsync),
        };
    }

    private static async Task ExportAsMarkdownAsync()
    {
        var sourcePath = GetInvokedPath();
        if (string.IsNullOrWhiteSpace(sourcePath) || !File.Exists(sourcePath))
        {
            ShowError(TranslationHelper.Get("MSG_ExportNoSource", GetTranslationFile()));
            return;
        }

        if (!IsSupported(sourcePath))
        {
            ShowError(TranslationHelper.Get("MSG_ExportUnsupported", GetTranslationFile()));
            return;
        }

        var dialog = new SaveFileDialog
        {
            Title = TranslationHelper.Get("MW_ExportAsMarkdown", GetTranslationFile()),
            Filter = "Markdown (*.md)|*.md",
            DefaultExt = ".md",
            AddExtension = true,
            FileName = Path.GetFileNameWithoutExtension(sourcePath) + ".md",
            InitialDirectory = Path.GetDirectoryName(sourcePath),
            OverwritePrompt = true,
        };

        if (dialog.ShowDialog() != true)
            return;

        var outputPath = dialog.FileName;
        try
        {
            await Task.Run(() => ConvertWithMarkitdown(sourcePath, outputPath)).ConfigureAwait(true);
            MessageBox.Show(
                string.Format(TranslationHelper.Get("MSG_ExportSuccess", GetTranslationFile()), outputPath),
                "QuickLook",
                MessageBoxButton.OK,
                MessageBoxImage.Information);
        }
        catch (Exception ex)
        {
            ShowError(string.Format(TranslationHelper.Get("MSG_ExportError", GetTranslationFile()), ex.Message));
        }
    }

    private static void ConvertWithMarkitdown(string sourcePath, string outputPath)
    {
        var markitdown = ResolveMarkitdownPath();
        if (!File.Exists(markitdown))
            throw new FileNotFoundException(
                TranslationHelper.Get("MSG_MarkitdownMissing", GetTranslationFile()),
                markitdown);

        var binDir = Path.GetDirectoryName(markitdown) ?? string.Empty;
        var startInfo = new ProcessStartInfo
        {
            FileName = markitdown,
            Arguments = $"\"{sourcePath}\" -o \"{outputPath}\"",
            WorkingDirectory = binDir,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };

        // Ensure sibling pandoc.exe is discoverable if MarkItDown shells out to it.
        var pathEnv = Environment.GetEnvironmentVariable("PATH") ?? string.Empty;
        startInfo.Environment["PATH"] = string.IsNullOrEmpty(binDir)
            ? pathEnv
            : binDir + Path.PathSeparator + pathEnv;

        using var process = new Process { StartInfo = startInfo };

        process.Start();
        var stdout = process.StandardOutput.ReadToEnd();
        var stderr = process.StandardError.ReadToEnd();
        process.WaitForExit();

        if (process.ExitCode != 0 || !File.Exists(outputPath) || new FileInfo(outputPath).Length == 0)
        {
            var detail = string.IsNullOrWhiteSpace(stderr) ? stdout : stderr;
            throw new InvalidOperationException(string.IsNullOrWhiteSpace(detail)
                ? $"markitdown exited with code {process.ExitCode}."
                : detail.Trim());
        }
    }

    private static string ResolveMarkitdownPath()
    {
        var pluginDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location)
            ?? AppDomain.CurrentDomain.BaseDirectory;
        var local = Path.Combine(pluginDir, "bin", "markitdown.exe");
        if (File.Exists(local))
            return local;

        // Legacy layout from the old Python embed package.
        var legacy = Path.Combine(pluginDir, "bin", "Scripts", "markitdown.exe");
        if (File.Exists(legacy))
            return legacy;

        return Path.Combine(
            SettingHelper.LocalDataPath,
            @"QuickLook.Plugin\QuickLook.Plugin.Markitdown\bin\markitdown.exe");
    }

    private static bool IsSupported(string path)
    {
        return !Directory.Exists(path)
            && Extensions.Any(ext => path.EndsWith(ext, StringComparison.OrdinalIgnoreCase));
    }

    private static string GetInvokedPath()
    {
        try
        {
            var type = AppDomain.CurrentDomain
                .GetAssemblies()
                .Select(a => a.GetType("QuickLook.ViewWindowManager", throwOnError: false))
                .FirstOrDefault(t => t != null);
            if (type is null)
                return null;

            var getInstance = type.GetMethod(
                "GetInstance",
                BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic);
            var instance = getInstance?.Invoke(null, null);
            if (instance is null)
                return null;

            var field = type.GetField("_invokedPath", BindingFlags.Instance | BindingFlags.NonPublic);
            return field?.GetValue(instance) as string;
        }
        catch (Exception ex)
        {
            Debug.WriteLine(ex);
            return null;
        }
    }

    private static string GetTranslationFile()
    {
        return Path.Combine(
            Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location) ?? string.Empty,
            "Translations.config");
    }

    private static void ShowError(string message)
    {
        MessageBox.Show(message, "QuickLook", MessageBoxButton.OK, MessageBoxImage.Error);
    }
}
