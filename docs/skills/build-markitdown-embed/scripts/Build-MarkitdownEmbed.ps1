#Requires -Version 5.1
<#
.SYNOPSIS
  Rebuild the portable MarkItDown Python embed runtime under build/bin.

.DESCRIPTION
  Downloads CPython Windows embeddable amd64, enables site-packages + pip,
  installs markitdown[all], and writes:
    build/bin/markitdown-v<md>-python-<py>-embed-amd64
#>
[CmdletBinding()]
param(
    [string]$PythonVersion = "3.14.4",
    [string]$MarkitdownVersion = "0.1.5",
    [string]$OutputDir = "",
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
    $folderName = "markitdown-v$MarkitdownVersion-python-$PythonVersion-embed-amd64"
    $OutputDir = Join-Path $repoRoot "build\bin\$folderName"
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
    if (-not $Force) {
        throw "Output directory already exists: $OutputDir`nRe-run with -Force to replace it."
    }
    Write-Step "Removing existing output (-Force)"
    Remove-Item -LiteralPath $OutputDir -Recurse -Force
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

    # markitdown[all]==0.1.5 pins youtube-transcript-api~=1.0.0, but 1.0.x wheels
    # do not support Python 3.14. Install core + extras with a 3.14-compatible pin.
    Write-Step "Installing markitdown==$MarkitdownVersion (core)"
    & $pythonExe -m pip install --no-warn-script-location "markitdown==$MarkitdownVersion"
    if ($LASTEXITCODE -ne 0) { throw "pip install markitdown failed with exit code $LASTEXITCODE" }

    Write-Step "Installing markitdown [all] extras (Python 3.14 compatible pins)"
    $extras = @(
        "azure-ai-documentintelligence",
        "azure-identity",
        "lxml",
        "mammoth~=1.11.0",
        "olefile",
        "openpyxl",
        "pandas",
        "pdfminer-six>=20251230",
        "pdfplumber>=0.11.9",
        "pydub",
        "python-pptx",
        "speechrecognition",
        "xlrd",
        "youtube-transcript-api>=1.2.3"
    )
    & $pythonExe -m pip install --no-warn-script-location @extras
    if ($LASTEXITCODE -ne 0) { throw "pip install markitdown extras failed with exit code $LASTEXITCODE" }

    $cleanupScript = Join-Path $repoRoot "build\remove_pycache.py"
    if (Test-Path -LiteralPath $cleanupScript) {
        Write-Step "Removing __pycache__ via build/remove_pycache.py"
        & $pythonExe $cleanupScript
    } else {
        Write-Step "Removing __pycache__ directories"
        Get-ChildItem -LiteralPath $OutputDir -Directory -Recurse -Filter "__pycache__" -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }

    Write-Step "Smoke test: import markitdown + CLI presence"
    $versionOut = & $pythonExe -c "from importlib.metadata import version; print(version('markitdown'))"
    if ($LASTEXITCODE -ne 0) { throw "markitdown import/version check failed" }
    $versionOut = "$versionOut".Trim()
    if ($versionOut -ne $MarkitdownVersion) {
        throw "Installed markitdown version is '$versionOut', expected '$MarkitdownVersion'"
    }
    $markitdownExe = Join-Path $OutputDir "Scripts\markitdown.exe"
    if (-not (Test-Path -LiteralPath $markitdownExe)) {
        throw "Missing CLI: $markitdownExe"
    }

    Write-Host ""
    Write-Host "OK: embed runtime ready" -ForegroundColor Green
    Write-Host "  Dir:  $OutputDir"
    Write-Host "  Py:   $pythonExe"
    Write-Host "  CLI:  $markitdownExe"
    Write-Host "  Ver:  $versionOut"
}
finally {
    if (Test-Path -LiteralPath $workRoot) {
        Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
