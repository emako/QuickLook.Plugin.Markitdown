![QuickLook icon](https://user-images.githubusercontent.com/1687847/29485863-8cd61b7c-84e2-11e7-97d5-eacc2ba10d28.png)

# QuickLook.Plugin.Markitdown

A [QuickLook](https://github.com/QL-Win/QuickLook) plugin that adds a **More** menu action to export the currently previewed file as Markdown, powered by [MarkItDown](https://github.com/microsoft/markitdown).

This plugin does not replace the active viewer. It only contributes an **Export as Markdown** item when the previewed file type is supported.

## Features

- Export from QuickLook’s More menu to a `.md` file via Save As
- Ships a portable `markitdown.exe` (PyInstaller) and `pandoc.exe` — no separate Python install required
- English and Simplified Chinese UI strings

## Supported formats

| Category | Extensions |
| --- | --- |
| Documents | `.pdf`, `.docx`, `.doc`, `.rtf`, `.epub`, `.odt` |
| Presentations | `.pptx`, `.ppt`, `.odp` |
| Spreadsheets | `.xlsx`, `.xls`, `.ods`, `.csv` |
| Web / data | `.html`, `.htm`, `.json`, `.xml` |
| Notebooks / mail | `.ipynb`, `.msg` |
| Images | `.png`, `.jpg`, `.jpeg`, `.webp`, `.gif`, `.tif`, `.tiff`, `.bmp` |
| Audio | `.wav`, `.mp3`, `.m4a` |
| Archives | `.zip` |

Conversion quality depends on MarkItDown and the source file. Some formats (for example OCR-heavy images or complex Office layouts) may produce partial or imperfect Markdown.

## Download and installation

1. Go to the [Releases](https://github.com/emako/QuickLook.Plugin.Markitdown/releases) page and download the latest `.qlplugin`.
2. Make sure QuickLook is running. Select the downloaded `.qlplugin` file and press Spacebar.
3. Click **Install** in the popup window.
4. Restart QuickLook.

To uninstall, quit QuickLook and remove the `QuickLook.Plugin.Markitdown` folder from QuickLook’s plugin data directory.

## Usage

1. Select a supported file in Explorer and press Spacebar to open QuickLook.
2. Open the **More** menu in the preview window.
3. Choose **Export as Markdown**.
4. Pick a destination `.md` path and confirm.

## Development

### Prerequisites

- [.NET Framework 4.6.2](https://dotnet.microsoft.com/download/dotnet-framework/net462) targeting pack / Visual Studio with desktop workload
- A local clone of [QuickLook](https://github.com/QL-Win/QuickLook) next to this repo (the project references `../QuickLook/QuickLook.Common`)
- `build/bin/markitdown.exe` and `build/bin/pandoc.exe` (see below)

### Build the embedded MarkItDown binaries

From the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1"
```

After replacing `markitdown.exe`, strip its icon and stamp File/Product versions:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File build\strip-exe-icon.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File build\set-exe-version.ps1 -AllBin
```

### Build and pack the plugin

1. Clone this repository beside your QuickLook source tree.
2. Build with the **Release** configuration.
3. Run `build\pack-zip.ps1`.
4. The packaged `QuickLook.Plugin.Markitdown.qlplugin` appears in the project directory.

## Credits

- [QuickLook](https://github.com/QL-Win/QuickLook) — Windows Quick Look host
- [MarkItDown](https://github.com/microsoft/markitdown) — document-to-Markdown conversion
- [Pandoc](https://pandoc.org/) — used by MarkItDown for some formats

## License

MIT License
