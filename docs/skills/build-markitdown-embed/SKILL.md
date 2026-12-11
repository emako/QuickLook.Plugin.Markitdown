---
name: build-markitdown-embed
description: >-
  Rebuild the portable MarkItDown CLI for QuickLook.Plugin.Markitdown under
  build/bin using PyInstaller (one-file markitdown.exe) plus pandoc.exe extracted
  from pandoc-*.zip. Use when the user asks to generate, download, or restore the
  markitdown binary, pyinstaller markitdown, build/bin markitdown.exe, or to run
  /build-markitdown-embed.
---

# build-markitdown-embed

Regenerate the portable MarkItDown binaries into this repo's `build/bin/`.

## Default outputs

| Item | Value |
|------|-------|
| Output directory | `<repo>/build/bin` |
| Python (build-time) | 3.14.4 |
| Package | `markitdown[all]==0.1.10` |
| Artifacts | `markitdown.exe` (PyInstaller onefile), `pandoc.exe` |

## Hard rules

1. After invocation, **run** this skill's build script immediately; do not only describe the steps.
2. Default output path is fixed to the repo's `build/bin`; override only when the user gives another path.
3. **Do not** `git add` / commit that directory unless the user explicitly asks; binaries are large and should stay local / in packaging artifacts.
4. If `markitdown.exe` already exists and the user did not ask for a forced rebuild: say it already exists, then ask whether to overwrite with `-Force` (`-Force` preserves `pandoc-*.zip`).
5. After the build, confirm `markitdown.exe --version` and that `pandoc.exe` exists, then report the output path and verification results to the user.

## Workflow

From the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1"
```

Force rebuild:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1" -Force
```

Custom Python / versions:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "docs\skills\build-markitdown-embed\scripts\Build-MarkitdownEmbed.ps1" `
  -PythonExe "C:\path\to\python3.14.4\python.exe" `
  -MarkitdownVersion 0.1.10 `
  -Force
```

## Script internals (do not hand-roll unless the script fails)

1. Resolve Python 3.14.4 (`-PythonExe`, or uv's cpython-3.14.4)
2. Create a temporary venv and install `markitdown[all]` + `pyinstaller`
3. Freeze a console onefile `markitdown.exe` (`--collect-all markitdown/magika/onnxruntime`)
4. Replace `build/bin` contents except `pandoc-*.zip` / existing `pandoc.exe`
5. Extract `pandoc.exe` from `pandoc-*.zip` when needed
6. Smoke test: `markitdown.exe --version`

## Failure handling

- Missing Python 3.14.4: install with `uv python install 3.14.4`, or pass `-PythonExe`.
- pip / PyInstaller failure: leave the temp tree message in the log; re-run with `-Force`.
- Verification failure: do not claim success.

## Scripts

- `scripts/Build-MarkitdownEmbed.ps1` — venv, PyInstaller onefile, pandoc sync, verify
