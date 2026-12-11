#Requires -Version 5.1
<#
.SYNOPSIS
  Remove ICON / GROUP_ICON resources from a PE .exe while preserving any
  overlay appended after the PE image (required for PyInstaller onefile).

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File build\strip-exe-icon.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File build\strip-exe-icon.ps1 -ExePath .\build\bin\markitdown.exe
#>
[CmdletBinding()]
param(
    [string]$ExePath = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($ExePath)) {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $ExePath = Join-Path $repoRoot "build\bin\markitdown.exe"
}

$ExePath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ExePath)
if (-not (Test-Path -LiteralPath $ExePath)) {
    throw "File not found: $ExePath"
}

$backupPath = "$ExePath.bak"
Copy-Item -LiteralPath $ExePath -Destination $backupPath -Force
Write-Host "==> Backup: $backupPath"

Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;

public static class PeIconStripperOverlaySafe
{
    private const ushort IMAGE_DOS_SIGNATURE = 0x5A4D;
    private const uint IMAGE_NT_SIGNATURE = 0x00004550;
    private const uint RT_ICON = 3;
    private const uint RT_GROUP_ICON = 14;
    private const uint LOAD_LIBRARY_AS_DATAFILE = 0x00000002;

    private delegate bool EnumResNameProc(IntPtr hModule, IntPtr lpszType, IntPtr lpszName, IntPtr lParam);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr LoadLibraryEx(string lpFileName, IntPtr hFile, uint dwFlags);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool FreeLibrary(IntPtr hModule);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool EnumResourceNames(IntPtr hModule, IntPtr lpszType, EnumResNameProc lpEnumFunc, IntPtr lParam);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr BeginUpdateResource(string pFileName, bool bDeleteExistingResources);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool UpdateResource(
        IntPtr hUpdate, IntPtr lpType, IntPtr lpName, ushort wLanguage, IntPtr lpData, uint cbData);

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

    // End of PE image on disk = max(PointerToRawData + SizeOfRawData) across sections.
    public static long GetPeEndOffset(string path)
    {
        byte[] header = new byte[4096];
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        {
            int read = fs.Read(header, 0, header.Length);
            if (read < 64) throw new InvalidDataException("File too small");
        }

        var dos = ReadStruct<IMAGE_DOS_HEADER>(header, 0);
        if (dos.e_magic != IMAGE_DOS_SIGNATURE)
            throw new InvalidDataException("Not a PE file");

        int nt = dos.e_lfanew;
        if (BitConverter.ToUInt32(header, nt) != IMAGE_NT_SIGNATURE)
            throw new InvalidDataException("Missing PE signature");

        var fileHeader = ReadStruct<IMAGE_FILE_HEADER>(header, nt + 4);
        int opt = nt + 4 + Marshal.SizeOf(typeof(IMAGE_FILE_HEADER));
        int sec = opt + fileHeader.SizeOfOptionalHeader;

        // Ensure we have section headers; re-read more if needed.
        int need = sec + fileHeader.NumberOfSections * Marshal.SizeOf(typeof(IMAGE_SECTION_HEADER));
        if (need > header.Length)
        {
            header = File.ReadAllBytes(path);
            if (header.Length < need) throw new InvalidDataException("Truncated PE headers");
        }

        long peEnd = 0;
        for (int i = 0; i < fileHeader.NumberOfSections; i++)
        {
            var s = ReadStruct<IMAGE_SECTION_HEADER>(header, sec + i * Marshal.SizeOf(typeof(IMAGE_SECTION_HEADER)));
            long end = (long)s.PointerToRawData + s.SizeOfRawData;
            if (end > peEnd) peEnd = end;
        }

        // Optional header SizeOfHeaders covers headers before first section.
        if (peEnd <= 0)
            throw new InvalidDataException("Could not determine PE end");

        return peEnd;
    }

    private static void CollectNames(IntPtr hModule, uint type, List<IntPtr> names)
    {
        EnumResourceNames(
            hModule,
            (IntPtr)type,
            (mod, lpszType, lpszName, lParam) =>
            {
                names.Add(lpszName);
                return true;
            },
            IntPtr.Zero);
    }

    private static void DeleteAll(IntPtr hUpdate, uint type, List<IntPtr> names)
    {
        foreach (var name in names)
        {
            if (!UpdateResource(hUpdate, (IntPtr)type, name, 0, IntPtr.Zero, 0))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "UpdateResource delete failed for type " + type);
        }
    }

    public static int Strip(string path)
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

        IntPtr module = LoadLibraryEx(path, IntPtr.Zero, LOAD_LIBRARY_AS_DATAFILE);
        if (module == IntPtr.Zero)
            throw new Win32Exception(Marshal.GetLastWin32Error(), "LoadLibraryEx failed");

        var iconNames = new List<IntPtr>();
        var groupNames = new List<IntPtr>();
        try
        {
            CollectNames(module, RT_ICON, iconNames);
            CollectNames(module, RT_GROUP_ICON, groupNames);
        }
        finally
        {
            FreeLibrary(module);
        }

        if (iconNames.Count == 0 && groupNames.Count == 0)
            return 0;

        IntPtr update = BeginUpdateResource(path, false);
        if (update == IntPtr.Zero)
            throw new Win32Exception(Marshal.GetLastWin32Error(), "BeginUpdateResource failed");

        try
        {
            DeleteAll(update, RT_ICON, iconNames);
            DeleteAll(update, RT_GROUP_ICON, groupNames);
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
            {
                fs.Write(overlay, 0, overlay.Length);
            }
        }

        return iconNames.Count + groupNames.Count;
    }
}
"@

try {
    $removed = [PeIconStripperOverlaySafe]::Strip($ExePath)
    if ($removed -eq 0) {
        Write-Host "==> No ICON/ICONGROUP resources found (already clean)"
    }
    else {
        Write-Host "==> Removed $removed icon resource(s); overlay preserved"
    }

    # Quick smoke check for PyInstaller payload marker when present.
    $bytes = [System.IO.File]::ReadAllBytes($ExePath)
    $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
    if ($ascii.Contains("MEI\x0c\x0b\x0a\x0b") -or $ascii.Contains("PyInstaller") -or $bytes.Length -gt 1MB) {
        Write-Host "==> File size after strip: $($bytes.Length) bytes"
    }

    Write-Host "==> Done: $ExePath"
}
catch {
    Write-Host "==> Failed, restoring backup" -ForegroundColor Yellow
    Copy-Item -LiteralPath $backupPath -Destination $ExePath -Force
    throw
}
