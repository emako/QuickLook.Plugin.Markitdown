#Requires -Version 5.1
<#
.SYNOPSIS
  Build a standalone markitdown.exe with PyInstaller into build/bin.

.DESCRIPTION
  Creates a temporary venv, installs markitdown[all] + pyinstaller, freezes a
  one-file markitdown.exe, and keeps only:
    build/bin/markitdown.exe
    build/bin/pandoc.exe
  If pandoc-*.zip is present (or -PandocZip is set), extracts pandoc.exe.
#>
[CmdletBinding()]
param(
    [string]$PythonExe = "",
    [string]$MarkitdownVersion = "0.1.10",
    [string]$OutputDir = "",
    [string]$PandocZip = "",
    [switch]$Force
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Write-Step([string]$Message) {
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Resolve-Python314 {
    param([string]$Preferred)

    if (-not [string]::IsNullOrWhiteSpace($Preferred)) {
        if (-not (Test-Path -LiteralPath $Preferred)) {
            throw "Python executable not found: $Preferred"
        }
        return (Resolve-Path -LiteralPath $Preferred).Path
    }

    $candidates = @(
        "$env:APPDATA\uv\python\cpython-3.14.4-windows-x86_64-none\python.exe",
        "$env:USERPROFILE\.local\share\uv\python\cpython-3.14.4-windows-x86_64-none\python.exe"
    )

    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) {
            return $c
        }
    }

    $py = Get-Command py -ErrorAction SilentlyContinue
    if ($py) {
        $listed = & py -0p 2>$null
        $match = $listed | Where-Object { $_ -match '3\.14\.4' -and $_ -match 'python\.exe' } | Select-Object -First 1
        if ($match -match '(?<path>[A-Z]:\\.*python\.exe)') {
            return $Matches['path']
        }
    }

    throw "Python 3.14.4 not found. Pass -PythonExe or install via: uv python install 3.14.4"
}

# docs/skills/build-markitdown-embed/scripts -> repo root
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..\..")).Path
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $repoRoot "build\bin"
}

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

$pythonExe = Resolve-Python314 -Preferred $PythonExe
Write-Step "Python:    $pythonExe"
Write-Step "Package:   markitdown[all]==$MarkitdownVersion"
Write-Step "Output:    $OutputDir"

$markitdownOut = Join-Path $OutputDir "markitdown.exe"
$pandocOut = Join-Path $OutputDir "pandoc.exe"

