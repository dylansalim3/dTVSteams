!macro NSIS_HOOK_POSTINSTALL
  !if /FileExists "..\..\WebView2Loader.dll"
    File "..\..\WebView2Loader.dll"
  !endif
  WriteRegStr HKCU "Software\Classes\dtvsteams" "" "URL:dTVSteams Protocol"
  WriteRegStr HKCU "Software\Classes\dtvsteams" "URL Protocol" ""
  WriteRegStr HKCU "Software\Classes\dtvsteams\DefaultIcon" "" "$INSTDIR\${MAINBINARYNAME}.exe,0"
  WriteRegStr HKCU "Software\Classes\dtvsteams\shell\open\command" "" '"$INSTDIR\${MAINBINARYNAME}.exe" "%1"'
!macroend

!macro NSIS_HOOK_POSTUNINSTALL
  Delete "$INSTDIR\WebView2Loader.dll"
  DeleteRegKey HKCU "Software\Classes\dtvsteams"
!macroend
