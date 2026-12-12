Unicode true
RequestExecutionLevel user
SilentInstall silent
SilentUnInstall normal

!include "MUI2.nsh"
!include "x64.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"

!ifndef VERSION
!define VERSION "1.1.0-beta"
!endif
!ifndef RUNTIME_DIR
!define RUNTIME_DIR "dist\_installer_rt"
!endif
!ifndef PAYLOAD_APP_DIR
!define PAYLOAD_APP_DIR "dist\_payload_app"
!endif
!ifndef PAYLOAD_NODE_DIR
!define PAYLOAD_NODE_DIR "dist\_payload_node"
!endif
!ifndef PAYLOAD_MODULES_DIR
!define PAYLOAD_MODULES_DIR "dist\_payload_modules"
!endif
!ifndef OUTPUT_FILE
!define OUTPUT_FILE "dist\Beta Music Player Setup.exe"
!endif

Name "Beta Music Player"
OutFile "${OUTPUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\Beta Music Player"
InstallDirRegKey HKCU "Software\BetaMusicPlayer" "InstallDir"
SetCompressor /SOLID lzma
SetCompressorDictSize 16

!define MUI_ICON "app.ico"
!define MUI_UNICON "app.ico"
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"

Var CmdParams
Var OptDesktop
Var OptStartMenu
Var OptProgressFile

!macro WriteProgressMarker STAGE_TEXT
  ${If} $OptProgressFile != ""
    ClearErrors
    FileOpen $9 "$OptProgressFile" a
    ${IfNot} ${Errors}
      FileSeek $9 0 END
      FileWrite $9 "${STAGE_TEXT}$\r$\n"
      FileClose $9
    ${EndIf}
  ${EndIf}
!macroend

Section "Main" SecMain
  ${GetParameters} $CmdParams

  ClearErrors
  ${GetOptions} $CmdParams "/EXTRACT" $0
  ${IfNot} ${Errors}
    Goto do_extract
  ${EndIf}

  ; =====================================================================
  ; Stage 1: Extract custom Qt installer UI + shared runtime into $PLUGINSDIR
  ; (Placed first in solid LZMA stream so Welcome page appears in <0.5s)
  ; =====================================================================
  InitPluginsDir
  SetOutPath "$PLUGINSDIR"
  File /r "${RUNTIME_DIR}\*.*"

  ClearErrors
  ${GetOptions} $CmdParams "/UNATTENDED" $0
  ${IfNot} ${Errors}
    Goto do_unattended
  ${EndIf}

  ExecWait '"$PLUGINSDIR\BetaMusicInstaller.exe" --setup-exe "$EXEPATH" --runtime-dir "$PLUGINSDIR" --version "${VERSION}" --default-dir "$INSTDIR"' $0
  SetErrorLevel $0
  Return

do_unattended:
  ; Unattended silent install: reuse extracted runtime, then extract payload
  CreateDirectory "$INSTDIR"
  CopyFiles /SILENT "$PLUGINSDIR\*.*" "$INSTDIR"
  Delete "$INSTDIR\BetaMusicInstaller.exe"
  RMDir /r "$INSTDIR\installer_ui"
  StrCpy $OptDesktop "1"
  StrCpy $OptStartMenu "1"
  StrCpy $OptProgressFile ""
  Goto extract_payload

do_extract:
  ; Stage 2: Invoked by BetaMusicInstaller.exe to extract remaining payload into $INSTDIR
  StrCpy $OptDesktop "1"
  StrCpy $OptStartMenu "1"
  StrCpy $OptProgressFile ""

  ClearErrors
  ${GetOptions} $CmdParams "/DESKTOP=" $0
  ${IfNot} ${Errors}
    StrCpy $OptDesktop "$0"
  ${EndIf}

  ClearErrors
  ${GetOptions} $CmdParams "/STARTMENU=" $0
  ${IfNot} ${Errors}
    StrCpy $OptStartMenu "$0"
  ${EndIf}

  ClearErrors
  ${GetOptions} $CmdParams "/PROGRESS=" $0
  ${IfNot} ${Errors}
    StrCpy $OptProgressFile "$0"
  ${EndIf}

extract_payload:
  ${If} ${RunningX64}
    SetRegView 64
  ${EndIf}

  !insertmacro WriteProgressMarker "STAGE:APP"
  SetOutPath "$INSTDIR"
  File /r "${PAYLOAD_APP_DIR}\*.*"

  !insertmacro WriteProgressMarker "STAGE:NODE"
  SetOutPath "$INSTDIR\node"
  File /r "${PAYLOAD_NODE_DIR}\*.*"

  !insertmacro WriteProgressMarker "STAGE:MODULES"
  SetOutPath "$INSTDIR\node_modules"
  File /r "${PAYLOAD_MODULES_DIR}\*.*"

  !insertmacro WriteProgressMarker "STAGE:SHORTCUTS"
  SetOutPath "$INSTDIR"
  WriteRegStr HKCU "Software\BetaMusicPlayer" "InstallDir" "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  ; Start Menu shortcuts
  ${If} $OptStartMenu == "1"
    CreateDirectory "$SMPROGRAMS\Beta Music Player"
    CreateShortcut "$SMPROGRAMS\Beta Music Player\Beta Music Player.lnk" "$INSTDIR\BetaMusicPlayer.exe" "" "$INSTDIR\BetaMusicPlayer.exe" 0
    CreateShortcut "$SMPROGRAMS\Beta Music Player\Uninstall.lnk" "$INSTDIR\Uninstall.exe" "" "$INSTDIR\Uninstall.exe" 0
  ${EndIf}

  ; Desktop shortcut
  ${If} $OptDesktop == "1"
    CreateShortcut "$DESKTOP\Beta Music Player.lnk" "$INSTDIR\BetaMusicPlayer.exe" "" "$INSTDIR\BetaMusicPlayer.exe" 0
  ${EndIf}

  ; Register in Windows Apps & Features / Control Panel
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "DisplayName" "Beta Music Player"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "DisplayIcon" "$INSTDIR\BetaMusicPlayer.exe,0"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "Publisher" "Beta Music Player"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "UninstallString" "$\"$INSTDIR\Uninstall.exe$\""
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "QuietUninstallString" "$\"$INSTDIR\Uninstall.exe$\" /S"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "URLInfoAbout" "https://github.com/RubenCampoa/Beta-music-player"
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "EstimatedSize" 215000
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer" "NoRepair" 1

  !insertmacro WriteProgressMarker "STAGE:DONE"
SectionEnd

Section "Uninstall"
  ${If} ${RunningX64}
    SetRegView 64
  ${EndIf}

  Delete "$DESKTOP\Beta Music Player.lnk"
  Delete "$SMPROGRAMS\Beta Music Player\Beta Music Player.lnk"
  Delete "$SMPROGRAMS\Beta Music Player\Uninstall.lnk"
  RMDir "$SMPROGRAMS\Beta Music Player"

  RMDir /r "$INSTDIR"

  DeleteRegKey HKCU "Software\BetaMusicPlayer"
  DeleteRegKey HKCU "Software\BetaMusicPlayerQt"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayer"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\BetaMusicPlayerQt"
SectionEnd
