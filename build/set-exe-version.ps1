#Requires -Version 5.1
<#
.SYNOPSIS
  Embed Windows VERSIONINFO into a PE .exe while preserving any overlay
  after the PE image (required for PyInstaller onefile).

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File build\set-exe-version.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File build\set-exe-version.ps1 `
    -ExePath .\build\bin\markitdown.exe -FileVersion 0.1.10.0 -ProductName markitdown
#>
[CmdletBinding()]
param(
    [string]$ExePath = "",
    [string]$FileVersion = "",
    [string]$ProductVersion = "",
    [string]$ProductName = "",
    [string]$FileDescription = "",
    [string]$CompanyName = "",
    [string]$OriginalFilename = "",
    [string]$LegalCopyright = "",
    [string]$Comments = "",
    [switch]$AllBin
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot

Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public static class PeVersionWriter
{
    private const uint RT_VERSION = 16;
    private const ushort IMAGE_DOS_SIGNATURE = 0x5A4D;
    private const uint IMAGE_NT_SIGNATURE = 0x00004550;

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr BeginUpdateResource(string pFileName, bool bDeleteExistingResources);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool UpdateResource(
        IntPtr hUpdate, IntPtr lpType, IntPtr lpName, ushort wLanguage, byte[] lpData, uint cbData);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool EndUpdateResource(IntPtr hUpdate, bool fDiscard);

    [StructLayout(LayoutKind.Sequential)]
    private struct IMAGE_DOS_HEADER
    {
        public ushort e_magic;
        public ushort e_cblp, e_cp, e_crlc, e_cparhdr, e_minalloc, e_maxalloc, e_ss, e_sp, e_csum, e_ip, e_cs, e_lfarlc, e_ovno;
        public ushort e_res0, e_res1, e_res2, e_res3;
        public ushort e_oemid, e_oeminfo;
        public ushort e_res2_0, e_res2_1, e_res2_2, e_res2_3, e_res2_4, e_res2_5, e_res2_6, e_res2_7, e_res2_8, e_res2_9;
        public int e_lfanew;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IMAGE_FILE_HEADER
    {
        public ushort Machine;
        public ushort NumberOfSections;
        public uint TimeDateStamp;
        public uint PointerToSymbolTable;
        public uint NumberOfSymbols;
        public ushort SizeOfOptionalHeader;
        public ushort Characteristics;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IMAGE_SECTION_HEADER
    {
        public ulong Name;
        public uint VirtualSize;
        public uint VirtualAddress;
        public uint SizeOfRawData;
        public uint PointerToRawData;
        public uint PointerToRelocations;
        public uint PointerToLinenumbers;
        public ushort NumberOfRelocations;
        public ushort NumberOfLinenumbers;
        public uint Characteristics;
    }

    private static T ReadStruct<T>(byte[] data, int offset) where T : struct
    {
        int size = Marshal.SizeOf(typeof(T));
        IntPtr ptr = Marshal.AllocHGlobal(size);
        try
        {
            Marshal.Copy(data, offset, ptr, size);
            return (T)Marshal.PtrToStructure(ptr, typeof(T));
        }
        finally
        {
            Marshal.FreeHGlobal(ptr);
        }
    }

    public static long GetPeEndOffset(string path)
    {
        byte[] header = File.ReadAllBytes(path);
        if (header.Length < 64) throw new InvalidDataException("File too small");

        var dos = ReadStruct<IMAGE_DOS_HEADER>(header, 0);
        if (dos.e_magic != IMAGE_DOS_SIGNATURE)
            throw new InvalidDataException("Not a PE file");

        int nt = dos.e_lfanew;
        if (BitConverter.ToUInt32(header, nt) != IMAGE_NT_SIGNATURE)
            throw new InvalidDataException("Missing PE signature");

        var fileHeader = ReadStruct<IMAGE_FILE_HEADER>(header, nt + 4);
        int opt = nt + 4 + Marshal.SizeOf(typeof(IMAGE_FILE_HEADER));
        int sec = opt + fileHeader.SizeOfOptionalHeader;

        long peEnd = 0;
        for (int i = 0; i < fileHeader.NumberOfSections; i++)
        {
            var s = ReadStruct<IMAGE_SECTION_HEADER>(header, sec + i * Marshal.SizeOf(typeof(IMAGE_SECTION_HEADER)));
            long end = (long)s.PointerToRawData + s.SizeOfRawData;
            if (end > peEnd) peEnd = end;
        }
        if (peEnd <= 0) throw new InvalidDataException("Could not determine PE end");
        return peEnd;
    }

    private static void PadDword(MemoryStream ms)
    {
        while ((ms.Position & 3) != 0) ms.WriteByte(0);
    }

    private static void WriteUnicodeZ(MemoryStream ms, string s)
    {
        byte[] bytes = Encoding.Unicode.GetBytes(s + "\0");
        ms.Write(bytes, 0, bytes.Length);
    }

    private static ushort[] ParseVersion(string version)
    {
        // Accept "3.14", "0.1.10", "0.1.10.0"
        string[] parts = (version ?? "0.0.0.0").Split(new[] { '.' }, StringSplitOptions.RemoveEmptyEntries);
        ushort[] v = new ushort[4];
        for (int i = 0; i < 4; i++)
            v[i] = (ushort)((i < parts.Length) ? ushort.Parse(parts[i]) : 0);
        return v;
    }

    private static byte[] BuildStringTable(string langCharset, Dictionary<string, string> values)
    {
        using (var body = new MemoryStream())
        {
            foreach (var kv in values)
            {
                if (string.IsNullOrEmpty(kv.Key) || kv.Value == null) continue;
                using (var entry = new MemoryStream())
                {
                    // placeholder length fields
                    entry.Write(BitConverter.GetBytes((ushort)0), 0, 2); // wLength
                    entry.Write(BitConverter.GetBytes((ushort)(kv.Value.Length + 1)), 0, 2); // wValueLength in WORDS
                    entry.Write(BitConverter.GetBytes((ushort)1), 0, 2); // text
                    WriteUnicodeZ(entry, kv.Key);
                    PadDword(entry);
                    WriteUnicodeZ(entry, kv.Value);
                    PadDword(entry);

                    byte[] raw = entry.ToArray();
                    BitConverter.GetBytes((ushort)raw.Length).CopyTo(raw, 0);
                    body.Write(raw, 0, raw.Length);
                }
            }

            using (var ms = new MemoryStream())
            {
                ms.Write(BitConverter.GetBytes((ushort)0), 0, 2);
                ms.Write(BitConverter.GetBytes((ushort)0), 0, 2);
                ms.Write(BitConverter.GetBytes((ushort)1), 0, 2);
                WriteUnicodeZ(ms, langCharset);
                PadDword(ms);
                byte[] children = body.ToArray();
                ms.Write(children, 0, children.Length);
                byte[] raw = ms.ToArray();
                BitConverter.GetBytes((ushort)raw.Length).CopyTo(raw, 0);
                return raw;
            }
        }
    }

    private static byte[] BuildStringFileInfo(Dictionary<string, string> values)
    {
        byte[] table = BuildStringTable("040904B0", values); // English (US), Unicode
        using (var ms = new MemoryStream())
        {
            ms.Write(BitConverter.GetBytes((ushort)0), 0, 2);
            ms.Write(BitConverter.GetBytes((ushort)0), 0, 2);
            ms.Write(BitConverter.GetBytes((ushort)1), 0, 2);
            WriteUnicodeZ(ms, "StringFileInfo");
            PadDword(ms);
            ms.Write(table, 0, table.Length);
            byte[] raw = ms.ToArray();
            BitConverter.GetBytes((ushort)raw.Length).CopyTo(raw, 0);
            return raw;
        }
    }

    private static byte[] BuildVarFileInfo()
    {
        // Translation: lang 0x0409, codepage 1200 (0x04B0)
        using (var translation = new MemoryStream())
        {
            translation.Write(BitConverter.GetBytes((ushort)0), 0, 2); // wLength
            translation.Write(BitConverter.GetBytes((ushort)4), 0, 2); // wValueLength (bytes)
            translation.Write(BitConverter.GetBytes((ushort)0), 0, 2); // binary
            WriteUnicodeZ(translation, "Translation");
            PadDword(translation);
            translation.Write(BitConverter.GetBytes((ushort)0x0409), 0, 2);
            translation.Write(BitConverter.GetBytes((ushort)0x04B0), 0, 2);
            byte[] tr = translation.ToArray();
            BitConverter.GetBytes((ushort)tr.Length).CopyTo(tr, 0);

            using (var ms = new MemoryStream())
            {
                ms.Write(BitConverter.GetBytes((ushort)0), 0, 2);
                ms.Write(BitConverter.GetBytes((ushort)0), 0, 2);
                ms.Write(BitConverter.GetBytes((ushort)1), 0, 2);
                WriteUnicodeZ(ms, "VarFileInfo");
                PadDword(ms);
                ms.Write(tr, 0, tr.Length);
                byte[] raw = ms.ToArray();
                BitConverter.GetBytes((ushort)raw.Length).CopyTo(raw, 0);
                return raw;
            }
        }
    }

    public static byte[] BuildVersionInfo(
        string fileVersion,
        string productVersion,
        Dictionary<string, string> strings)
    {
        ushort[] fv = ParseVersion(fileVersion);
        ushort[] pv = ParseVersion(productVersion);

        using (var fixedInfo = new MemoryStream())
        {
            fixedInfo.Write(BitConverter.GetBytes(0xFEEF04BDu), 0, 4); // signature
            fixedInfo.Write(BitConverter.GetBytes(0x00010000u), 0, 4); // struct version
            fixedInfo.Write(BitConverter.GetBytes(((uint)fv[0] << 16) | fv[1]), 0, 4);
            fixedInfo.Write(BitConverter.GetBytes(((uint)fv[2] << 16) | fv[3]), 0, 4);
            fixedInfo.Write(BitConverter.GetBytes(((uint)pv[0] << 16) | pv[1]), 0, 4);
            fixedInfo.Write(BitConverter.GetBytes(((uint)pv[2] << 16) | pv[3]), 0, 4);
            fixedInfo.Write(BitConverter.GetBytes(0x0000003Fu), 0, 4); // fileflagsmask
            fixedInfo.Write(BitConverter.GetBytes(0u), 0, 4);          // fileflags
            fixedInfo.Write(BitConverter.GetBytes(0x00000004u), 0, 4); // VOS__WINDOWS32
            fixedInfo.Write(BitConverter.GetBytes(0x00000001u), 0, 4); // VFT_APP
            fixedInfo.Write(BitConverter.GetBytes(0u), 0, 4);          // subtype
            fixedInfo.Write(BitConverter.GetBytes(0u), 0, 4);          // dateMS
            fixedInfo.Write(BitConverter.GetBytes(0u), 0, 4);          // dateLS
            byte[] ffi = fixedInfo.ToArray();

            byte[] stringFileInfo = BuildStringFileInfo(strings);
            byte[] varFileInfo = BuildVarFileInfo();

            using (var ms = new MemoryStream())
            {
                ms.Write(BitConverter.GetBytes((ushort)0), 0, 2); // wLength
                ms.Write(BitConverter.GetBytes((ushort)ffi.Length), 0, 2); // wValueLength
                ms.Write(BitConverter.GetBytes((ushort)0), 0, 2); // binary
                WriteUnicodeZ(ms, "VS_VERSION_INFO");
                PadDword(ms);
                ms.Write(ffi, 0, ffi.Length);
                PadDword(ms);
                ms.Write(stringFileInfo, 0, stringFileInfo.Length);
                ms.Write(varFileInfo, 0, varFileInfo.Length);

                byte[] raw = ms.ToArray();
                BitConverter.GetBytes((ushort)raw.Length).CopyTo(raw, 0);
                return raw;
            }
        }
    }

    public static void SetVersion(
        string path,
        string fileVersion,
        string productVersion,
        Dictionary<string, string> strings)
    {
        long peEnd = GetPeEndOffset(path);
        long fileLen = new FileInfo(path).Length;
        byte[] overlay = null;
        if (fileLen > peEnd)
        {
            overlay = new byte[fileLen - peEnd];
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                fs.Seek(peEnd, SeekOrigin.Begin);
                int offset = 0;
                while (offset < overlay.Length)
                {
                    int n = fs.Read(overlay, offset, overlay.Length - offset);
                    if (n <= 0) throw new EndOfStreamException("Failed reading overlay");
                    offset += n;
                }
            }
        }

        byte[] versionBlob = BuildVersionInfo(fileVersion, productVersion, strings);

        IntPtr update = BeginUpdateResource(path, false);
        if (update == IntPtr.Zero)
            throw new Win32Exception(Marshal.GetLastWin32Error(), "BeginUpdateResource failed");

        try
        {
            // Name = 1, Language = 0x0409
            if (!UpdateResource(update, (IntPtr)RT_VERSION, (IntPtr)1, 0x0409, versionBlob, (uint)versionBlob.Length))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "UpdateResource(RT_VERSION) failed");
            if (!EndUpdateResource(update, false))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "EndUpdateResource failed");
            update = IntPtr.Zero;
        }
        catch
        {
            if (update != IntPtr.Zero)
                EndUpdateResource(update, true);
            throw;
        }

        if (overlay != null && overlay.Length > 0)
        {
            using (var fs = new FileStream(path, FileMode.Append, FileAccess.Write, FileShare.None))
                fs.Write(overlay, 0, overlay.Length);
        }
    }
}
"@

function Set-OneExeVersion {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$FileVersion,
        [string]$ProductVersion = "",
        [string]$ProductName = "",
        [string]$FileDescription = "",
        [string]$CompanyName = "",
        [string]$OriginalFilename = "",
        [string]$LegalCopyright = "",
        [string]$Comments = ""
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "File not found: $Path"
    }

    if ([string]::IsNullOrWhiteSpace($ProductVersion)) { $ProductVersion = $FileVersion }
    if ([string]::IsNullOrWhiteSpace($OriginalFilename)) { $OriginalFilename = Split-Path -Leaf $Path }
    if ([string]::IsNullOrWhiteSpace($ProductName)) { $ProductName = [IO.Path]::GetFileNameWithoutExtension($Path) }
    if ([string]::IsNullOrWhiteSpace($FileDescription)) { $FileDescription = $ProductName }

    $backup = "$Path.bak-version"
    Copy-Item -LiteralPath $Path -Destination $backup -Force
    Write-Host "==> $Path"
    Write-Host "    FileVersion=$FileVersion ProductVersion=$ProductVersion"

    $strings = New-Object 'System.Collections.Generic.Dictionary[string,string]'
    $strings["CompanyName"] = $CompanyName
    $strings["FileDescription"] = $FileDescription
    $strings["FileVersion"] = $FileVersion
    $strings["InternalName"] = [IO.Path]::GetFileNameWithoutExtension($Path)
    $strings["LegalCopyright"] = $LegalCopyright
    $strings["OriginalFilename"] = $OriginalFilename
    $strings["ProductName"] = $ProductName
    $strings["ProductVersion"] = $ProductVersion
    if (-not [string]::IsNullOrWhiteSpace($Comments)) {
        $strings["Comments"] = $Comments
    }

    try {
        [PeVersionWriter]::SetVersion($Path, $FileVersion, $ProductVersion, $strings)
    }
    catch {
        Write-Host "    Failed, restoring backup" -ForegroundColor Yellow
        Copy-Item -LiteralPath $backup -Destination $Path -Force
        throw
    }

    $info = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    Write-Host "    OK FileVersion=$($info.FileVersion) ProductVersion=$($info.ProductVersion)"
}

if ($AllBin -or [string]::IsNullOrWhiteSpace($ExePath)) {
    $markitdown = Join-Path $repoRoot "build\bin\markitdown.exe"
    $pandoc = Join-Path $repoRoot "build\bin\pandoc.exe"

    $mdVer = "0.1.10.0"
    try {
        if (Test-Path -LiteralPath $markitdown) {
            $raw = & $markitdown --version 2>&1 | Out-String
            if ($raw -match '(\d+\.\d+\.\d+)') { $mdVer = "$($Matches[1]).0" }
        }
    } catch { }

    $pdVer = "3.14.0.0"
    try {
        if (Test-Path -LiteralPath $pandoc) {
            $raw = & $pandoc --version 2>&1 | Select-Object -First 1 | Out-String
            if ($raw -match 'pandoc\s+(\d+)\.(\d+)(?:\.(\d+))?') {
                $a = $Matches[1]; $b = $Matches[2]; $c = if ($Matches[3]) { $Matches[3] } else { "0" }
                $pdVer = "$a.$b.$c.0"
            }
        }
    } catch { }

    $year = (Get-Date).Year
    if (Test-Path -LiteralPath $markitdown) {
        Set-OneExeVersion -Path $markitdown `
            -FileVersion $mdVer `
            -ProductVersion $mdVer `
            -ProductName "markitdown" `
            -FileDescription "MarkItDown CLI (PyInstaller build for QuickLook.Plugin.Markitdown)" `
            -CompanyName "Microsoft" `
            -OriginalFilename "markitdown.exe" `
            -LegalCopyright "Copyright (c) MarkItDown contributors" `
            -Comments "Bundled by QuickLook.Plugin.Markitdown; source package markitdown on PyPI"
    }

    if (Test-Path -LiteralPath $pandoc) {
        Set-OneExeVersion -Path $pandoc `
            -FileVersion $pdVer `
            -ProductVersion $pdVer `
            -ProductName "pandoc" `
            -FileDescription "Pandoc document converter" `
            -CompanyName "John MacFarlane" `
            -OriginalFilename "pandoc.exe" `
            -LegalCopyright "Copyright (C) John MacFarlane" `
            -Comments "Bundled by QuickLook.Plugin.Markitdown; upstream pandoc Windows release"
    }
}
else {
    if ([string]::IsNullOrWhiteSpace($FileVersion)) {
        throw "When -ExePath is set, -FileVersion is required"
    }
    Set-OneExeVersion -Path $ExePath `
        -FileVersion $FileVersion `
        -ProductVersion $(if ($ProductVersion) { $ProductVersion } else { $FileVersion }) `
        -ProductName $ProductName `
        -FileDescription $FileDescription `
        -CompanyName $CompanyName `
        -OriginalFilename $OriginalFilename `
        -LegalCopyright $LegalCopyright `
        -Comments $Comments
}

Write-Host "==> Done"
