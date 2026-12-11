---
name: build-markitdown-embed
description: >-
  Rebuild the portable Python embed runtime for QuickLook.Plugin.Markitdown
  under build/bin (download Python 3.14.4 embed-amd64, enable site/pip, install
  markitdown[all]==0.1.10, and optionally extract only pandoc.exe from
  pandoc-*.zip into build/bin/Scripts). Use when the user asks to generate,
  download, or restore the markitdown embed, markitdown-v0.1.10,
  python-3.14.4-embed-amd64, build/bin markitdown binaries, or to run
  /build-markitdown-embed.
---

# build-markitdown-embed

Regenerate the portable MarkItDown runtime that was removed from repository
history into this repo's `build/bin/` (flat layout; no versioned subdirectory).

## Default outputs

| Item | Value |
|------|-------|
| Output directory | `<repo>/build/bin` |
| Python | 3.14.4 Windows embeddable amd64 |
| Package | `markitdown[all]==0.1.10` |
| Entrypoints | `Scripts\markitdown.exe`, `Scripts\pandoc.exe` (if `pandoc-*.zip` is present), and root `python.exe` |

## Hard rules

1. After invocation, **run** this skill's build script immediately; do not only describe the steps.
2. Default output path is fixed to the repo's `build/bin`; override only when the user gives another path.
3. **Do not** `git add` / commit that directory unless the user explicitly asks; it is large and should stay local / in packaging artifacts.
4. If the target directory already has runtime files and the user did not ask for a forced rebuild: say it already exists, then ask whether to overwrite with `-Force` (`-Force` preserves `pandoc-*.zip`).
5. After the build, confirm the `markitdown` version and that `Scripts\markitdown.exe` (and `Scripts\pandoc.exe` if applicable) exist, then report the output path and verification results to the user.

## Workflow

From the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1"
```

Force overwrite of existing contents (preserves `pandoc-*.zip`):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1" -Force
```

Custom version/path (uncommon):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1" `
  -PythonVersion 3.14.4 `
  -MarkitdownVersion 0.1.10 `
  -OutputDir "D:\GitHub\QuickLook.Plugin.Markitdown\build\bin" `
  -Force
```

## Script internals (do not hand-roll unless the script fails)

1. Download `https://www.python.org/ftp/python/<ver>/python-<ver>-embed-amd64.zip`
2. Extract into the output directory (`build/bin`)
3. Rewrite `python314._pth`: add `Lib\site-packages` and enable `import site`
4. Download `https://bootstrap.pypa.io/get-pip.py` and install pip
5. Install `markitdown[all]==<ver>`
6. Rewrite `Scripts\*.exe` shebangs to the relative form `#!<launcher_dir>\..\python.exe` (so the tree still runs after moving)
7. If `pandoc-*.zip` exists in the output directory (or `-PandocZip` is set), extract only `pandoc.exe` into `Scripts\pandoc.exe`
8. Remove `__pycache__` (via the repo's `build/remove_pycache.py` when present)
9. Smoke test: verify installed version and CLI files

## Failure handling

- Download failure: check network/proxy, then retry the same script; do not substitute a system-installed Python for the embed.
- pip/install failure: leave the partial directory and report the error; use `-Force` for a clean rebuild.
- Verification failure: do not claim success.

## Scripts

- `scripts/Build-MarkitdownEmbed.ps1` — download, extract, enable site, install pip, install markitdown, clean up, verify
