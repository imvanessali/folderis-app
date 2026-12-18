Unicode true
RequestExecutionLevel user
SetCompressor /SOLID lzma
CRCCheck on
ShowInstDetails nevershow
ShowUninstDetails nevershow

!include "MUI2.nsh"
!include "WinVer.nsh"
!include "x64.nsh"
ManifestSupportedOS all

!ifndef APP_NAME
  !error "APP_NAME is required"
!endif
!ifndef APP_EXE
  !error "APP_EXE is required"
!endif
!ifndef APP_ID
  !error "APP_ID is required"
!endif
!ifndef PAYLOAD_DIR
  !error "PAYLOAD_DIR is required"
!endif
!ifndef OUTPUT_FILE
  !error "OUTPUT_FILE is required"
!endif
!ifndef APP_ICON
  !error "APP_ICON is required"
!endif
; 版本由 build_release.sh 的 FOLDERIS_APP_VERSION 注入（与 csproj 的 -p:Version 同源）：
; APP_VERSION 是展示版本（如 1.1.0），APP_VERSION_FULL 是补齐四段的资源版本（如 1.1.0.0）。
!ifndef APP_VERSION
  !error "APP_VERSION is required"
!endif
!ifndef APP_VERSION_FULL
  !error "APP_VERSION_FULL is required"
!endif

Name "${APP_NAME}"
OutFile "${OUTPUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\${APP_NAME}"
InstallDirRegKey HKCU "Software\Folderis\${APP_ID}" "InstallDir"
Icon "${APP_ICON}"
UninstallIcon "${APP_ICON}"

VIProductVersion "${APP_VERSION_FULL}"
VIAddVersionKey /LANG=1033 "ProductName" "${APP_NAME}"
VIAddVersionKey /LANG=1033 "CompanyName" "Folderis"
VIAddVersionKey /LANG=1033 "LegalCopyright" "Copyright 2026 Folderis"
VIAddVersionKey /LANG=1033 "FileDescription" "${APP_NAME} Setup"
VIAddVersionKey /LANG=1033 "FileVersion" "${APP_VERSION_FULL}"
VIAddVersionKey /LANG=1033 "ProductVersion" "${APP_VERSION}"

!define MUI_ABORTWARNING
!define MUI_ICON "${APP_ICON}"
!define MUI_UNICON "${APP_ICON}"
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "Launch ${APP_NAME}"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

Function .onInit
  ${IfNot} ${AtLeastWin10}
  ${OrIfNot} ${RunningX64}
    MessageBox MB_ICONSTOP|MB_OK "Folderis requires Windows 10/11 x64." /SD IDOK
    SetErrorLevel 1
    Abort
  ${EndIf}
  ; /S 静默安装必须零 UI：跳过语言选择框。
  ; 静默模式下 MUI 的欢迎/目录/进度/完成页本身就不显示。
  IfSilent skip_langdll
  !insertmacro MUI_LANGDLL_DISPLAY
  skip_langdll:
FunctionEnd

!macro RequireAppClosed
  System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w "Folderis.Sider.Full.Single") p.r0'
  ${If} $0 P<> 0
    System::Call 'kernel32::CloseHandle(p r0)'
    MessageBox MB_ICONSTOP|MB_OK "请先从系统托盘退出 Folderis。 / Quit Folderis from the system tray first." /SD IDOK
    SetErrorLevel 1
    Abort
  ${EndIf}
!macroend

Section "Install" SEC_MAIN
  SectionIn RO
  SetShellVarContext current
  !insertmacro RequireAppClosed

  SetDetailsPrint textonly
  DetailPrint "正在安装 ${APP_NAME}，请稍候..."
  SetDetailsPrint none
  ClearErrors
  SetOutPath "$INSTDIR"
  SetOverwrite on
  File /r "${PAYLOAD_DIR}\*"
  SetDetailsPrint textonly
  DetailPrint "正在完成安装..."

  IfErrors payload_error
  IfFileExists "$INSTDIR\${APP_EXE}" 0 payload_error
  IfFileExists "$INSTDIR\coreclr.dll" 0 payload_error
  IfFileExists "$INSTDIR\runtime\python\python.exe" 0 payload_error
  IfFileExists "$INSTDIR\runtime\skills\skills.py" 0 payload_error
  IfFileExists "$INSTDIR\runtime\SKILLS_VERSION" payload_ok
  payload_error:
    SetErrorLevel 1
    ; /SD IDOK：静默安装时不弹窗（否则会卡住无人值守的自动更新），直接失败退出
    MessageBox MB_ICONSTOP|MB_OK "Incomplete installation. Check free space and write access, then retry." /SD IDOK
    Abort
  payload_ok:

  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "Software\Folderis\${APP_ID}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_ID}" \
    "DisplayName" "${APP_NAME}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_ID}" \
    "DisplayIcon" "$INSTDIR\${APP_EXE}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_ID}" \
    "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_ID}" \
    "Publisher" "Folderis"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_ID}" \
    "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_ID}" \
    "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_ID}" \
    "NoRepair" 1

  CreateShortCut "$DESKTOP\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" \
    "$INSTDIR\${APP_EXE}" 0 SW_SHOWNORMAL "" "${APP_NAME}"
  CreateDirectory "$SMPROGRAMS\Folderis"
  CreateShortCut "$SMPROGRAMS\Folderis\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" \
    "$INSTDIR\${APP_EXE}" 0 SW_SHOWNORMAL "" "${APP_NAME}"
  CreateShortCut "$SMPROGRAMS\Folderis\Uninstall ${APP_NAME}.lnk" "$INSTDIR\Uninstall.exe"
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  !insertmacro RequireAppClosed
  Delete "$DESKTOP\${APP_NAME}.lnk"
  Delete "$SMPROGRAMS\Folderis\${APP_NAME}.lnk"
  Delete "$SMPROGRAMS\Folderis\Uninstall ${APP_NAME}.lnk"
  RMDir "$SMPROGRAMS\Folderis"
  DeleteRegKey HKCU "Software\Folderis\${APP_ID}"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_ID}"
  !include "${UNINSTALL_FILES}"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
