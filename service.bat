@echo off
set "LOCAL_VERSION=2.0.0"
set "ROOT_FWD=%~dp0"
set "ROOT_FWD=%ROOT_FWD:\=/%"
:: External commands
if "%~1"=="status_zapret" (
call :test_service zapret soft
call :tcp_enable
exit /b
)
if "%~1"=="check_updates" (
if defined NO_UPDATE_CHECK exit /b
if exist "%~dp0utils\check_updates.enabled" (
if not "%~2"=="soft" (
start /b service check_updates soft
) else (
call :service_check_updates soft
)
)
exit /b
)
if "%~1"=="load_game_filter" (
call :game_switch_status
exit /b
)
if "%~1"=="load_youtube_ws" (
call :youtube_ws_status
exit /b
)
if "%~1"=="load_discord_strategy" (
call :discord_strategy_status
exit /b
)
if "%~1"=="load_xcdn_strategy" (
call :xcdn_status
exit /b
)
if "%~1"=="load_xmedia_strategy" (
call :xmedia_status
exit /b
)
if "%~1"=="load_tls_strategies" (
call :tls_status_domain
call :tls_status_ip
call :tls_status_twitter
call :tls_apply
exit /b
)
if "%~1"=="load_orchestration" (
call :orchestration_status
call :orchestration_apply
exit /b
)
if "%~1"=="load_user_lists" (
call :load_user_lists
exit /b
)
:: Check admin rights (fltmc requires admin, no Server-service dependency)
fltmc >nul 2>&1
if %errorlevel% equ 0 goto admin_ok
call :check_extracted
echo.
echo [ERROR] Administrator privileges required.
echo Attempting to elevate via VBScript...
> "%temp%\zapret_uac.vbs" echo Set objShell = CreateObject("Shell.Application"^)
>> "%temp%\zapret_uac.vbs" echo objShell.ShellExecute "%~f0", "", "%~dp0", "runas", 1
cscript //nologo "%temp%\zapret_uac.vbs"
del /f /q "%temp%\zapret_uac.vbs" >nul 2>&1
exit
:admin_ok
call :check_command chcp
call :check_command find
call :check_command findstr
call :check_command netsh
call :check_command sc
call :load_user_lists
echo Running with administrator privileges.
:: MENU ================================
setlocal EnableDelayedExpansion
title ZAPRET SERVICE MANAGER v!LOCAL_VERSION!
:menu
cls
call :ipset_switch_status
call :game_switch_status
call :check_updates_switch_status
call :get_strategy_name
set "menu_choice=null"
echo.
echo   ZAPRET SERVICE MANAGER v!LOCAL_VERSION!
echo.  !CurrentStrategy!
echo   ----------------------------------------
echo.
echo   :: SERVICE
sc query "zapret" >nul 2>&1
if errorlevel 1 (
echo      1. Install Service
) else (
echo      1. Reinstall Service
)
echo      2. Remove Services
echo      3. Check Status
echo.
echo   :: SETTINGS
echo      4. Game Filter            [!GameFilterStatus!]
echo      5. IPSet Filter           [!IPsetStatus!]
echo      6. Auto-Update Check      [!CheckUpdatesStatus!]
echo      7. Strategies             [sub-menu]
echo      8. Replace Active Fakes
echo.
echo   :: UPDATES
echo      9. Update IPSet List
echo      10. Update Hosts File
echo      11. Check for Updates
echo.
echo   :: TOOLS
echo      12. Run Diagnostics
echo      13. Run Tests
echo.
echo   ----------------------------------------
echo      0. Exit
echo.
set /p "menu_choice=   Select option (0-13): "
if "%menu_choice%"=="1" goto service_install
if "%menu_choice%"=="2" goto service_remove
if "%menu_choice%"=="3" goto service_status
if "%menu_choice%"=="4" goto game_switch
if "%menu_choice%"=="5" goto ipset_switch
if "%menu_choice%"=="6" goto check_updates_switch
if "%menu_choice%"=="7" goto strategies_menu
if "%menu_choice%"=="8" goto replace_active_fakes
if "%menu_choice%"=="9" goto ipset_update
if "%menu_choice%"=="10" goto hosts_update
if "%menu_choice%"=="11" goto service_check_updates
if "%menu_choice%"=="12" goto service_diagnostics
if "%menu_choice%"=="13" goto run_tests
if "%menu_choice%"=="0" exit /b
goto menu
:: LOAD USER LISTS =====================
:load_user_lists
set "LISTS_PATH=%~dp0lists\"
if not exist "%LISTS_PATH%ipset-exclude-user.txt" (
echo 203.0.113.113/32>"%LISTS_PATH%ipset-exclude-user.txt"
)
if not exist "%LISTS_PATH%list-general-user.txt" (
echo # Never leave this file empty>"%LISTS_PATH%list-general-user.txt"
echo domain.example.abc>>"%LISTS_PATH%list-general-user.txt"
)
if not exist "%LISTS_PATH%list-exclude-user.txt" (
echo domain.example.abc>"%LISTS_PATH%list-exclude-user.txt"
)
:: X static CDN hostlist
if not exist "%LISTS_PATH%list-x-cdn.txt" (
echo pbs.twimg.com>"%LISTS_PATH%list-x-cdn.txt"
echo abs.twimg.com>>"%LISTS_PATH%list-x-cdn.txt"
echo abs-0.twimg.com>>"%LISTS_PATH%list-x-cdn.txt"
echo ton.twimg.com>>"%LISTS_PATH%list-x-cdn.txt"
echo amp.twimg.com>>"%LISTS_PATH%list-x-cdn.txt"
)
:: X video hostlist (MUST be only video.twimg.com, no overlap with list-x-cdn.txt)
if not exist "%LISTS_PATH%list-x-media.txt" (
echo video.twimg.com>"%LISTS_PATH%list-x-media.txt"
)
exit /b
:: TCP ENABLE ==========================
:tcp_enable
chcp 437 > nul < nul
netsh interface tcp show global | findstr /i "timestamps" | findstr /i "enabled" > nul || netsh interface tcp set global timestamps=enabled > nul 2>&1
exit /b
:: STATUS ==============================
:service_status
cls
chcp 437 > nul < nul
sc query "zapret" >nul 2>&1
if !errorlevel!==0 (
for /f "tokens=2*" %%A in ('reg query "HKLM\System\CurrentControlSet\Services\zapret" /v zapret-discord-youtube 2^>nul') do echo Service strategy installed from "%%B"
)
call :test_service zapret
call :test_service WinDivert
set "BIN_PATH=%~dp0bin\"
if not exist "%BIN_PATH%\*.sys" (
call :PrintRed "WinDivert64.sys file NOT found."
)
echo:
tasklist /FI "IMAGENAME eq winws2.exe" | find /I "winws2.exe" > nul
if !errorlevel!==0 (
call :PrintGreen "Bypass (winws2.exe) is RUNNING."
) else (
call :PrintRed "Bypass (winws2.exe) is NOT running."
)
pause
goto menu
:test_service
set "ServiceName=%~1"
set "ServiceStatus="
for /f "tokens=3 delims=: " %%A in ('sc query "%ServiceName%" ^| findstr /i "STATE"') do set "ServiceStatus=%%A"
set "ServiceStatus=%ServiceStatus: =%"
if "%ServiceStatus%"=="RUNNING" (
if "%~2"=="soft" (
echo "%ServiceName%" is ALREADY RUNNING as service, use "service.bat" and choose "Remove Services" first if you want to run standalone bat.
pause
exit /b
) else (
echo "%ServiceName%" service is RUNNING.
)
) else if "%ServiceStatus%"=="STOP_PENDING" (
call :PrintYellow "!ServiceName! is STOP_PENDING, that may be caused by a conflict with another bypass. Run Diagnostics to try to fix conflicts"
) else if not "%~2"=="soft" (
echo "%ServiceName%" service is NOT running.
)
exit /b
:: REMOVE ==============================
:service_remove
cls
chcp 65001 > nul < nul
cd /d "%~dp0"
set "BIN_PATH=%~dp0bin\"
set SRVCNAME=zapret
call :svc_query "!SRVCNAME!"
if "!SVC_QUERY_RC!"=="1" (
echo Service "!SRVCNAME!" is not installed.
) else if "!SVC_QUERY_RC!"=="2" (
echo [WARN] Could not query service status.
) else (
echo Removing service "!SRVCNAME!"...
call :svc_stop "!SRVCNAME!"
if errorlevel 1 echo [WARN] The service could not be stopped cleanly.
call :svc_delete "!SRVCNAME!"
if errorlevel 1 (
echo.
echo [STOP] Service "!SRVCNAME!" is still present.
echo It may be marked for deletion or held by another process.
echo Close Services and Task Manager, reboot Windows, then run Remove Services again.
) else (
echo [OK] Service "!SRVCNAME!" removed.
)
)
echo Cleaning up local winws processes...
call :svc_kill_local
call :cleanup_windivert
echo.
echo Done.
pause
goto menu
:: INSTALL =============================
:service_install
cls
chcp 437 > nul < nul
cd /d "%~dp0"
call :check_extracted
call :load_user_lists
call :game_switch_status
set "BIN_PATH=%~dp0bin\"
set "LISTS_PATH=%~dp0lists\"
if not exist "%~dp0utils\" mkdir "%~dp0utils" >nul 2>&1
echo Pick one of the options:
set "count=0"
for /f "delims=" %%F in ('dir /b /on "%~dp0*.bat" 2^>nul ^| findstr /v /i /b "service"') do (
set /a count+=1
echo   !count!. %%F
set "file!count!=%%F"
)
if !count! EQU 0 (
echo.
echo [STOP] No strategy .bat files were found in "%~dp0".
echo Extract the release archive completely.
pause
goto menu
)
echo   0. Back
echo.
set "choice="
set /p "choice=Select option (0-!count!, default: 0): "
if "!choice!"=="" set "choice=0"
if "!choice!"=="0" goto menu
set "selectedFile=!file%choice%!"
if not defined selectedFile (
echo Invalid option. Returning to the main menu.
pause
goto menu
)

:: ---- Безопасное чтение выбранного .bat ----
:: Копируем файл во временную копию с ASCII-именем, чтобы пробелы и
:: скобки в оригинальном имени (например "general (ALT10).bat") не
:: ломали парсер cmd.exe в конструкции for /f ... in ("...").
set "SAFE_BAT=%TEMP%\zapret_sel_%RANDOM%%RANDOM%.bat"
copy /y "!selectedFile!" "!SAFE_BAT!" >nul 2>&1
if errorlevel 1 (
echo.
echo [STOP] Could not prepare "!selectedFile!" for reading.
echo Check file permissions, then try again.
pause
goto menu
)

call :youtube_ws_status
call :discord_strategy_status
call :xcdn_status
call :xmedia_status
call :tls_status_domain
call :tls_status_ip
call :tls_status_twitter
call :tls_apply
call :orchestration_status
call :orchestration_apply
:: fallback for empty placeholders from damaged utils\*.enabled files
if not defined TwitterActions set "TwitterActions=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
if not defined TwitterPayload set "TwitterPayload=--payload=tls_client_hello"
if not defined OrchestrationTemplate set "OrchestrationTemplate=--template=orch --new"
if not defined OrchestrationWFIn set "OrchestrationWFIn="
if not defined DomainTlsActions set "DomainTlsActions=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
if not defined IpTlsActions set "IpTlsActions=%DomainTlsActions%"
if not defined DiscordStrategyActions set "DiscordStrategyActions=--lua-desync=fakedsplit_disorder_safe:pos=1,sld+1,midsld+1,endhost-4:repeats=2:ip_id=zero:tcp_ts=-600000"
set "ARGS_FILE=%~dp0utils\args.cfg"
set "NEW_ARGS_FILE=%~dp0utils\args.cfg.new"

