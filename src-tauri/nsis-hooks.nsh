!macro NSIS_HOOK_POSTINSTALL
  !if /FileExists "..\..\WebView2Loader.dll"
    File "..\..\WebView2Loader.dll"
  !endif
!macroend

!macro NSIS_HOOK_POSTUNINSTALL
  Delete "$INSTDIR\WebView2Loader.dll"
!macroend
