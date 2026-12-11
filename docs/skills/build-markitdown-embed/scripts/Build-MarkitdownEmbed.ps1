#Requires -Version 5.1
<#
.SYNOPSIS
  Rebuild the portable MarkItDown Python embed runtime under build/bin.

.DESCRIPTION
  Downloads CPython Windows embeddable amd64, enables site-packages + pip,
  installs markitdown[all], and writes directly into:
    build/bin
  If a pandoc-*.zip archive is present in the output directory (or specified
  via -PandocZip), extracts only pandoc.exe into Scripts\pandoc.exe.
#>
[CmdletBinding()]
param(
    [string]$PythonVersion = "3.14.4",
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

function Assert-Sha256([string]$Path, [string]$Expected) {
    if ([string]::IsNullOrWhiteSpace($Expected)) { return }
    $actual = (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
    if ($actual -ne $Expected.ToLowerInvariant()) {
        throw "SHA256 mismatch for $Path`nExpected: $Expected`nActual:   $actual"
    }
}

# docs/skills/build-markitdown-embed/scripts -> repo root
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..\..")).Path
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $repoRoot "build\bin"
}

$embedZipUrl = "https://www.python.org/ftp/python/$PythonVersion/python-$PythonVersion-embed-amd64.zip"
$getPipUrl = "https://bootstrap.pypa.io/get-pip.py"

# Known good hash for python-3.14.4-embed-amd64.zip (python.org release page)
$knownHashes = @{
    "3.14.4" = "cda80a9b1e75c0f1b4f9872ca1b417f0d19bce32facc811aea9180e70fad5fb9"
}

$majorMinor = ($PythonVersion -split '\.')[0..1] -join ''
$pthFileName = "python$majorMinor._pth"  # e.g. python314._pth

Write-Step "Repo root: $repoRoot"
Write-Step "Output:    $OutputDir"
Write-Step "Python:    $PythonVersion embed-amd64"
Write-Step "Package:   markitdown[all]==$MarkitdownVersion"

if (Test-Path -LiteralPath $OutputDir) {
    $existingItems = @(Get-ChildItem -LiteralPath $OutputDir -Force | Where-Object { $_.Name -notlike "pandoc-*.zip" })
    if ($existingItems.Count -gt 0) {
        if (-not $Force) {
            throw "Output directory already contains runtime files: $OutputDir`nRe-run with -Force to replace them."
        }
        Write-Step "Removing existing runtime files under output (-Force, preserving pandoc-*.zip)"
        foreach ($item in $existingItems) {
            Remove-Item -LiteralPath $item.FullName -Recurse -Force
        }
    }
}

$workRoot = Join-Path $env:TEMP ("markitdown-embed-build-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $workRoot | Out-Null
$embedZip = Join-Path $workRoot "python-embed.zip"
$getPip = Join-Path $workRoot "get-pip.py"

try {
    Write-Step "Downloading embed zip"
    Invoke-WebRequest -Uri $embedZipUrl -OutFile $embedZip -UseBasicParsing
    if ($knownHashes.ContainsKey($PythonVersion)) {
        Assert-Sha256 -Path $embedZip -Expected $knownHashes[$PythonVersion]
        Write-Step "Embed zip SHA256 OK"
    }

    Write-Step "Extracting embed runtime"
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    Expand-Archive -LiteralPath $embedZip -DestinationPath $OutputDir -Force

    $pthPath = Join-Path $OutputDir $pthFileName
    if (-not (Test-Path -LiteralPath $pthPath)) {
        throw "Missing $pthFileName under $OutputDir"
    }

    Write-Step "Enabling site-packages in $pthFileName"
    $pthLines = @(
        "python$majorMinor.zip"
        "."
        "Lib\site-packages"
        "import site"
    )
    Set-Content -LiteralPath $pthPath -Value ($pthLines -join "`r`n") -Encoding ASCII

    $pythonExe = Join-Path $OutputDir "python.exe"
    if (-not (Test-Path -LiteralPath $pythonExe)) {
        throw "python.exe not found after extract"
    }

    Write-Step "Downloading get-pip.py"
    Invoke-WebRequest -Uri $getPipUrl -OutFile $getPip -UseBasicParsing
    Copy-Item -LiteralPath $getPip -Destination (Join-Path $OutputDir "get-pip.py") -Force

    Write-Step "Installing pip into embed runtime"
    & $pythonExe (Join-Path $OutputDir "get-pip.py") --no-warn-script-location
    if ($LASTEXITCODE -ne 0) { throw "get-pip.py failed with exit code $LASTEXITCODE" }

    Write-Step "Installing markitdown[all]==$MarkitdownVersion"
    & $pythonExe -m pip install --no-warn-script-location "markitdown[all]==$MarkitdownVersion"
    if ($LASTEXITCODE -ne 0) { throw "pip install markitdown[all] failed with exit code $LASTEXITCODE" }

    Write-Step "Making Scripts launchers portable (relative shebang)"
    $scriptsDir = Join-Path $OutputDir "Scripts"
    & $pythonExe -B -c "
import glob, os, sys
scripts_dir, python_exe = sys.argv[1], sys.argv[2]
old_shebang = ('#!' + python_exe).encode('utf-8')
for p in glob.glob(os.path.join(scripts_dir, '*')):
    if not os.path.isfile(p):
        continue
    data = open(p, 'rb').read()
    if old_shebang not in data:
        continue
    if p.lower().endswith('.exe'):
        open(p, 'wb').write(data.replace(old_shebang, b'#!<launcher_dir>\\..\\python.exe'))
    elif p.lower().endswith('.py'):
        open(p, 'wb').write(data.replace(old_shebang, b'#!..\\python.exe'))
" $scriptsDir $pythonExe
    if ($LASTEXITCODE -ne 0) { throw "Failed to patch Scripts shebangs" }

    $resolvedPandocZip = $PandocZip
    if ([string]::IsNullOrWhiteSpace($resolvedPandocZip)) {
        $candidate = Get-ChildItem -LiteralPath $OutputDir -Filter "pandoc-*.zip" -File -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            Select-Object -First 1
        if ($candidate) {
            $resolvedPandocZip = $candidate.FullName
        }
    }
    $pandocExe = $null
    if (-not [string]::IsNullOrWhiteSpace($resolvedPandocZip)) {
        if (-not (Test-Path -LiteralPath $resolvedPandocZip)) {
            throw "Pandoc archive not found: $resolvedPandocZip"
        }
        Write-Step "Extracting pandoc.exe from $(Split-Path -Leaf $resolvedPandocZip) into Scripts"
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $pandocDest = Join-Path $scriptsDir "pandoc.exe"
        $zip = [System.IO.Compression.ZipFile]::OpenRead($resolvedPandocZip)
        try {
            $entry = $zip.Entries | Where-Object { $_.Name -ieq "pandoc.exe" } | Select-Object -First 1
            if (-not $entry) {
                throw "pandoc.exe not found inside $resolvedPandocZip"
            }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $pandocDest, $true)
        } finally {
            $zip.Dispose()
        }
        $pandocExe = $pandocDest
    }

    $cleanupScript = Join-Path $repoRoot "build\remove_pycache.py"
    if (Test-Path -LiteralPath $cleanupScript) {
        Write-Step "Removing __pycache__ via build/remove_pycache.py"
        & $pythonExe -B $cleanupScript
    } else {
        Write-Step "Removing __pycache__ directories"
        Get-ChildItem -LiteralPath $OutputDir -Directory -Recurse -Filter "__pycache__" -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }

    Write-Step "Smoke test: import markitdown + CLI presence"
    $versionOut = & $pythonExe -B -c "from importlib.metadata import version; print(version('markitdown'))"
    if ($LASTEXITCODE -ne 0) { throw "markitdown import/version check failed" }
    $versionOut = "$versionOut".Trim()
    if ($versionOut -ne $MarkitdownVersion) {
        throw "Installed markitdown version is '$versionOut', expected '$MarkitdownVersion'"
    }
    $markitdownExe = Join-Path $scriptsDir "markitdown.exe"
    if (-not (Test-Path -LiteralPath $markitdownExe)) {
        throw "Missing CLI: $markitdownExe"
    }

    Write-Host ""
    Write-Host "OK: embed runtime ready" -ForegroundColor Green
    Write-Host "  Dir:  $OutputDir"
    Write-Host "  Py:   $pythonExe"
    Write-Host "  CLI:  $markitdownExe"
    if ($pandocExe) {
        Write-Host "  Pndc: $pandocExe"
    }
    Write-Host "  Ver:  $versionOut"
}
finally {
    if (Test-Path -LiteralPath $workRoot) {
        Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
