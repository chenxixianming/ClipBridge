Unicode true
!include "MUI2.nsh"
!define VERSION "0.2.0"
Name "ClipBridge"
OutFile "..\dist\ClipBridge-${VERSION}-windows-x64-setup.exe"
InstallDir "$LOCALAPPDATA\Programs\ClipBridge"
InstallDirRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClipBridge" "InstallLocation"
RequestExecutionLevel user
SetCompressor /SOLID lzma
!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"

Function .onVerifyInstDir
  IfFileExists "$INSTDIR\clipbridge.install-marker" done
  IfFileExists "$INSTDIR\*.*" 0 done
  Abort
  done:
FunctionEnd

Section "ClipBridge"
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  File /r "..\client\build\windows\x64\runner\Release\*"
  File /oname=clipbridge-server.exe "..\dist\clipbridge-server-lan-windows-x64.exe"
  File "..\scripts\start-lan-server.ps1"
  File "..\docs\USER_GUIDE.md"
  File "..\docs\RELEASE_NOTES.md"
  FileOpen $0 "$INSTDIR\clipbridge.install-marker" w
  FileWrite $0 "ClipBridge ${VERSION}"
  FileClose $0
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\ClipBridge"
  CreateShortcut "$SMPROGRAMS\ClipBridge\ClipBridge.lnk" "$INSTDIR\clipbridge.exe"
  CreateShortcut "$SMPROGRAMS\ClipBridge\Start LAN Server.lnk" "$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" '-NoProfile -ExecutionPolicy Bypass -File "$INSTDIR\start-lan-server.ps1"'
  CreateShortcut "$SMPROGRAMS\ClipBridge\User Guide.lnk" "$INSTDIR\USER_GUIDE.md"
  CreateShortcut "$SMPROGRAMS\ClipBridge\Uninstall.lnk" "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClipBridge" "DisplayName" "ClipBridge"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClipBridge" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClipBridge" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClipBridge" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClipBridge" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClipBridge" "NoRepair" 1
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Delete "$INSTDIR\clipbridge.exe"
  Delete "$INSTDIR\clipbridge-server.exe"
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\start-lan-server.ps1"
  Delete "$INSTDIR\USER_GUIDE.md"
  Delete "$INSTDIR\RELEASE_NOTES.md"
  Delete "$INSTDIR\clipbridge.install-marker"
  RMDir /r "$INSTDIR\data"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\ClipBridge\ClipBridge.lnk"
  Delete "$SMPROGRAMS\ClipBridge\Start LAN Server.lnk"
  Delete "$SMPROGRAMS\ClipBridge\User Guide.lnk"
  Delete "$SMPROGRAMS\ClipBridge\Uninstall.lnk"
  RMDir "$SMPROGRAMS\ClipBridge"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\ClipBridge"
SectionEnd
