# Agent Guidelines

## Git commit messages

- Do not end commit subjects or bodies with a period (`.`)
- Prefer concise, imperative phrasing without a trailing period

Examples:

```text
# Bad
Fix markdown preview crash.
Improve Markitdown conversion.

# Good
Fix markdown preview crash
Improve Markitdown conversion
```

## markitdown.exe icon

- `build/bin/markitdown.exe` must ship **without** an embedded Windows icon
- After building or replacing `markitdown.exe`, always strip the icon:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File build\strip-exe-icon.ps1
```

- Prefer building with PyInstaller `--icon NONE` (see `docs/skills/build-markitdown-embed`), then still run `build/strip-exe-icon.ps1` to clear any leftover icon resources
- Do not use naive `UpdateResource`/Resource Hacker edits on this onefile EXE; they can truncate the PyInstaller payload. Use `build/strip-exe-icon.ps1` only (it preserves the overlay)

## Current build/bin EXE versions

Record the versions actually shipped under `build/bin`. Update this table whenever either EXE is rebuilt or replaced.

| EXE | CLI (`--version`) | FileVersion / ProductVersion |
| --- | --- | --- |
| `build/bin/markitdown.exe` | `markitdown 0.1.10` | `0.1.10.0` |
| `build/bin/pandoc.exe` | `pandoc 3.14` | `3.14.0.0` |

## exe FileVersion

- `build/bin/markitdown.exe` and `build/bin/pandoc.exe` must have Windows **File version** / **Product version** so Explorer properties show the upstream version
- After building or replacing either EXE, stamp versions:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File build\set-exe-version.ps1 -AllBin
```

- Then refresh the **Current build/bin EXE versions** table above to match CLI and FileVersion
- `set-exe-version.ps1` preserves PE overlays; do not replace it with tools that rewrite the EXE without overlay restore