:: --chdir без значения (как в рабочем оригинале). Все пути в args.cfg
:: абсолютные, поэтому --chdir — только страховка для Lua-модулей.
set "args=--chdir"
set "capture=0"
set QUOTE="
> "!NEW_ARGS_FILE!" echo --chdir
for /f "usebackq tokens=*" %%a in ("!SAFE_BAT!") do (
set "line=%%a"
if !capture!==0 if /i "!line:~0,6!"=="start " (
set "tail=!line:*winws2.exe"=!"
if not "!tail!"=="!line!" (
set "line=!tail!"
set "capture=1"
)
)
if !capture!==1 (
if "!line:~-1!"=="^" (
set "line=!line:~0,-1!"
) else (
set "capture=2"
)
if "!line:~0,1!"==" " set "line=!line:~1!"
if "!line:~-1!"==" " set "line=!line:~0,-1!"
set "line=!line:%%BIN%%=%ROOT_FWD%bin/!"
set "line=!line:%%LISTS%%=%ROOT_FWD%lists/!"
set "line=!line:%%LUA%%=%ROOT_FWD%lua/!"
set "line=!line:%%GameFilter%%=%GameFilter%!"
set "line=!line:%%GameFilterTCP%%=%GameFilterTCP%!"
set "line=!line:%%GameFilterUDP%%=%GameFilterUDP%!"
set "line=!line:%%YoutubeWSOptions%%=%YoutubeWSOptions%!"
set "line=!line:%%YoutubeWSProfile%%=%YoutubeWSProfile%!"
set "line=!line:%%DiscordStrategyActions%%=%DiscordStrategyActions%!"
set "line=!line:%%XcdnProfile%%=%XcdnProfile%!"
set "line=!line:%%XmediaProfile%%=%XmediaProfile%!"
set "line=!line:%%DomainTlsActions%%=%DomainTlsActions%!"
set "line=!line:%%IpTlsActions%%=%IpTlsActions%!"
set "line=!line:%%TwitterPayload%%=%TwitterPayload%!"
set "line=!line:%%TwitterActions%%=%TwitterActions%!"
set "line=!line:%%OrchestrationTemplate%%=%OrchestrationTemplate%!"
set "line=!line:%%OrchestrationWFIn%%=%OrchestrationWFIn%!"
if defined line (
>> "!NEW_ARGS_FILE!" echo !line!
)
set "args=!args! !line!"
)
)
del /f /q "!SAFE_BAT!" >nul 2>&1
if not !capture!==2 (
echo Could not read the winws2 command from "!selectedFile!".
del /f /q "!NEW_ARGS_FILE!" >nul 2>&1
pause
goto menu
)
set "ARGS=!args:%QUOTE%=\%QUOTE%!"

:: make sure parsing produced a usable config before touching the service
set "CFG_SIZE=0"
if exist "!NEW_ARGS_FILE!" for %%Z in ("!NEW_ARGS_FILE!") do set "CFG_SIZE=%%~zZ"
if not defined CFG_SIZE set "CFG_SIZE=0"
if !CFG_SIZE! LSS 10 (
echo.
echo [STOP] Generated config file "!NEW_ARGS_FILE!" is empty or missing.
del /f /q "!NEW_ARGS_FILE!" >nul 2>&1
pause
goto menu
)

:: ---- GUARD: safe path for the service binary ----

:: путь с пробелом/&/кириллицей -> SCM возвращает 87 на binPath.
:: Проверяем ВЫВОД PowerShell, а не только код возврата.
set "ZAPRET_BINPATH=!BIN_PATH!"
set "BADPATH="
for /f "usebackq delims=" %%G in (`powershell -NoProfile -Command "try { if ($env:ZAPRET_BINPATH -match '[& ]|[\u0400-\u04FF]') { 'BAD' } else { 'OK' } } catch { 'PSFAIL' }" 2^>nul`) do set "BADPATH=%%G"

if /i "!BADPATH!"=="BAD" (
echo.
echo [STOP] The install path contains spaces, ^& or Cyrillic characters.
echo SCM rejects such binPath with error 87. Move zapret to a plain path,
echo for example C:\zapret, then Remove Services and Reinstall Service.
echo Path checked: !BIN_PATH!
pause
goto menu
)
:: Если PowerShell вернул PSFAIL или вообще ничего - уходим в cmd-fallback.
if /i not "!BADPATH!"=="OK" (
echo.
echo [WARN] PowerShell path check failed. Using cmd fallback.
set "PBAD="
set "PCHK=!BIN_PATH: =!"
if not "!PCHK!"=="!BIN_PATH!" set "PBAD=1"
set "PCHK=!BIN_PATH:&=!"
if not "!PCHK!"=="!BIN_PATH!" set "PBAD=1"
if defined PBAD (
echo [STOP] Path contains space or '^&'. Move to C:\zapret and retry.
pause
goto menu
)
)

if not exist "!BIN_PATH!winws2.exe" (
echo [STOP] winws2.exe not found in bin folder. Extract the release archive.
pause
goto menu
)

:: ---- END GUARD ----

call :tcp_enable
echo Final args: !ARGS!
set SRVCNAME=zapret

:: Stop and remove the previous service before replacing its configuration.
call :svc_stop "!SRVCNAME!"
if errorlevel 1 (
echo.
echo [STOP] The existing service could not be stopped.
echo Close Services and Task Manager, or reboot Windows, then retry.
pause
goto menu
)
:: Даём процессу winws2.exe полностью завершиться до cleanup_windivert,
:: иначе cleanup увидит ещё живой процесс и ошибочно вернёт 1.
ping -n 3 127.0.0.1 >nul

:: A previous failed start can leave the WinDivert kernel driver behind.
call :cleanup_windivert
if errorlevel 2 (
echo.
echo [STOP] WinDivert could not be removed.
echo Reboot Windows, then run Install Service again.
pause
goto menu
)
if errorlevel 1 (
echo.
echo [STOP] Another winws process is still running.
echo Close the manual strategy or wait for the old service process to exit, then retry.
pause
goto menu
)

call :svc_delete "!SRVCNAME!"
if errorlevel 1 (
echo.
echo [STOP] Service "!SRVCNAME!" is still marked as installed or deleted.
echo Close Services and Task Manager, or reboot Windows, then retry.
pause
goto menu
)

:: The service points to a short config path, so long strategies cannot
:: exceed the Windows service ImagePath limit.
if exist "!ARGS_FILE!" copy /y "!ARGS_FILE!" "!ARGS_FILE!.bak" >nul 2>&1
move /y "!NEW_ARGS_FILE!" "!ARGS_FILE!" >nul
if errorlevel 1 (
echo.
echo [STOP] Could not write "!ARGS_FILE!".
echo Check that utils is writable and try again.
pause
goto menu
)

sc create !SRVCNAME! binPath= "\"!BIN_PATH!winws2.exe\" @\"!ARGS_FILE!\"" DisplayName= "zapret" start= auto
set "SC_RC=!errorlevel!"
if not "!SC_RC!"=="0" (
echo.
echo [STOP] sc create failed with code !SC_RC!.
if "!SC_RC!"=="1072" echo Service is marked for deletion. Close Services and Task Manager, then reboot Windows.
if "!SC_RC!"=="1073" echo Service already exists. Run Remove Services, then try again.
if "!SC_RC!"=="5" echo Access is denied. Run service.bat as Administrator.
if "!SC_RC!"=="87" echo Invalid service path or arguments. Check "!ARGS_FILE!".
if "!SC_RC!"=="1783" echo Windows rejected the service data. Check "!ARGS_FILE!".
echo Config: !ARGS_FILE!
pause
goto menu
)

sc description !SRVCNAME! "Zapret DPI bypass software" >nul 2>&1
for %%F in ("!file%choice%!") do set "filename=%%~nF"
reg add "HKLM\System\CurrentControlSet\Services\zapret" /v zapret-discord-youtube /t REG_SZ /d "!filename!" /f >nul 2>&1

