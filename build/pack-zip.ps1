Remove-Item ..\QuickLook.Plugin.Markitdown.qlplugin -ErrorAction SilentlyContinue

$files = Get-ChildItem -Path ..\bin\Release\ -Exclude *.pdb,*.xml
Compress-Archive $files ..\QuickLook.Plugin.Markitdown.zip
Move-Item ..\QuickLook.Plugin.Markitdown.zip ..\QuickLook.Plugin.Markitdown.qlplugin
