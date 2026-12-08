Unicode true
!include "MUI2.nsh"
!include "x64.nsh"

Name "冬夜奶娃演奏台"
OutFile "${OUTPUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\MochiTree"
InstallDirRegKey HKCU "Software\MochiTree" "InstallPath"
RequestExecutionLevel user
SetCompressor /SOLID lzma
Icon "${APP_ICON}"
UninstallIcon "${APP_ICON}"

VIProductVersion "1.1.0.0"
VIAddVersionKey /LANG=1033 "ProductName" "冬夜奶娃演奏台"
VIAddVersionKey /LANG=1033 "FileDescription" "冬夜奶娃演奏台 Windows 安装程序"
VIAddVersionKey /LANG=1033 "FileVersion" "1.1.0"
VIAddVersionKey /LANG=1033 "LegalCopyright" "MochiTree"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\MochiTree.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "MochiTree 需要 64 位 Windows。"
    Abort
  ${EndIf}
FunctionEnd

Section "MochiTree"
  SetOutPath "$INSTDIR"
  File /r "${APP_DIR}\*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortCut "$SMPROGRAMS\冬夜奶娃演奏台.lnk" "$INSTDIR\MochiTree.exe"
  WriteRegStr HKCU "Software\MochiTree" "InstallPath" "$INSTDIR"
  !define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\MochiTree"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "冬夜奶娃演奏台"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\MochiTree.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "1.1.0"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  Delete "$SMPROGRAMS\冬夜奶娃演奏台.lnk"
  Delete "$INSTDIR\MochiTree.exe"
  Delete "$INSTDIR\MochiTree.exe.config"
  Delete "$INSTDIR\Microsoft.Web.WebView2.Core.dll"
  Delete "$INSTDIR\Microsoft.Web.WebView2.WinForms.dll"
  Delete "$INSTDIR\WebView2Loader.dll"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir /r "$INSTDIR\stage"
  RMDir /r "$INSTDIR\licenses"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "Software\MochiTree"
  DeleteRegKey HKCU "${UNINSTALL_KEY}"
SectionEnd