if ((Test-Path -LiteralPath $markitdownOut) -and -not $Force) {
    Write-Host "markitdown.exe already exists. Re-run with -Force to rebuild." -ForegroundColor Yellow
    Write-Host "Keeping existing output. Pandoc sync will still run." -ForegroundColor Yellow
}
else {
    $workRoot = Join-Path $env:TEMP ("markitdown-pyinstaller-" + [guid]::NewGuid().ToString("N"))
    $venvDir = Join-Path $workRoot "venv"
    $entryScript = Join-Path $workRoot "markitdown_cli.py"
    $distDir = Join-Path $workRoot "dist"
    $buildDir = Join-Path $workRoot "build"

    try {
        Write-Step "Creating venv at $venvDir"
        & $pythonExe -m venv $venvDir
        if ($LASTEXITCODE -ne 0) { throw "Failed to create venv" }

        $venvPython = Join-Path $venvDir "Scripts\python.exe"
        $venvPip = Join-Path $venvDir "Scripts\pip.exe"

        Write-Step "Upgrading pip"
        & $venvPython -m pip install --upgrade pip
        if ($LASTEXITCODE -ne 0) { throw "pip upgrade failed" }

        Write-Step "Installing markitdown[all]==$MarkitdownVersion and pyinstaller"
        & $venvPip install "markitdown[all]==$MarkitdownVersion" "pyinstaller"
        if ($LASTEXITCODE -ne 0) { throw "pip install failed" }

        @"
from markitdown.__main__ import main

if __name__ == "__main__":
    main()
"@ | Set-Content -LiteralPath $entryScript -Encoding UTF8

        Write-Step "Running PyInstaller (onefile)"
        & $venvPython -m PyInstaller `
            --noconfirm `
            --clean `
            --onefile `
            --console `
            --name markitdown `
            --icon NONE `
            --distpath $distDir `
            --workpath $buildDir `
            --specpath $workRoot `
            --collect-all markitdown `
            --collect-all magika `
            --collect-all onnxruntime `
            --hidden-import markitdown `
            --hidden-import markitdown.__main__ `
            --hidden-import markitdown.converters `
            $entryScript
        if ($LASTEXITCODE -ne 0) { throw "PyInstaller failed" }

        $built = Join-Path $distDir "markitdown.exe"
        if (-not (Test-Path -LiteralPath $built)) {
            throw "PyInstaller did not produce markitdown.exe"
        }

        Write-Step "Cleaning output directory (preserving pandoc-*.zip)"
        Get-ChildItem -LiteralPath $OutputDir -Force |
            Where-Object { $_.Name -notlike "pandoc-*.zip" -and $_.Name -ne "pandoc.exe" } |
            Remove-Item -Recurse -Force

        Write-Step "Copying markitdown.exe"
        Copy-Item -LiteralPath $built -Destination $markitdownOut -Force
    }
    finally {
        if (Test-Path -LiteralPath $workRoot) {
            Write-Step "Removing temp build tree"
            Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# Sync pandoc.exe into build/bin
$resolvedPandocZip = $PandocZip
if ([string]::IsNullOrWhiteSpace($resolvedPandocZip)) {
    $candidate = Get-ChildItem -LiteralPath $OutputDir -Filter "pandoc-*.zip" -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if ($candidate) {
        $resolvedPandocZip = $candidate.FullName
    }
}

if (-not (Test-Path -LiteralPath $pandocOut)) {
    # Fall back to old Scripts layout if present
    $legacy = Join-Path $OutputDir "Scripts\pandoc.exe"
    if (Test-Path -LiteralPath $legacy) {
        Write-Step "Moving legacy Scripts\pandoc.exe to output root"
        Move-Item -LiteralPath $legacy -Destination $pandocOut -Force
    }
}

if (-not [string]::IsNullOrWhiteSpace($resolvedPandocZip)) {
    if (-not (Test-Path -LiteralPath $resolvedPandocZip)) {
        throw "Pandoc archive not found: $resolvedPandocZip"
    }
    if (-not (Test-Path -LiteralPath $pandocOut) -or $Force) {
        Write-Step "Extracting pandoc.exe from $(Split-Path -Leaf $resolvedPandocZip)"
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::OpenRead($resolvedPandocZip)
        try {
            $entry = $zip.Entries | Where-Object { $_.Name -ieq "pandoc.exe" } | Select-Object -First 1
            if (-not $entry) {
                throw "pandoc.exe not found inside $resolvedPandocZip"
            }
            if (Test-Path -LiteralPath $pandocOut) {
                Remove-Item -LiteralPath $pandocOut -Force
            }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $pandocOut, $true)
        }
        finally {
            $zip.Dispose()
        }
    }
}

if (-not (Test-Path -LiteralPath $markitdownOut)) {
    throw "markitdown.exe missing after build: $markitdownOut"
}
if (-not (Test-Path -LiteralPath $pandocOut)) {
    Write-Warning "pandoc.exe is missing. Place pandoc-*.zip under build/bin or pass -PandocZip."
}

Write-Step "Verifying markitdown.exe"
$verify = & $markitdownOut --version 2>&1
Write-Host $verify
if ($LASTEXITCODE -ne 0) {
    throw "markitdown.exe --version failed"
}

$stripScript = Join-Path $repoRoot "build\strip-exe-icon.ps1"
if (Test-Path -LiteralPath $stripScript) {
    Write-Step "Stripping markitdown.exe icon"
    powershell -NoProfile -ExecutionPolicy Bypass -File $stripScript -ExePath $markitdownOut
    if ($LASTEXITCODE -ne 0) { throw "strip-exe-icon.ps1 failed" }
}

$versionScript = Join-Path $repoRoot "build\set-exe-version.ps1"
if (Test-Path -LiteralPath $versionScript) {
    Write-Step "Embedding FileVersion resources"
    powershell -NoProfile -ExecutionPolicy Bypass -File $versionScript -AllBin
    if ($LASTEXITCODE -ne 0) { throw "set-exe-version.ps1 failed" }
}

Write-Step "Done"
Get-ChildItem -LiteralPath $OutputDir -Force | Select-Object Name, Length, Mode | Format-Table -AutoSize