echo [OK] Service created. Starting...
sc start !SRVCNAME!
set "START_RC=!errorlevel!"
if not "!START_RC!"=="0" (
echo.
echo [WARN] sc start returned code !START_RC!.
if "!START_RC!"=="87" echo winws2.exe rejected the startup parameters. Test it manually with the command below.
echo The service was created but did not start. Check:
echo   "!BIN_PATH!winws2.exe" @"!ARGS_FILE!"
sc query "!SRVCNAME!"
pause
goto menu
)
call :svc_wait "!SRVCNAME!" RUNNING 20
if errorlevel 1 (
echo.
echo [WARN] Service did not reach RUNNING within 20 seconds.
sc query "!SRVCNAME!"
echo Check the generated config: !ARGS_FILE!
pause
goto menu
)
ping -n 3 127.0.0.1 >nul
call :svc_query "!SRVCNAME!"
if /i not "!SERVICE_STATE!"=="RUNNING" (
echo.
echo [WARN] Service started but is no longer RUNNING.
sc query "!SRVCNAME!"
echo Check the generated config: !ARGS_FILE!
pause
goto menu
)
echo [OK] Service is running.
pause
goto menu
:: CHECK UPDATES =======================
:service_check_updates
chcp 437 > nul < nul
cls
set "GITHUB_VERSION_URL=https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/.service/version.txt"
set "GITHUB_RELEASE_URL=https://github.com/Flowseal/zapret-discord-youtube/releases/tag/"
set "GITHUB_DOWNLOAD_URL=https://github.com/Flowseal/zapret-discord-youtube/releases/latest"
for /f "delims=" %%A in ('powershell -NoProfile -Command "(Invoke-WebRequest -Uri \"%GITHUB_VERSION_URL%\" -Headers @{\"Cache-Control\"=\"no-cache\"} -UseBasicParsing -TimeoutSec 5).Content.Trim()" 2^>nul') do set "GITHUB_VERSION=%%A"
if not defined GITHUB_VERSION (
echo Warning: failed to fetch the latest version. This warning does not affect the operation of zapret
timeout /T 9
if "%1"=="soft" exit
goto menu
)
if "%LOCAL_VERSION%"=="%GITHUB_VERSION%" (
echo Latest version installed: %LOCAL_VERSION%
if "%1"=="soft" exit
pause
goto menu
)
echo New version available: %GITHUB_VERSION%
echo Release page: %GITHUB_RELEASE_URL%%GITHUB_VERSION%
echo Opening the download page...
start "" "%GITHUB_DOWNLOAD_URL%"
if "%1"=="soft" exit
pause
goto menu
:: DIAGNOSTICS =========================
:service_diagnostics
chcp 437 > nul < nul
cls
call :PrintGreen "Zapret is installed in: '%~dp0'"
echo:
sc query BFE | findstr /I "RUNNING" > nul
if !errorlevel!==0 (
call :PrintGreen "Base Filtering Engine check passed"
) else (
call :PrintRed "[X] Base Filtering Engine is not running. This service is required for zapret to work"
)
echo:
set "proxyEnabled=0"
set "proxyServer="
for /f "tokens=2*" %%A in ('reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings" /v ProxyEnable 2^>nul ^| findstr /i "ProxyEnable"') do (
if "%%B"=="0x1" set "proxyEnabled=1"
)
if !proxyEnabled!==1 (
for /f "tokens=2*" %%A in ('reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings" /v ProxyServer 2^>nul ^| findstr /i "ProxyServer"') do (
set "proxyServer=%%B"
)
call :PrintYellow "[?] System proxy is enabled: !proxyServer!"
call :PrintYellow "Make sure it's valid or disable it if you don't use a proxy"
) else (
call :PrintGreen "Proxy check passed"
)
echo:
netsh interface tcp show global | findstr /i "timestamps" | findstr /i "enabled" > nul
if !errorlevel!==0 (
call :PrintGreen "TCP timestamps check passed"
) else (
call :PrintYellow "[?] TCP timestamps are disabled. Enabling timestamps..."
netsh interface tcp set global timestamps=enabled > nul 2>&1
if !errorlevel!==0 (
call :PrintGreen "TCP timestamps successfully enabled"
) else (
call :PrintRed "[X] Failed to enable TCP timestamps"
)
)
echo:
tasklist /FI "IMAGENAME eq AdguardSvc.exe" | find /I "AdguardSvc.exe" > nul
if !errorlevel!==0 (
call :PrintRed "[X] Adguard process found. Adguard may cause problems with Discord"
call :PrintRed "https://github.com/Flowseal/zapret-discord-youtube/issues/417"
) else (
call :PrintGreen "Adguard check passed"
)
echo:
sc query | findstr /I "Killer" > nul
if !errorlevel!==0 (
call :PrintRed "[X] Killer services found. Killer conflicts with zapret"
call :PrintRed "https://github.com/Flowseal/zapret-discord-youtube/issues/2512#issuecomment-2821119513"
) else (
call :PrintGreen "Killer check passed"
)
echo:
sc query | findstr /I "Intel" | findstr /I "Connectivity" | findstr /I "Network" > nul
if !errorlevel!==0 (
call :PrintRed "[X] Intel Connectivity Network Service found. It conflicts with zapret"
call :PrintRed "https://github.com/ValdikSS/GoodbyeDPI/issues/541#issuecomment-2661670982"
) else (
call :PrintGreen "Intel Connectivity check passed"
)
echo:
set "checkpointFound=0"
sc query | findstr /I "TracSrvWrapper" > nul
if !errorlevel!==0 (
set "checkpointFound=1"
)
sc query | findstr /I "EPWD" > nul
if !errorlevel!==0 (
set "checkpointFound=1"
)
if !checkpointFound!==1 (
call :PrintRed "[X] Check Point services found. Check Point conflicts with zapret"
call :PrintRed "Try to uninstall Check Point"
) else (
call :PrintGreen "Check Point check passed"
)
echo:
sc query | findstr /I "SmartByte" > nul
if !errorlevel!==0 (
call :PrintRed "[X] SmartByte services found. SmartByte conflicts with zapret"
call :PrintRed "Try to uninstall or disable SmartByte through services.msc"
) else (
call :PrintGreen "SmartByte check passed"
)
echo:
powershell -NoProfile -Command "if ('%~dp0' -match '[\u0430-\u044F\u0410-\u042F\u0451\u0401]') { exit 0 } else { exit 1 }"
if !errorlevel!==0 (
call :PrintYellow "[?] The path where Zapret is installed contains Cyrillic characters"
call :PrintYellow "If bypass doesn't work, try to move Zapret to another directory, for example in C:\zapret"
) else (
call :PrintGreen "Cyrillic path check passed"
)
echo:
if defined OneDrive (
echo %~dp0\ | findstr /I /C:"%OneDrive%" > nul
if !errorlevel!==0 (
call :PrintRed "[X] Zapret is installed in a OneDrive folder"
call :PrintRed "If bypass doesn't work, try to move Zapret to another directory, for example in C:\zapret"
) else (
call :PrintGreen "OneDrive check passed"
)
) else (
call :PrintGreen "OneDrive check passed"
)
echo:
set "BIN_PATH=%~dp0bin\"
if not exist "%BIN_PATH%\*.sys" (
call :PrintRed "WinDivert64.sys file NOT found."
echo:
)
set "VPN_SERVICES="
sc query | findstr /I "VPN HappService" > nul
if !errorlevel!==0 (
for /f "tokens=2 delims=:" %%A in ('sc query ^| findstr /I "VPN HappService"') do (
if not defined VPN_SERVICES (
set "VPN_SERVICES=!VPN_SERVICES!%%A"
) else (
set "VPN_SERVICES=!VPN_SERVICES!,%%A"
)
)
call :PrintYellow "[?] VPN services found:!VPN_SERVICES!. Some VPNs can conflict with zapret"
call :PrintYellow "Make sure that all VPNs are disabled"
) else (
call :PrintGreen "VPN check passed"
)
echo:
set "dohfound=0"
for /f "delims=" %%a in ('powershell -NoProfile -Command "Get-ChildItem -Recurse -Path 'HKLM:System\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters\' | Get-ItemProperty | Where-Object { $_.DohFlags -gt 0 } | Measure-Object | Select-Object -ExpandProperty Count"') do (
if %%a gtr 0 (
set "dohfound=1"
)
)
if !dohfound!==0 (
call :PrintYellow "[?] Make sure you have configured secure DNS in a browser with some non-default DNS service provider,"
call :PrintYellow "If you use Windows 11 you can configure encrypted DNS in the Settings to hide this warning"
) else (
call :PrintGreen "Secure DNS check passed"
)
echo:
set "hostsFile=%SystemRoot%\System32\drivers\etc\hosts"
if exist "%hostsFile%" (
set "yt_found=0"
>nul 2>&1 findstr /I "youtube.com" "%hostsFile%" && set "yt_found=1"
>nul 2>&1 findstr /I "youtu.be" "%hostsFile%" && set "yt_found=1"
if !yt_found!==1 (
call :PrintYellow "[?] Your hosts file contains entries for youtube.com or youtu.be. This may cause problems with YouTube access"
)
)
tasklist /FI "IMAGENAME eq winws2.exe" | find /I "winws2.exe" > nul
set "winws_running=!errorlevel!"
sc query "WinDivert" | findstr /I "RUNNING STOP_PENDING" > nul
set "windivert_running=!errorlevel!"
if !winws_running! neq 0 if !windivert_running!==0 (
call :PrintYellow "[?] winws2.exe is not running but WinDivert service is active. Attempting to delete WinDivert..."
net stop "WinDivert" >nul 2>&1
sc delete "WinDivert" >nul 2>&1
sc query "WinDivert" >nul 2>&1
if !errorlevel!==0 (
call :PrintRed "[X] Failed to delete WinDivert. Checking for conflicting services..."
set "conflicting_services=GoodbyeDPI"
set "found_conflict=0"
for %%s in (!conflicting_services!) do (
sc query "%%s" >nul 2>&1
if !errorlevel!==0 (
call :PrintYellow "[?] Found conflicting service: %%s. Stopping and removing..."
net stop "%%s" >nul 2>&1
sc delete "%%s" >nul 2>&1
if !errorlevel!==0 (
call :PrintGreen "Successfully removed service: %%s"
) else (
call :PrintRed "[X] Failed to remove service: %%s"
)
set "found_conflict=1"
)
)
if !found_conflict!==0 (
call :PrintRed "[X] No conflicting services found. Check manually if any other bypass is using WinDivert."
) else (
call :PrintYellow "[?] Attempting to delete WinDivert again..."
net stop "WinDivert" >nul 2>&1
sc delete "WinDivert" >nul 2>&1
sc query "WinDivert" >nul 2>&1
if !errorlevel! neq 0 (
call :PrintGreen "WinDivert successfully deleted after removing conflicting services"
) else (
call :PrintRed "[X] WinDivert still cannot be deleted. Check manually if any other bypass is using WinDivert."
)
)
) else (
call :PrintGreen "WinDivert successfully removed"
)
echo:
)
set "conflicting_services=GoodbyeDPI discordfix_zapret winws1 winws2"
set "found_any_conflict=0"
set "found_conflicts="
for %%s in (!conflicting_services!) do (
sc query "%%s" >nul 2>&1
if !errorlevel!==0 (
if "!found_conflicts!"=="" (
set "found_conflicts=%%s"
) else (
set "found_conflicts=!found_conflicts! %%s"
)
set "found_any_conflict=1"
)
)
if !found_any_conflict!==1 (
call :PrintRed "[X] Conflicting bypass services found: !found_conflicts!"
set "CHOICE="
set /p "CHOICE=Do you want to remove these conflicting services? (Y/N) (default: N) "
if "!CHOICE!"=="" set "CHOICE=N"
if "!CHOICE!"=="y" set "CHOICE=Y"
if /i "!CHOICE!"=="Y" (
for %%s in (!found_conflicts!) do (
call :PrintYellow "Stopping and removing service: %%s"
net stop "%%s" >nul 2>&1
sc delete "%%s" >nul 2>&1
if !errorlevel!==0 (
call :PrintGreen "Successfully removed service: %%s"
) else (
call :PrintRed "[X] Failed to remove service: %%s"
)
)
net stop "WinDivert" >nul 2>&1
sc delete "WinDivert" >nul 2>&1
net stop "WinDivert14" >nul 2>&1
sc delete "WinDivert14" >nul 2>&1
)
echo:
)
set "CHOICE="
set /p "CHOICE=Do you want to clear the Discord cache (Stable, PTB, Canary, Development)? (Y/N) (default: Y) "
if "!CHOICE!"=="" set "CHOICE=Y"
if "!CHOICE!"=="y" set "CHOICE=Y"
if /i "!CHOICE!"=="Y" (
set "discordFound=0"
if exist "%APPDATA%\discord\" (
set "discordFound=1"
call :clear_discord_cache "Discord.exe" "Discord" "%APPDATA%\discord"
)
if exist "%APPDATA%\discordptb\" (
set "discordFound=1"
call :clear_discord_cache "DiscordPTB.exe" "Discord PTB" "%APPDATA%\discordptb"
)
if exist "%APPDATA%\discordcanary\" (
set "discordFound=1"
call :clear_discord_cache "DiscordCanary.exe" "Discord Canary" "%APPDATA%\discordcanary"
)
if exist "%APPDATA%\discorddevelopment\" (
set "discordFound=1"
call :clear_discord_cache "DiscordDevelopment.exe" "Discord Development" "%APPDATA%\discorddevelopment"
)
if !discordFound! equ 0 call :PrintRed "Discord installations were not found"
set "discordFound="
)
echo:
pause
goto menu
:: GAME SWITCH ========================
:game_switch_status
chcp 437 > nul < nul
set "gameFlagFile=%~dp0utils\game_filter.enabled"
set "GameFilterMode=disabled"
set "GameFilterTCPRange=1024-65535"
set "GameFilterUDPRange=1024-65535"
set "GameFilterStatus=disabled"
set "GameFilter=12"
set "GameFilterTCP=12"
set "GameFilterUDP=12"
if not exist "%gameFlagFile%" exit /b
set "GameFilterTCPCandidate="
set "GameFilterUDPCandidate="
for /f "usebackq tokens=1,* delims==" %%A in ("%gameFlagFile%") do (
if /i "%%A"=="mode" set "GameFilterMode=%%B"
if /i "%%A"=="all" set "GameFilterMode=all"
if /i "%%A"=="udp" (
if "%%B"=="" (set "GameFilterMode=udp") else set "GameFilterUDPCandidate=%%B"
)
if /i "%%A"=="tcp" (
if "%%B"=="" (set "GameFilterMode=tcp") else set "GameFilterTCPCandidate=%%B"
)
)
call :validate_game_filter_range "%GameFilterTCPCandidate%"
if defined ValidatedGameFilterRange set "GameFilterTCPRange=%ValidatedGameFilterRange%"
call :validate_game_filter_range "%GameFilterUDPCandidate%"
if defined ValidatedGameFilterRange set "GameFilterUDPRange=%ValidatedGameFilterRange%"
if /i "%GameFilterMode%"=="all" (
set "GameFilterStatus=enabled (TCP and UDP)"
set "GameFilter=%GameFilterTCPRange%"
set "GameFilterTCP=%GameFilterTCPRange%"
set "GameFilterUDP=%GameFilterUDPRange%"
) else if /i "%GameFilterMode%"=="tcp" (
set "GameFilterStatus=enabled (TCP)"
set "GameFilter=%GameFilterTCPRange%"
set "GameFilterTCP=%GameFilterTCPRange%"
set "GameFilterUDP=12"
) else if /i "%GameFilterMode%"=="udp" (
set "GameFilterStatus=enabled (UDP)"
set "GameFilter=%GameFilterUDPRange%"
set "GameFilterTCP=12"
set "GameFilterUDP=%GameFilterUDPRange%"
) else (
set "GameFilterMode=disabled"
)
exit /b
:game_switch
chcp 437 > nul < nul
cls
call :game_switch_status
echo Select game filter option:
if "%GameFilterMode%"=="disabled"   (echo   1. * Disable) else      echo   1.   Disable
if "%GameFilterMode%"=="all"        (echo   2. * TCP and UDP) else  echo   2.   TCP and UDP
if "%GameFilterMode%"=="tcp"        (echo   3. * TCP) else          echo   3.   TCP
if "%GameFilterMode%"=="udp"        (echo   4. * UDP) else          echo   4.   UDP
echo.
echo   5. Change TCP port range (current: %GameFilterTCPRange%)
echo   6. Change UDP port range (current: %GameFilterUDPRange%)
echo   7. Change TCP and UDP port ranges
echo.
echo   0. Back
echo.
set "GameFilterChoice=0"
set /p "GameFilterChoice=Select option (0-7, default: 0): "
if "%GameFilterChoice%"=="" set "GameFilterChoice=0"
if "%GameFilterChoice%"=="1" (
set "GameFilterMode=disabled"
) else if "%GameFilterChoice%"=="2" (
set "GameFilterMode=all"
) else if "%GameFilterChoice%"=="3" (
set "GameFilterMode=tcp"
) else if "%GameFilterChoice%"=="4" (
set "GameFilterMode=udp"
) else if "%GameFilterChoice%"=="5" (
call :change_game_filter_range tcp
) else if "%GameFilterChoice%"=="6" (
call :change_game_filter_range udp
) else if "%GameFilterChoice%"=="7" (
call :change_game_filter_range all
) else (
goto menu
)
echo.
call :save_game_filter_settings
call :PrintYellow "Restart the zapret to apply the changes"
pause
goto game_switch
:change_game_filter_range
set "GameFilterRangeInput="
echo.
echo Changing ports for %~1 (example: 1024-1934,1936-65535, default: 1024-65535)
set /p "GameFilterRangeInput=Enter ports/ranges: "
call :validate_game_filter_range "%GameFilterRangeInput%"
if not defined ValidatedGameFilterRange (
call :PrintRed "Invalid input. Please enter valid ports/ranges."
pause
goto game_switch
)
if /i "%~1"=="tcp" set "GameFilterTCPRange=%ValidatedGameFilterRange%"
if /i "%~1"=="udp" set "GameFilterUDPRange=%ValidatedGameFilterRange%"
if /i "%~1"=="all" (
set "GameFilterTCPRange=%ValidatedGameFilterRange%"
set "GameFilterUDPRange=%ValidatedGameFilterRange%"
)
exit /b
:validate_game_filter_range
set "ValidatedGameFilterRange="
setlocal EnableDelayedExpansion
set "GameFilterRangeToValidate=%~1"
set "GameFilterRangeToValidate=!GameFilterRangeToValidate: =!"
if not defined GameFilterRangeToValidate exit /b
for %%A in ("!GameFilterRangeToValidate:,=" "!") do (
call :gf_validate_item "%%~A"
if not defined GameFilterRangeItemValid exit /b
)
endlocal & set "ValidatedGameFilterRange=%GameFilterRangeToValidate%"
exit /b
:gf_validate_item
set "GameFilterRangeItemValid="
setlocal EnableDelayedExpansion
set "GameFilterRangeItem=%~1"
echo(!GameFilterRangeItem!| findstr /r /x /c:"[1-9][0-9]*" /c:"[1-9][0-9]*-[1-9][0-9]*" > nul || exit /b
for /f "tokens=1,2 delims=-" %%A in ("!GameFilterRangeItem!") do (
set "GameFilterRangeStart=%%A"
set "GameFilterRangeEnd=%%B"
)
if not defined GameFilterRangeEnd set "GameFilterRangeEnd=!GameFilterRangeStart!"
if not "!GameFilterRangeStart:~5,1!"=="" exit /b
if not "!GameFilterRangeEnd:~5,1!"=="" exit /b
set /a GameFilterRangeStartNumber=GameFilterRangeStart, GameFilterRangeEndNumber=GameFilterRangeEnd
if !GameFilterRangeStartNumber! gtr 65535 exit /b
if !GameFilterRangeEndNumber! gtr 65535 exit /b
if !GameFilterRangeStartNumber! gtr !GameFilterRangeEndNumber! exit /b
endlocal & set "GameFilterRangeItemValid=1"
exit /b
:save_game_filter_settings
>"%gameFlagFile%" (
echo mode=%GameFilterMode%
echo tcp=%GameFilterTCPRange%
echo udp=%GameFilterUDPRange%
)
exit /b
:: STRATEGIES SUBMENU ==================
:strategies_menu
cls
call :youtube_ws_status
call :discord_strategy_status
call :xcdn_status
call :xmedia_status
call :tls_status_domain
call :tls_status_ip
call :tls_status_twitter
call :orchestration_status
echo.
echo   STRATEGIES
echo.
echo   1. YouTube WS        [!YoutubeWSMode!]
echo   2. Discord Media     [!DiscordStrategyMode!]
echo   3. Domain TLS        [!TlsMode_domain!]
echo   4. IP TLS            [!TlsMode_ip!]
echo   5. Twitter/X         [!TlsMode_twitter!]
echo   6. X CDN static      [!XcdnMode!]
echo   7. X Media video     [!XmediaMode!]
echo   8. Orchestration     [!OrchestrationMode!]
echo   0. Back
echo.
set "StratChoice="
set /p "StratChoice=Select option (0-8, default: 0): "
if "!StratChoice!"=="1" goto youtube_ws_switch
if "!StratChoice!"=="2" goto discord_strategy_switch
if "!StratChoice!"=="3" (
call :tls_pick domain "!TlsMode_domain!"
goto strategies_menu
)
if "!StratChoice!"=="4" (
call :tls_pick ip "!TlsMode_ip!"
goto strategies_menu
)
if "!StratChoice!"=="5" (
call :tls_pick twitter "!TlsMode_twitter!"
goto strategies_menu
)
if "!StratChoice!"=="6" goto xcdn_switch
if "!StratChoice!"=="7" goto xmedia_switch
if "!StratChoice!"=="8" (
call :orchestration_switch
goto strategies_menu
)
goto menu
:: YOUTUBE WS ===========================
:youtube_ws_status
set "YoutubeWSFile=%~dp0utils\youtube_ws.enabled"
set "YoutubeWSRequestedMode="
set "YoutubeWSMode="
set "YoutubeWSModeCount=0"
set "YoutubeWSOptions="
set "YoutubeWSProfile="
for /f "tokens=2 delims==" %%A in ('findstr /i /r /x /c:"mode=[a-z][a-z0-9-]*" "%YoutubeWSFile%" 2^>nul') do set "YoutubeWSRequestedMode=%%A"
if not exist "%YoutubeWSFile%" set "YoutubeWSRequestedMode=ws-disorder"
if not defined YoutubeWSRequestedMode set "YoutubeWSRequestedMode=ws-disorder"
call :youtube_ws_mode disabled
call :youtube_ws_mode ws-fake "--lua-desync=fake:blob=gz:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5 --lua-desync=multidisorder:pos=1,midsld:ip_id=zero" "--blob=gz:0x00000000"
call :youtube_ws_mode ws-disorder "--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero"
call :youtube_ws_mode ws-disorder2 "--lua-desync=multidisorder:pos=1,sld+2,midsld+2,endhost-3:ip_id=zero"
call :youtube_ws_mode ws-fakedsplit "--lua-desync=fakedsplit_disorder_safe:pos=1,sld+1,midsld+1,endhost-4:repeats=2:ip_id=zero:tcp_ts=-600000"
call :youtube_ws_mode ws-hs "--lua-desync=split_handshake:mode=sni:disorder=1" "--lua-init=@%ROOT_FWD%lua/desync_util.lua --lua-init=@%ROOT_FWD%lua/tls_layout.lua --lua-init=@%ROOT_FWD%lua/split_handshake.lua"
call :youtube_ws_mode ws-fhs "--lua-desync=fake_split_handshake:mode=sni:fake_mode=len:disorder=1:fake_repeats=2:fake_ttl=8:ip_id=zero:tcp_ts=-600000" "--lua-init=@%ROOT_FWD%lua/desync_util.lua --lua-init=@%ROOT_FWD%lua/tls_layout.lua --lua-init=@%ROOT_FWD%lua/fake_split_handshake.lua"
call :youtube_ws_mode ws-chunk "--lua-desync=bounded_chunk_split:chunk_size=64:max_chunks=16" "--lua-init=@%ROOT_FWD%lua/bounded_chunk_split.lua"
call :youtube_ws_mode ws-tlsgen "--lua-desync=fake_tls_clienthello:blob=fake_tls:domain=www.google.com:fingerprint=chromium:kyber=1 --lua-desync=fake:blob=fake_tls:tcp_ts=-600000:repeats=2 --lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero" "--lua-init=@%ROOT_FWD%lua/tls_gen.lua"
if not exist "%YoutubeWSFile%" call :save_youtube_ws_settings
if /i "%YoutubeWSMode%"=="disabled" exit /b 0
set "YoutubeWSOptions=--wf-tcp-empty=1 --ipcache-hostname=1 --lua-init=@"%ROOT_FWD%lua/wssize-retry.lua""
if defined YoutubeWSExtra set "YoutubeWSOptions=%YoutubeWSOptions% %YoutubeWSExtra%"
set "YoutubeWSProfile=--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com --payload=all --lua-desync=wssize_first_retry --lua-desync=wssize_fixer:wsize=1:scale=1 --payload=tls_client_hello %YoutubeWSActions% --import=orch --new"
exit /b 0
:youtube_ws_mode
set /a YoutubeWSModeCount+=1
set "YoutubeWSMode%YoutubeWSModeCount%=%~1"
if /i not "%YoutubeWSRequestedMode%"=="%~1" (
if defined YoutubeWSMode exit /b 0
if /i not "%~1"=="disabled" exit /b 0
)
set "YoutubeWSMode=%~1"
set "YoutubeWSActions=%~2"
set "YoutubeWSExtra=%~3"
exit /b 0
:youtube_ws_switch
cls
echo.
echo   YouTube WS [!YoutubeWSMode!]
echo.
for /l %%N in (1,1,!YoutubeWSModeCount!) do echo   %%N. !YoutubeWSMode%%N!
echo   0. Back
echo.
set "YoutubeWSChoice="
set /p "YoutubeWSChoice=Select option (0-!YoutubeWSModeCount!, default: 0): "
set "YoutubeWSMode="
for /l %%N in (1,1,!YoutubeWSModeCount!) do if "!YoutubeWSChoice!"=="%%N" set "YoutubeWSMode=!YoutubeWSMode%%N!"
if not defined YoutubeWSMode goto strategies_menu
call :save_youtube_ws_settings
if errorlevel 1 (
echo Could not save the YouTube WS setting
) else (
echo Restart the strategy or reinstall the service to apply the change
)
pause
goto strategies_menu
:save_youtube_ws_settings
> "%YoutubeWSFile%" (echo mode=%YoutubeWSMode%) || exit /b 1
exit /b 0
:: DISCORD STRATEGY ======================
:discord_strategy_status
set "DiscordStrategyFile=%~dp0utils\discord_strategy.enabled"
set "DiscordStrategyRequestedMode="
set "DiscordStrategyMode="
set "DiscordStrategyModeCount=0"
set "DiscordStrategyActions="
for /f "tokens=2 delims==" %%A in ('findstr /i /r /x /c:"mode=[a-z][a-z0-9-]*" "%DiscordStrategyFile%" 2^>nul') do set "DiscordStrategyRequestedMode=%%A"
if not exist "%DiscordStrategyFile%" set "DiscordStrategyRequestedMode=discord-fakedsplit"
call :discord_strategy_mode discord-fakedsplit "--lua-desync=fakedsplit_disorder_safe:pos=1,sld+1,midsld+1,endhost-4:repeats=2:ip_id=zero:tcp_ts=-600000"
call :discord_strategy_mode discord-hs "--lua-desync=split_handshake:mode=sni:disorder=1"
call :discord_strategy_mode discord-fhs "--lua-desync=fake_split_handshake:mode=sni:fake_mode=len:disorder=1:fake_repeats=2:fake_ttl=8:ip_id=zero:tcp_ts=-600000"
call :discord_strategy_mode discord-chunk "--lua-desync=bounded_chunk_split:chunk_size=64:max_chunks=16"
if not exist "%DiscordStrategyFile%" call :save_discord_strategy_settings
exit /b 0
:discord_strategy_mode
set /a DiscordStrategyModeCount+=1
set "DiscordStrategyMode%DiscordStrategyModeCount%=%~1"
if /i not "%DiscordStrategyRequestedMode%"=="%~1" (
if defined DiscordStrategyMode exit /b 0
if /i not "%~1"=="discord-fakedsplit" exit /b 0
)
set "DiscordStrategyMode=%~1"
set "DiscordStrategyActions=%~2"
exit /b 0
:discord_strategy_switch
cls
echo.
echo   Discord Media [!DiscordStrategyMode!]
echo.
for /l %%N in (1,1,!DiscordStrategyModeCount!) do echo   %%N. !DiscordStrategyMode%%N!
echo   0. Back
echo.
set "DiscordStrategyChoice="
set /p "DiscordStrategyChoice=Select option (0-!DiscordStrategyModeCount!, default: 0): "
set "DiscordStrategyMode="
for /l %%N in (1,1,!DiscordStrategyModeCount!) do if "!DiscordStrategyChoice!"=="%%N" set "DiscordStrategyMode=!DiscordStrategyMode%%N!"
if not defined DiscordStrategyMode goto strategies_menu
call :save_discord_strategy_settings
if errorlevel 1 (
echo Could not save the Discord Strategy setting
) else (
echo Restart the strategy or reinstall the service to apply the change
)
pause
goto strategies_menu
:save_discord_strategy_settings
> "%DiscordStrategyFile%" (echo mode=%DiscordStrategyMode%) || exit /b 1
exit /b 0
:: X CDN / X MEDIA SEPARATE ZONES ========
:: XCDN = static twimg (pbs/abs/abs-0/ton/amp) via lists\list-x-cdn.txt.
:: XMEDIA = video.twimg.com via lists\list-x-media.txt (must NOT overlap CDN).
:: Each zone uses UNIQUE existing blobs so Replace Active Fakes slots map 1:1.
:: disabled = QUIC-only. non-disabled = TCP + QUIC.
:xcdn_status
set "XcdnFile=%~dp0utils\xcdn.enabled"
set "XcdnReq="
set "XcdnMode=fake"
for /f "tokens=2 delims==" %%A in ('findstr /i /r /x /c:"mode=[a-z][a-z0-9-]*" "%XcdnFile%" 2^>nul') do set "XcdnReq=%%A"
if /i "%XcdnReq%"=="disabled" set "XcdnMode=disabled"
if /i "%XcdnReq%"=="fake" set "XcdnMode=fake"
if /i "%XcdnReq%"=="fakedsplit" set "XcdnMode=fakedsplit"
if /i "%XcdnReq%"=="fsplit" set "XcdnMode=fsplit"
if /i "%XcdnReq%"=="disorder" set "XcdnMode=disorder"
if /i "%XcdnReq%"=="disorder2" set "XcdnMode=disorder2"
if /i "%XcdnReq%"=="chunk" set "XcdnMode=chunk"
if /i "%XcdnReq%"=="hs" set "XcdnMode=hs"
if /i "%XcdnReq%"=="fhs" set "XcdnMode=fhs"
call :xmode_actions %XcdnMode% cdn
set "XcdnActions=%TlsAct%"
set "XcdnProfile="
if /i not "%XcdnMode%"=="disabled" set "XcdnProfile=--name=XCDN --filter-tcp=80,443 --hostlist=%ROOT_FWD%lists/list-x-cdn.txt --import=h --payload=tls_client_hello %XcdnActions% --import=orch --new "
set "XcdnProfile=%XcdnProfile%--name=XCDN-Quic --filter-udp=443 --hostlist=%ROOT_FWD%lists/list-x-cdn.txt --import=h --payload=quic_initial --lua-desync=fake:blob=quic_steamcomm:repeats=6 --lua-desync=fake:blob=quic_5ka:repeats=1 --lua-desync=udplen:increment=32:min=1200:max=1300 --import=orch --new"
exit /b 0
:xmedia_status
set "XmediaFile=%~dp0utils\xmedia.enabled"
set "XmediaReq="
set "XmediaMode=disorder"
for /f "tokens=2 delims==" %%A in ('findstr /i /r /x /c:"mode=[a-z][a-z0-9-]*" "%XmediaFile%" 2^>nul') do set "XmediaReq=%%A"
if /i "%XmediaReq%"=="disabled" set "XmediaMode=disabled"
if /i "%XmediaReq%"=="fake" set "XmediaMode=fake"
if /i "%XmediaReq%"=="fakedsplit" set "XmediaMode=fakedsplit"
if /i "%XmediaReq%"=="fsplit" set "XmediaMode=fsplit"
if /i "%XmediaReq%"=="disorder" set "XmediaMode=disorder"
if /i "%XmediaReq%"=="disorder2" set "XmediaMode=disorder2"
if /i "%XmediaReq%"=="chunk" set "XmediaMode=chunk"
if /i "%XmediaReq%"=="hs" set "XmediaMode=hs"
if /i "%XmediaReq%"=="fhs" set "XmediaMode=fhs"
call :xmode_actions %XmediaMode% media
set "XmediaActions=%TlsAct%"
set "XmediaProfile="
if /i not "%XmediaMode%"=="disabled" set "XmediaProfile=--name=XMEDIA --filter-tcp=80,443 --hostlist=%ROOT_FWD%lists/list-x-media.txt --import=h --payload=tls_client_hello %XmediaActions% --import=orch --new "
set "XmediaProfile=%XmediaProfile%--name=XMEDIA-Quic --filter-udp=443 --hostlist=%ROOT_FWD%lists/list-x-media.txt --import=h --payload=quic_initial --lua-desync=fake:blob=quic_lemana:repeats=6 --lua-desync=fake:blob=quic_rutube:repeats=1 --lua-desync=udplen:increment=32:min=1200:max=1300 --import=orch --new"
exit /b 0
:xmode_actions
set "TlsAct="
set "XZone=%~2"
if /i "%~1"=="disabled" exit /b 0
if /i "%~1"=="fake" (
if /i "%XZone%"=="cdn" set "TlsAct=--lua-desync=fake:blob=stun2:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_sochi_park:tcp_ts=-600000:repeats=6"
if /i "%XZone%"=="media" set "TlsAct=--lua-desync=fake:blob=tls_awswaf:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_teamspeak:tcp_ts=-600000:repeats=6"
exit /b 0
)
if /i "%~1"=="fakedsplit" set "TlsAct=--lua-desync=fakedsplit_disorder_safe:pos=1,sld+1,midsld+1,endhost-4:repeats=2:ip_id=zero:tcp_ts=-600000"
if /i "%~1"=="fsplit" set "TlsAct=--lua-desync=fake_split_handshake:mode=sni:fake_mode=len:disorder=1:fake_repeats=2:fake_ttl=8:ip_id=zero:tcp_ts=-600000"
if /i "%~1"=="disorder" set "TlsAct=--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero"
if /i "%~1"=="disorder2" set "TlsAct=--lua-desync=multidisorder:pos=1,sld+2,midsld+2,endhost-3:ip_id=zero"
if /i "%~1"=="chunk" set "TlsAct=--lua-desync=bounded_chunk_split:chunk_size=64:max_chunks=16"
if /i "%~1"=="hs" set "TlsAct=--lua-desync=split_handshake:mode=sni:disorder=1"
if /i "%~1"=="fhs" set "TlsAct=--lua-desync=fake_split_handshake:mode=sni:fake_mode=len:disorder=1:fake_repeats=2:fake_ttl=8:ip_id=zero:tcp_ts=-600000"
if not defined TlsAct set "TlsAct=--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero"
exit /b 0
:xcdn_switch
cls
call :xcdn_status
echo.
echo   X CDN static - pbs/abs/abs-0/ton/amp.twimg.com [!XcdnMode!]
echo.
echo   1. disabled       QUIC bypass only, no TCP ClientHello desync
echo   2. fake           static fakes (stun2 + tls_sochi_park)
echo   3. fakedsplit     disorder split with safe positions
echo   4. fsplit         fake split handshake
echo   5. disorder       multidisorder split, no SNI rewrite
echo   6. disorder2      multidisorder, deeper positions
echo   7. chunk          bounded chunk split
echo   8. hs             structural split by SNI
echo   9. fhs            fake split handshake by SNI
echo   0. Back
echo.
echo   Zones read lists\list-x-cdn.txt. Keep those domains OUT of
echo   list-general-user.txt and place XCDN profiles BEFORE Domain TLS/Quic.
echo.
set "XcdnChoice="
set /p "XcdnChoice=Select option (0-9, default: 0): "
if not defined XcdnChoice exit /b 0
if "!XcdnChoice!"=="0" exit /b 0
set "XcdnNew="
if "!XcdnChoice!"=="1" set "XcdnNew=disabled"
if "!XcdnChoice!"=="2" set "XcdnNew=fake"
if "!XcdnChoice!"=="3" set "XcdnNew=fakedsplit"
if "!XcdnChoice!"=="4" set "XcdnNew=fsplit"
if "!XcdnChoice!"=="5" set "XcdnNew=disorder"
if "!XcdnChoice!"=="6" set "XcdnNew=disorder2"
if "!XcdnChoice!"=="7" set "XcdnNew=chunk"
if "!XcdnChoice!"=="8" set "XcdnNew=hs"
if "!XcdnChoice!"=="9" set "XcdnNew=fhs"
if not defined XcdnNew exit /b 0
> "%XcdnFile%" (echo mode=%XcdnNew%) || exit /b 1
echo Restart the strategy or reinstall the service to apply the change
pause
exit /b 0
:xmedia_switch
cls
call :xmedia_status
echo.
echo   X Media video - video.twimg.com [!XmediaMode!]
echo.
echo   1. disabled       QUIC bypass only, no TCP ClientHello desync
echo   2. fake           static fakes (tls_awswaf + tls_teamspeak)
echo   3. fakedsplit     disorder split with safe positions
echo   4. fsplit         fake split handshake
echo   5. disorder       multidisorder split, default stream-safe
echo   6. disorder2      multidisorder, deeper positions
echo   7. chunk          bounded chunk split
echo   8. hs             structural split by SNI
echo   9. fhs            fake split handshake by SNI
echo   0. Back
echo.
echo   Zones read lists\list-x-media.txt (must be ONLY video.twimg.com,
echo   no overlap with list-x-cdn.txt). Keep it OUT of list-general-user.txt.
echo.
set "XmediaChoice="
set /p "XmediaChoice=Select option (0-9, default: 0): "
if not defined XmediaChoice exit /b 0
if "!XmediaChoice!"=="0" exit /b 0
set "XmediaNew="
if "!XmediaChoice!"=="1" set "XmediaNew=disabled"
if "!XmediaChoice!"=="2" set "XmediaNew=fake"
if "!XmediaChoice!"=="3" set "XmediaNew=fakedsplit"
if "!XmediaChoice!"=="4" set "XmediaNew=fsplit"
if "!XmediaChoice!"=="5" set "XmediaNew=disorder"
if "!XmediaChoice!"=="6" set "XmediaNew=disorder2"
if "!XmediaChoice!"=="7" set "XmediaNew=chunk"
if "!XmediaChoice!"=="8" set "XmediaNew=hs"
if "!XmediaChoice!"=="9" set "XmediaNew=fhs"
if not defined XmediaNew exit /b 0
> "%XmediaFile%" (echo mode=%XmediaNew%) || exit /b 1
echo Restart the strategy or reinstall the service to apply the change
pause
exit /b 0
:: TLS GROUP PICKERS ====================
:tls_status_domain
set "TlsMode_domain=tls-fake"
set "TlsReq="
for /f "tokens=2 delims==" %%A in ('findstr /i /r /x /c:"mode=[a-z][a-z0-9-]*" "%~dp0utils\tls_domain.enabled" 2^>nul') do set "TlsReq=%%A"
if /i "%TlsReq%"=="tls-fakedsplit" set "TlsMode_domain=tls-fakedsplit"
if /i "%TlsReq%"=="tls-split" set "TlsMode_domain=tls-split"
if /i "%TlsReq%"=="tls-fsplit" set "TlsMode_domain=tls-fsplit"
exit /b
:tls_status_ip
set "TlsMode_ip=tls-fake"
set "TlsReq="
for /f "tokens=2 delims==" %%A in ('findstr /i /r /x /c:"mode=[a-z][a-z0-9-]*" "%~dp0utils\tls_ip.enabled" 2^>nul') do set "TlsReq=%%A"
if /i "%TlsReq%"=="tls-fakedsplit" set "TlsMode_ip=tls-fakedsplit"
if /i "%TlsReq%"=="tls-split" set "TlsMode_ip=tls-split"
if /i "%TlsReq%"=="tls-fsplit" set "TlsMode_ip=tls-fsplit"
exit /b
:tls_status_twitter
set "TlsMode_twitter=tls-fake"
set "TlsReq="
for /f "tokens=2 delims==" %%A in ('findstr /i /r /x /c:"mode=[a-z][a-z0-9-]*" "%~dp0utils\tls_twitter.enabled" 2^>nul') do set "TlsReq=%%A"
if /i "%TlsReq%"=="tls-fakedsplit" set "TlsMode_twitter=tls-fakedsplit"
if /i "%TlsReq%"=="tls-split" set "TlsMode_twitter=tls-split"
if /i "%TlsReq%"=="tls-fsplit" set "TlsMode_twitter=tls-fsplit"
exit /b
:tls_pick
set "TlsPicked=%~2"
set "TlsPickChoice="
cls
echo.
echo   %~1 strategy [%~2]
echo.
echo   1. tls-fake        static fakes, current default behaviour
echo   2. tls-fakedsplit  disorder split with twin fakes
echo   3. tls-split       structural split, no fakes
echo   4. tls-fsplit      structural split with poisoned fakes
echo   0. Back
echo.
set /p "TlsPickChoice=Select option (0-4, default: 0): "
if not defined TlsPickChoice exit /b 0
if "!TlsPickChoice!"=="0" exit /b 0
if "!TlsPickChoice!"=="1" set "TlsPicked=tls-fake"
if "!TlsPickChoice!"=="2" set "TlsPicked=tls-fakedsplit"
if "!TlsPickChoice!"=="3" set "TlsPicked=tls-split"
if "!TlsPickChoice!"=="4" set "TlsPicked=tls-fsplit"
> "%~dp0utils\tls_%~1.enabled" echo mode=!TlsPicked!
echo Restart the strategy or reinstall the service to apply the change
pause
exit /b 0
:tls_mode_actions
set "TlsAct="
if /i "%~1"=="tls-fake" set "TlsAct=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
if /i "%~1"=="tls-fakedsplit" set "TlsAct=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fakedsplit_disorder_safe:pos=1,sld+1,midsld+1,endhost-4:repeats=2:ip_id=zero:tcp_ts=-600000 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
if /i "%~1"=="tls-split" set "TlsAct=--lua-desync=split_handshake:mode=sni:disorder=1 --payload=http_req --lua-desync=split_handshake:mode=sni:disorder=1"
if /i "%~1"=="tls-fsplit" set "TlsAct=--lua-desync=fake_split_handshake:mode=sni:fake_mode=len:disorder=1:fake_repeats=2:fake_ttl=8:ip_id=zero:tcp_ts=-600000 --payload=http_req --lua-desync=fake_split_handshake:mode=sni:fake_mode=len:disorder=1:fake_repeats=2:fake_ttl=8:ip_id=zero:tcp_ts=-600000"
exit /b 0
:tls_apply
call :tls_mode_actions %TlsMode_domain%
set "DomainTlsActions=%TlsAct%"
call :tls_mode_actions %TlsMode_ip%
set "IpTlsActions=%TlsAct%"
set "TwitterPayload=--payload=tls_client_hello"
set "TwitterActions="
if /i "%TlsMode_twitter%"=="tls-fake" set "TwitterActions=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
if /i "%TlsMode_twitter%"=="tls-fakedsplit" set "TwitterActions=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fakedsplit_disorder_safe:pos=1,sld+1,midsld+1,endhost-4:repeats=2:ip_id=zero:tcp_ts=-600000 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
if /i "%TlsMode_twitter%"=="tls-split" set "TwitterPayload=--payload=tls_client_hello,http_req"
if /i "%TlsMode_twitter%"=="tls-split" set "TwitterActions=--lua-desync=split_handshake:mode=sni:disorder=1"
if /i "%TlsMode_twitter%"=="tls-fsplit" set "TwitterPayload=--payload=tls_client_hello,http_req"
if /i "%TlsMode_twitter%"=="tls-fsplit" set "TwitterActions=--lua-desync=fake_split_handshake:mode=sni:fake_mode=len:disorder=1:fake_repeats=2:fake_ttl=8:ip_id=zero:tcp_ts=-600000"
exit /b 0
:: CHECK UPDATES SWITCH =================
:check_updates_switch_status
chcp 437 > nul < nul
set "checkUpdatesFlag=%~dp0utils\check_updates.enabled"
if exist "%checkUpdatesFlag%" (
set "CheckUpdatesStatus=enabled"
) else (
set "CheckUpdatesStatus=disabled"
)
exit /b
:check_updates_switch
chcp 437 > nul < nul
cls
if not exist "%checkUpdatesFlag%" (
echo Enabling check updates...
echo ENABLED > "%checkUpdatesFlag%"
) else (
echo Disabling check updates...
del /f /q "%checkUpdatesFlag%"
)
pause
goto menu
:: REPLACE ACTIVE FAKES =================
:: Slots 1-2: ACTIVE_* copies (Discord/Game UDP).
:: Slots 3-6: X CDN zone (lists\list-x-cdn.txt) - unique existing blobs.
:: Slots 7-10: X Media zone (lists\list-x-media.txt) - unique existing blobs.
:: Each slot writes a UNIQUE .bin, so CDN and Media never interfere.
:: Applies after service reinstall.
:replace_active_fakes
chcp 437 > nul < nul
cls
set "BIN_PATH=%~dp0bin\"
set "fake_count=0"
set "discord_hash="
set "game_hash="
set "cdn_t1_hash="
set "cdn_t2_hash="
set "cdn_q1_hash="
set "cdn_q2_hash="
set "med_t1_hash="
set "med_t2_hash="
set "med_q1_hash="
set "med_q2_hash="
set "current_discord_fake=not found"
set "current_game_fake=not found"
set "current_cdn_t1=stun2"
set "current_cdn_t2=tls_clienthello_sochi_park"
set "current_cdn_q1=quic_initial_steamcommunity_com"
set "current_cdn_q2=quic_initial_5ka_ru"
set "current_med_t1=tls_clienthello_awswaf_com"
set "current_med_t2=tls_clienthello_teamspeak_com"
set "current_med_q1=quic_initial_lemana_pro"
set "current_med_q2=quic_initial_rutube_ru"
if not exist "%BIN_PATH%" (
echo Error: bin folder not found.
pause
goto menu
)
pushd "%BIN_PATH%"
for /f "tokens=1,2,3 delims=|" %%A in ('powershell -NoProfile -Command "foreach ($item in @(@{Name='ACTIVE_DISCORD_UDP.bin'; Label='ACTIVE_DISCORD'},@{Name='ACTIVE_GAME_UDP.bin'; Label='ACTIVE_GAME'},@{Name='stun2.bin'; Label='CDN_T1'},@{Name='tls_clienthello_sochi_park.bin'; Label='CDN_T2'},@{Name='quic_initial_steamcommunity_com.bin'; Label='CDN_Q1'},@{Name='quic_initial_5ka_ru.bin'; Label='CDN_Q2'},@{Name='tls_clienthello_awswaf_com.bin'; Label='MED_T1'},@{Name='tls_clienthello_teamspeak_com.bin'; Label='MED_T2'},@{Name='quic_initial_lemana_pro.bin'; Label='MED_Q1'},@{Name='quic_initial_rutube_ru.bin'; Label='MED_Q2'})) { if (Test-Path -LiteralPath $item.Name) { Write-Output ($item.Label + [char]124 + $item.Label + [char]124 + (Get-FileHash -LiteralPath $item.Name -Algorithm SHA256).Hash) } }; $files = @(Get-ChildItem -LiteralPath . -File -Filter '*.bin'); foreach ($file in $files) { if ($file.BaseName -notlike 'ACTIVE_*') { Write-Output ('FAKE' + [char]124 + $file.BaseName + [char]124 + (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash) } }"') do (
if "%%A"=="ACTIVE_DISCORD" (
set "discord_hash=%%C"
) else if "%%A"=="ACTIVE_GAME" (
set "game_hash=%%C"
) else if "%%A"=="CDN_T1" (
set "cdn_t1_hash=%%C"
) else if "%%A"=="CDN_T2" (
set "cdn_t2_hash=%%C"
) else if "%%A"=="CDN_Q1" (
set "cdn_q1_hash=%%C"
) else if "%%A"=="CDN_Q2" (
set "cdn_q2_hash=%%C"
) else if "%%A"=="MED_T1" (
set "med_t1_hash=%%C"
) else if "%%A"=="MED_T2" (
set "med_t2_hash=%%C"
) else if "%%A"=="MED_Q1" (
set "med_q1_hash=%%C"
) else if "%%A"=="MED_Q2" (
set "med_q2_hash=%%C"
) else if "%%A"=="FAKE" (
set /a fake_count+=1
set "fake_file!fake_count!=%BIN_PATH%%%B.bin"
set "fake_name!fake_count!=%%B"
set "fake_hash!fake_count!=%%C"
)
)
popd
if !fake_count! EQU 0 (
echo No .bin files were found in the bin folder.
pause
goto menu
)
for /l %%N in (1,1,!fake_count!) do (
if defined discord_hash if /i "!fake_hash%%N!"=="!discord_hash!" set "current_discord_fake=!fake_name%%N!"
if defined game_hash if /i "!fake_hash%%N!"=="!game_hash!" set "current_game_fake=!fake_name%%N!"
if defined cdn_t1_hash if /i "!fake_hash%%N!"=="!cdn_t1_hash!" if /i not "!fake_name%%N!"=="stun2" set "current_cdn_t1=!fake_name%%N!"
if defined cdn_t2_hash if /i "!fake_hash%%N!"=="!cdn_t2_hash!" if /i not "!fake_name%%N!"=="tls_clienthello_sochi_park" set "current_cdn_t2=!fake_name%%N!"
if defined cdn_q1_hash if /i "!fake_hash%%N!"=="!cdn_q1_hash!" if /i not "!fake_name%%N!"=="quic_initial_steamcommunity_com" set "current_cdn_q1=!fake_name%%N!"
if defined cdn_q2_hash if /i "!fake_hash%%N!"=="!cdn_q2_hash!" if /i not "!fake_name%%N!"=="quic_initial_5ka_ru" set "current_cdn_q2=!fake_name%%N!"
if defined med_t1_hash if /i "!fake_hash%%N!"=="!med_t1_hash!" if /i not "!fake_name%%N!"=="tls_clienthello_awswaf_com" set "current_med_t1=!fake_name%%N!"
if defined med_t2_hash if /i "!fake_hash%%N!"=="!med_t2_hash!" if /i not "!fake_name%%N!"=="tls_clienthello_teamspeak_com" set "current_med_t2=!fake_name%%N!"
if defined med_q1_hash if /i "!fake_hash%%N!"=="!med_q1_hash!" if /i not "!fake_name%%N!"=="quic_initial_lemana_pro" set "current_med_q1=!fake_name%%N!"
if defined med_q2_hash if /i "!fake_hash%%N!"=="!med_q2_hash!" if /i not "!fake_name%%N!"=="quic_initial_rutube_ru" set "current_med_q2=!fake_name%%N!"
)
:replace_active_fakes_prompt
echo.
echo Enter the fake type number and the fake file number to replace it with.
echo Example: 1 4 replaces Discord UDP with fake file number 4
echo          3 14 replaces X CDN TLS 1 with fake file number 14
echo.
echo   Zones follow lists\list-x-cdn.txt and lists\list-x-media.txt.
echo   Each slot writes a UNIQUE .bin, so CDN and Media do not interfere.
echo   Changes apply after service reinstall.
echo.
echo   ----------------------------------------
echo.
echo Fake types:
echo   1.  Discord UDP            current: !current_discord_fake!
echo   2.  GameFilter UDP         current: !current_game_fake!
echo   3.  X CDN TLS 1            current: !current_cdn_t1!
echo   4.  X CDN TLS 2            current: !current_cdn_t2!
echo   5.  X CDN QUIC 1           current: !current_cdn_q1!
echo   6.  X CDN QUIC 2           current: !current_cdn_q2!
echo   7.  X Media TLS 1          current: !current_med_t1!
echo   8.  X Media TLS 2          current: !current_med_t2!
echo   9.  X Media QUIC 1         current: !current_med_q1!
echo   10. X Media QUIC 2         current: !current_med_q2!
echo.
echo Fake files:
for /l %%N in (1,1,!fake_count!) do echo   %%N. !fake_name%%N!
echo.
echo   0. Back, or press Enter
echo.
set "replace_choice="
set /p "replace_choice=Enter choice: "
if not defined replace_choice goto menu
if "!replace_choice!"=="0" goto menu
set "active_file="
set "fake_type="
set "fake_number="
for /f "tokens=1,2" %%A in ("!replace_choice!") do (
set "fake_type=%%A"
set "fake_number=%%B"
)
if "!fake_type!"=="1"  set "active_file=%BIN_PATH%ACTIVE_DISCORD_UDP.bin"
if "!fake_type!"=="2"  set "active_file=%BIN_PATH%ACTIVE_GAME_UDP.bin"
if "!fake_type!"=="3"  set "active_file=%BIN_PATH%stun2.bin"
if "!fake_type!"=="4"  set "active_file=%BIN_PATH%tls_clienthello_sochi_park.bin"
if "!fake_type!"=="5"  set "active_file=%BIN_PATH%quic_initial_steamcommunity_com.bin"
if "!fake_type!"=="6"  set "active_file=%BIN_PATH%quic_initial_5ka_ru.bin"
if "!fake_type!"=="7"  set "active_file=%BIN_PATH%tls_clienthello_awswaf_com.bin"
if "!fake_type!"=="8"  set "active_file=%BIN_PATH%tls_clienthello_teamspeak_com.bin"
if "!fake_type!"=="9"  set "active_file=%BIN_PATH%quic_initial_lemana_pro.bin"
if "!fake_type!"=="10" set "active_file=%BIN_PATH%quic_initial_rutube_ru.bin"
if not defined active_file (
echo Invalid fake type.
pause
cls
goto replace_active_fakes_prompt
)
set "source_file="
for /l %%N in (1,1,!fake_count!) do if "%%N"=="!fake_number!" set "source_file=!fake_file%%N!"
if not defined source_file (
echo Invalid fake file number.
pause
cls
goto replace_active_fakes_prompt
)
if /i "!active_file!"=="!source_file!" (
echo Error: target and source are the same file. Choose another fake file.
pause
cls
goto replace_active_fakes_prompt
)
if not exist "!source_file!" (
echo Error: source file does not exist. Nothing was changed.
pause
cls
goto replace_active_fakes_prompt
)
for %%S in ("!source_file!") do if %%~zS EQU 0 (
echo Error: source file is empty. Nothing was changed.
pause
cls
goto replace_active_fakes_prompt
)
copy /y "!source_file!" "!active_file!" >nul
if errorlevel 1 (
echo Failed to replace. Target file was left intact (service may still hold it; use Remove Services first).
pause
cls
goto replace_active_fakes_prompt
)
for %%T in ("!active_file!") do if %%~zT EQU 0 (
echo Warning: target became empty after copy. Restore bin from release.
pause
cls
goto replace_active_fakes_prompt
)
echo Active fake file replaced successfully.
echo Remember to reinstall the service for changes to take effect.
for /l %%N in (1,1,!fake_count!) do if "%%N"=="!fake_number!" (
if "!fake_type!"=="1"  set "current_discord_fake=!fake_name%%N!"
if "!fake_type!"=="2"  set "current_game_fake=!fake_name%%N!"
if "!fake_type!"=="3"  set "current_cdn_t1=!fake_name%%N!"
if "!fake_type!"=="4"  set "current_cdn_t2=!fake_name%%N!"
if "!fake_type!"=="5"  set "current_cdn_q1=!fake_name%%N!"
if "!fake_type!"=="6"  set "current_cdn_q2=!fake_name%%N!"
if "!fake_type!"=="7"  set "current_med_t1=!fake_name%%N!"
if "!fake_type!"=="8"  set "current_med_t2=!fake_name%%N!"
if "!fake_type!"=="9"  set "current_med_q1=!fake_name%%N!"
if "!fake_type!"=="10" set "current_med_q2=!fake_name%%N!"
)
pause
cls
goto replace_active_fakes_prompt
:: IPSET SWITCH =======================
:ipset_switch_status
chcp 437 > nul < nul
set "listFile=%~dp0lists\ipset-all.txt"
for /f %%i in ('type "%listFile%" 2^>nul ^| find /c /v ""') do set "lineCount=%%i"
if !lineCount!==0 (
set "IPsetStatus=any"
) else (
findstr /C:"203.0.113.113/32" "%listFile%" >nul
if !errorlevel!==0 (
set "IPsetStatus=none"
) else (
set "IPsetStatus=loaded"
)
)
exit /b
:ipset_switch
chcp 437 > nul < nul
cls
set "listFile=%~dp0lists\ipset-all.txt"
set "backupFile=%listFile%.backup"
if "%IPsetStatus%"=="loaded" (
echo Switching to none mode...
if not exist "%backupFile%" (
ren "%listFile%" "ipset-all.txt.backup"
) else (
del /f /q "%backupFile%"
ren "%listFile%" "ipset-all.txt.backup"
)
>"%listFile%" (
echo 203.0.113.113/32
)
) else if "%IPsetStatus%"=="none" (
echo Switching to any mode...
>"%listFile%" (
rem Creating empty file
)
) else if "%IPsetStatus%"=="any" (
echo Switching to loaded mode...
if exist "%backupFile%" (
del /f /q "%listFile%"
ren "%backupFile%" "ipset-all.txt"
) else (
echo Error: no backup to restore. Update list from service menu first
pause
goto menu
)
)
pause
goto menu
:: IPSET UPDATE =======================
:ipset_update
chcp 437 > nul < nul
cls
set "listFile=%~dp0lists\ipset-all.txt"
set "url=https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/ipset-service.txt"
call :ipset_switch_status
if /i not "!IPsetStatus!"=="loaded" (
call :PrintYellow "[WARNING] A successful update will reset the IPSet filter from '!IPsetStatus!' to 'loaded'."
)
echo Updating ipset-all...
if exist "%SystemRoot%\System32\curl.exe" (
curl --version | find "libcurl/7"
if !errorlevel!==0 (
curl --ssl-no-revoke -L -f -o "%listFile%" "%url%"
) else (
curl --ssl-revoke-best-effort -L -f -o "%listFile%" "%url%"
)
) else (
powershell -NoProfile -Command ^
"$url = '%url%';" ^
"$out = '%listFile%';" ^
"$dir = Split-Path -Parent $out;" ^
"if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null };" ^
"$res = Invoke-WebRequest -Uri $url -TimeoutSec 10 -UseBasicParsing;" ^
"if ($res.StatusCode -eq 200) { $res.Content | Out-File -FilePath $out -Encoding UTF8 } else { exit 1 }"
)
echo Finished
pause
goto menu
:: HOSTS UPDATE =======================
:hosts_update
chcp 437 > nul < nul
cls
set "hostsFile=%SystemRoot%\System32\drivers\etc\hosts"
set "hostsUrl=https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/hosts"
set "tempFile=%TEMP%\zapret_hosts.txt"
set "needsUpdate=0"
set "cacheBuster=%RANDOM%%RANDOM%%RANDOM%"
set "requestUrl=%hostsUrl%?t=%cacheBuster%"
echo Checking hosts file...
if exist "%SystemRoot%\System32\curl.exe" (
curl -L -s -f -o "%tempFile%" "%requestUrl%"
) else (
powershell -NoProfile -Command ^
"$url = '%requestUrl%';" ^
"$out = '%tempFile%';" ^
"$res = Invoke-WebRequest -Uri $url -TimeoutSec 10 -UseBasicParsing;" ^
"if ($res.StatusCode -eq 200) { $res.Content | Out-File -FilePath $out -Encoding UTF8 } else { exit 1 }"
)
if not exist "%tempFile%" (
call :PrintRed "Failed to download hosts file from repository"
call :PrintYellow "Copy hosts file manually from %hostsUrl%"
pause
goto menu
)
set "firstLine="
set "lastLine="
for /f "usebackq delims=" %%a in ("%tempFile%") do (
if not defined firstLine (
set "firstLine=%%a"
)
set "lastLine=%%a"
)
findstr /C:"!firstLine!" "%hostsFile%" >nul 2>&1
if !errorlevel! neq 0 (
echo First line from repository not found in hosts file
set "needsUpdate=1"
)
findstr /C:"!lastLine!" "%hostsFile%" >nul 2>&1
if !errorlevel! neq 0 (
echo Last line from repository not found in hosts file
set "needsUpdate=1"
)
if "%needsUpdate%"=="1" (
echo:
call :PrintYellow "Hosts file needs to be updated"
call :PrintYellow "Please manually copy the content from the downloaded file to your hosts file"
start notepad "%tempFile%"
explorer /select,"%hostsFile%"
) else (
call :PrintGreen "Hosts file is up to date"
if exist "%tempFile%" del /f /q "%tempFile%"
)
echo:
pause
goto menu
:: RUN TESTS =============================
:run_tests
chcp 437 >nul <nul
cls
powershell -NoProfile -Command "if ($PSVersionTable -and $PSVersionTable.PSVersion -and $PSVersionTable.PSVersion.Major -ge 3) { exit 0 } else { exit 1 }" >nul 2>&1
if %errorLevel% neq 0 (
echo PowerShell 3.0 or newer is required.
echo Please upgrade PowerShell and rerun this script.
echo.
pause
goto menu
)
echo Starting configuration tests in PowerShell window...
echo.
start "" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0utils\test zapret.ps1"
pause
goto menu
:: Get strategy name
:get_strategy_name
set "CurrentStrategy="
for /f "tokens=2*" %%A in ('reg query "HKLM\System\CurrentControlSet\Services\zapret" /v zapret-discord-youtube 2^>nul') do set "CurrentStrategy=Strategy: %%B"
exit /b
:: Utility functions
:clear_discord_cache
setlocal EnableDelayedExpansion
set "discordProcess=%~1"
set "discordName=%~2"
set "discordCacheDir=%~3"
tasklist /FI "IMAGENAME eq !discordProcess!" 2>nul | findstr /I /C:"!discordProcess!" >nul
if !errorlevel! equ 0 (
echo !discordName! is running, closing...
taskkill /IM "!discordProcess!" /F >nul 2>&1
if !errorlevel! equ 0 (
call :PrintGreen "!discordName! was successfully closed"
) else (
call :PrintRed "Unable to close !discordName!"
)
)
if exist "!discordCacheDir!\" (
for %%d in ("Cache" "Code Cache" "GPUCache") do (
set "dirPath=!discordCacheDir!\%%~d"
if exist "!dirPath!\" (
rd /s /q "!dirPath!" >nul 2>&1
if exist "!dirPath!\" (
call :PrintRed "Failed to delete !dirPath!"
) else (
call :PrintGreen "Successfully deleted !dirPath!"
)
) else (
call :PrintRed "!dirPath! does not exist"
)
)
)
endlocal
exit /b
:PrintGreen
powershell -NoProfile -Command "Write-Host \"%~1\" -ForegroundColor Green"
exit /b
:PrintRed
powershell -NoProfile -Command "Write-Host \"%~1\" -ForegroundColor Red"
exit /b
:PrintYellow
powershell -NoProfile -Command "Write-Host \"%~1\" -ForegroundColor Yellow"
exit /b
:check_command
where %1 >nul 2>&1
if %errorLevel% neq 0 (
echo [ERROR] %1 not found in PATH
echo Fix your PATH variable with instructions here https://github.com/Flowseal/zapret-discord-youtube/issues/7490
pause
exit /b 1
)
exit /b 0
:check_extracted
set "extracted=1"
if not exist "%~dp0bin\" set "extracted=0"
if "%extracted%"=="0" (
echo Zapret must be extracted from archive first or bin folder not found for some reason
pause
exit
)
exit /b 0
:: SERVICE CONTROL HELPERS =============
:svc_query
set "Q_NAME=%~1"
set "SERVICE_STATE="
set "SVC_QUERY_RC=2"
set "SVC_QUERY_TMP=%TEMP%\zapret_svc_query_%RANDOM%.tmp"
set "Q_ATTEMPT=0"
:svc_query_retry
set /a Q_ATTEMPT+=1
sc query "!Q_NAME!" > "!SVC_QUERY_TMP!" 2>nul
set "Q_RC=!errorlevel!"
if "!Q_RC!"=="0" goto svc_query_parse
if "!Q_RC!"=="1060" (
del /f /q "!SVC_QUERY_TMP!" >nul 2>&1
set "SVC_QUERY_RC=1"
exit /b 1
)
if !Q_ATTEMPT! LSS 3 (
ping -n 2 127.0.0.1 >nul
goto svc_query_retry
)
del /f /q "!SVC_QUERY_TMP!" >nul 2>&1
set "SVC_QUERY_RC=2"
exit /b 2
:svc_query_parse
for /f "usebackq tokens=1-3 delims=: " %%A in ("!SVC_QUERY_TMP!") do if /i "%%A"=="STATE" set "SERVICE_STATE=%%C"
del /f /q "!SVC_QUERY_TMP!" >nul 2>&1
if defined SERVICE_STATE (
set "SVC_QUERY_RC=0"
exit /b 0
)
set "SVC_QUERY_RC=2"
exit /b 2
:svc_wait
set "W_NAME=%~1"
set "W_TARGET=%~2"
set /a W_SECONDS=%~3
if !W_SECONDS! LSS 1 set "W_SECONDS=1"
for /l %%T in (1,1,!W_SECONDS!) do (
call :svc_query "!W_NAME!"
if "!SVC_QUERY_RC!"=="2" exit /b 2
if /i "!W_TARGET!"=="ABSENT" (
if "!SVC_QUERY_RC!"=="1" exit /b 0
) else (
if "!SVC_QUERY_RC!"=="0" if /i "!SERVICE_STATE!"=="!W_TARGET!" exit /b 0
if /i "!W_TARGET!"=="STOPPED" if "!SVC_QUERY_RC!"=="1" exit /b 0
)
ping -n 2 127.0.0.1 >nul
)
call :svc_query "!W_NAME!"
if "!SVC_QUERY_RC!"=="2" exit /b 2
if /i "!W_TARGET!"=="ABSENT" (
if "!SVC_QUERY_RC!"=="1" exit /b 0
) else (
if "!SVC_QUERY_RC!"=="0" if /i "!SERVICE_STATE!"=="!W_TARGET!" exit /b 0
if /i "!W_TARGET!"=="STOPPED" if "!SVC_QUERY_RC!"=="1" exit /b 0
)
exit /b 1
:svc_stop
set "STOP_NAME=%~1"
call :svc_query "!STOP_NAME!"
if "!SVC_QUERY_RC!"=="1" exit /b 0
if "!SVC_QUERY_RC!"=="2" exit /b 2
if /i "!SERVICE_STATE!"=="STOPPED" exit /b 0
echo Stopping service "!STOP_NAME!"...
sc stop "!STOP_NAME!" >nul 2>&1
call :svc_wait "!STOP_NAME!" STOPPED 15
if not errorlevel 1 exit /b 0
if errorlevel 2 exit /b 2
echo [WARN] Service did not stop in time. Stopping local winws processes...
call :svc_kill_local
call :svc_wait "!STOP_NAME!" STOPPED 10
if not errorlevel 1 exit /b 0
exit /b 1
:svc_delete
set "DEL_NAME=%~1"
call :svc_query "!DEL_NAME!"
if "!SVC_QUERY_RC!"=="1" exit /b 0
if "!SVC_QUERY_RC!"=="2" exit /b 2
sc delete "!DEL_NAME!" >nul 2>&1
call :svc_wait "!DEL_NAME!" ABSENT 15
if not errorlevel 1 exit /b 0
exit /b 1
:svc_kill_local
if not defined BIN_PATH set "BIN_PATH=%~dp0bin\"
set "ZAPRET_BIN=!BIN_PATH!"
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { $b=$env:ZAPRET_BIN; Get-Process -Name winws2,winws -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($b,[StringComparison]::OrdinalIgnoreCase) } | Stop-Process -Force -ErrorAction SilentlyContinue } catch { }; exit 0" >nul 2>&1
if errorlevel 1 (
taskkill /IM winws2.exe /F >nul 2>&1
taskkill /IM winws.exe /F >nul 2>&1
)
exit /b 0
:cleanup_windivert
tasklist | findstr /I /L /C:"winws.exe" /C:"winws2.exe" >nul
if !errorlevel!==0 (
echo [INFO] Another winws process is still running.
echo Skipping WinDivert cleanup to avoid interrupting another installation.
exit /b 1
)
call :svc_query "WinDivert"
if "!SVC_QUERY_RC!"=="0" (
sc stop "WinDivert" >nul 2>&1
call :svc_wait "WinDivert" STOPPED 5
sc delete "WinDivert" >nul 2>&1
call :svc_wait "WinDivert" ABSENT 5
)
sc stop "WinDivert14" >nul 2>&1
sc delete "WinDivert14" >nul 2>&1
call :svc_wait "WinDivert14" ABSENT 5
call :svc_query "WinDivert"
if "!SVC_QUERY_RC!"=="0" (
echo [WARN] WinDivert is still present after cleanup.
echo Reboot Windows and try again.
exit /b 2
)
call :svc_query "WinDivert14"
if "!SVC_QUERY_RC!"=="0" (
echo [WARN] WinDivert14 is still present after cleanup.
echo Reboot Windows and try again.
exit /b 2
)
exit /b 0
:: ORCHESTRATION ==========================================
:orchestration_status
set "OrchestrationFile=%~dp0utils\orchestration.enabled"
set "OrchestrationMode=disabled"
if not exist "%OrchestrationFile%" exit /b 0
set "OrchestrationLine="
set /p "OrchestrationLine="<"%OrchestrationFile%"
if /i "%OrchestrationLine%"=="mode=circular" set "OrchestrationMode=circular"
if /i "%OrchestrationLine%"=="mode=condition" set "OrchestrationMode=condition"
if /i "%OrchestrationLine%"=="mode=per_instance_condition" set "OrchestrationMode=per_instance_condition"
if /i "%OrchestrationLine%"=="mode=stopif" set "OrchestrationMode=stopif"
if /i "%OrchestrationLine%"=="mode=repeater" set "OrchestrationMode=repeater"
exit /b 0
:orchestration_apply
call :orchestration_status
set "OrchChain=--payload=tls_client_hello --lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6:strategy=1:cond=cond_true --lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6:strategy=1:cond=cond_true --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6:strategy=1:cond=cond_true --payload=tls_client_hello --lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6:strategy=2:cond=cond_true --lua-desync=fakedsplit_disorder_safe:pos=1,sld+1,midsld+1,endhost-4:repeats=2:ip_id=zero:tcp_ts=-600000:strategy=2:cond=cond_true --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6:strategy=2:cond=cond_true --payload=tls_client_hello,http_req --lua-desync=split_handshake:mode=sni:disorder=1:strategy=3:cond=cond_true --lua-desync=fake_split_handshake:mode=sni:fake_mode=len:disorder=1:fake_repeats=2:fake_ttl=8:ip_id=zero:tcp_ts=-600000:strategy=4:cond=cond_true"
set "OrchestrationWFIn="
set "OrchestrationTemplate=--template=orch --new"
if /i "%OrchestrationMode%"=="circular" set "OrchestrationTemplate=--template=orch --out-range=-s34228 --in-range=-s5556 --lua-desync=circular:fails=3:time=60 --in-range=x %OrchChain% --new"
if /i "%OrchestrationMode%"=="circular" set "OrchestrationWFIn=--wf-tcp-in=80,443"
if /i "%OrchestrationMode%"=="condition" set "OrchestrationTemplate=--template=orch --out-range=a --in-range=x --lua-desync=condition:iff=cond_true %OrchChain% --new"
if /i "%OrchestrationMode%"=="per_instance_condition" set "OrchestrationTemplate=--template=orch --out-range=a --in-range=x --lua-desync=per_instance_condition %OrchChain% --new"
if /i "%OrchestrationMode%"=="stopif" set "OrchestrationTemplate=--template=orch --out-range=a --in-range=x --lua-desync=stopif:iff=cond_false %OrchChain% --new"
if /i "%OrchestrationMode%"=="repeater" set "OrchestrationTemplate=--template=orch --out-range=a --in-range=x --lua-desync=repeater:repeats=2:instances=2 %OrchChain% --new"
exit /b 0
:orchestration_switch
cls
call :orchestration_status
echo.
echo   ORCHESTRATION template for all profiles [!OrchestrationMode!]
echo.
echo   0. disabled                  empty template, no changes
echo   1. circular                  rotate TLS strategies on failures
echo   2. condition                 execute conditional instances (cond_true)
echo   3. per_instance_condition    per-instance cond_true
echo   4. stopif                    stop condition (cond_false = no-op)
echo   5. repeater                  repeat instances (2x)
echo.
set "OrchChoice="
set /p "OrchChoice=Select option (0-5, default: 0): "
if not defined OrchChoice exit /b 0
set "OrchChosen="
if "!OrchChoice!"=="0" set "OrchChosen=disabled"
if "!OrchChoice!"=="1" set "OrchChosen=circular"
if "!OrchChoice!"=="2" set "OrchChosen=condition"
if "!OrchChoice!"=="3" set "OrchChosen=per_instance_condition"
if "!OrchChoice!"=="4" set "OrchChosen=stopif"
if "!OrchChoice!"=="5" set "OrchChosen=repeater"
if not defined OrchChosen (
echo Invalid option.
pause
exit /b 0
)
set "OrchestrationMode=!OrchChosen!"
> "%~dp0utils\orchestration.enabled" echo mode=!OrchestrationMode!
call :orchestration_apply
echo Orchestration mode: !OrchestrationMode!
pause
exit /b 0
