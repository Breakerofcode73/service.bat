@echo off
chcp 65001 > nul
setlocal EnableExtensions
cd /d "%~dp0"
:: ============================================================
:: Защита от второго экземпляра
:: ============================================================
set "ZAPRET_STATE="
for /f "tokens=3 delims=: " %%A in ('sc query zapret 2^>nul ^| findstr /i "STATE"') do set "ZAPRET_STATE=%%A"
if /i "%ZAPRET_STATE%"=="RUNNING" (
  echo [STOP] Service zapret is RUNNING.
  echo.
  echo Do not run this .bat together with the installed service.
  echo.
  echo Option A: use service.bat -> 1. Reinstall Service
  echo Option B: use service.bat -> 2. Remove Services, then run this .bat manually
  echo.
  pause
  exit /b 1
)
tasklist /FI "IMAGENAME eq winws2.exe" 2>nul | find /I "winws2.exe" >nul
if not errorlevel 1 (
  echo [STOP] winws2.exe is already running.
  echo.
  echo Close the existing bypass or remove services before launching this .bat.
  echo.
  pause
  exit /b 1
)
:: ============================================================
:: Загрузка настроек из service.bat
:: ============================================================
call service.bat status_zapret
call service.bat check_updates
call service.bat load_game_filter
call service.bat load_user_lists
call service.bat load_youtube_ws
call service.bat load_discord_strategy
call service.bat load_tls_strategies
call service.bat load_orchestration
echo:
set "BIN=%~dp0bin\"
set "LISTS=%~dp0lists\"
set "LUA=%~dp0lua\"
if not exist "%BIN%winws2.exe" (
  echo [STOP] winws2.exe not found in bin folder.
  echo Extract the release archive properly.
  pause
  exit /b 1
)
:: ============================================================
:: Проверка критичных блобов
:: ============================================================
for %%F in (ACTIVE_DISCORD_UDP.bin ACTIVE_GAME_UDP.bin stun.bin stun2.bin tls_clienthello_4pda_to.bin tls_clienthello_sochi_park.bin tls_clienthello_www_sferum_ru.bin tls_clienthello_www_google_com.bin quic_initial_www_google_com.bin quic_initial_www_google_com_2.bin quic_initial_www_google_com_3.bin) do (
  if not exist "%BIN%%%F" (
    echo [STOP] Missing blob: %%F
    echo Restore the bin folder from the official release archive.
    pause
    exit /b 1
  )
  for %%S in ("%BIN%%%F") do if %%~zS EQU 0 (
    echo [STOP] Empty blob: %%F
    echo Restore the bin folder from the official release archive.
    pause
    exit /b 1
  )
)
:: ============================================================
:: Fallback для старых service.bat
:: ============================================================
if not defined TwitterActions set "TwitterActions=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
if not defined TwitterPayload set "TwitterPayload=--payload=tls_client_hello"
if not defined YoutubeWSProfile set "YoutubeWSProfile=--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com --payload=all --lua-desync=wssize_first_retry --lua-desync=wssize_fixer:wsize=1:scale=1 --payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero --new"
if not defined OrchestrationTemplate set "OrchestrationTemplate="
if not defined OrchestrationProfile set "OrchestrationProfile="
if not defined OrchestrationTemplateQuic set "OrchestrationTemplateQuic="
if not defined OrchestrationProfileQuic set "OrchestrationProfileQuic="
if not defined OrchestrationWFIn set "OrchestrationWFIn="
if not defined DiscordStrategyActions set "DiscordStrategyActions=--lua-desync=fakedsplit_disorder_safe:pos=1,sld+1,midsld+1,endhost-4:repeats=2:ip_id=zero:tcp_ts=-600000"
if not defined DomainTlsActions set "DomainTlsActions=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
if not defined IpTlsActions set "IpTlsActions=--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 --lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6 --payload=http_req --lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6"
cd /d "%BIN%"
:: ============================================================
:: Монолитный X, как в рабочем ALT10
:: Без XCDN/XMEDIA, без пересечения профилей
:: ============================================================
start "zapret: %~n0" /min "%BIN%winws2.exe" --wf-tcp-out=80,443,2053,2083,2087,2096,8443,%GameFilterTCP% --wf-udp-out=443,19294-19344,50000-50100,%GameFilterUDP% %YoutubeWSOptions% %OrchestrationWFIn% ^
--lua-init=@"%LUA%blobs.lua" ^
--lua-init=@"%LUA%zapret-lib.lua" ^
--lua-init=@"%LUA%zapret-antidpi.lua" ^
--lua-init=@"%LUA%zapret-auto.lua" ^
--lua-init=@"%LUA%tls_gen.lua" ^
--lua-init=@"%LUA%quic_gen.lua" ^
--lua-init=@"%LUA%wssize-retry.lua" ^
--lua-init=@"%LUA%desync_util.lua" ^
--lua-init=@"%LUA%tls_layout.lua" ^
--lua-init=@"%LUA%split_handshake.lua" ^
--lua-init=@"%LUA%fake_split_handshake.lua" ^
--lua-init=@"%LUA%bounded_chunk_split.lua" ^
--applist=browsers:chrome.exe,msedge.exe,firefox.exe,brave.exe,opera.exe,vivaldi.exe,browser.exe,tor.exe ^
--template=i ^
--ipset-exclude="%LISTS%ipset-exclude.txt" --ipset-exclude="%LISTS%ipset-exclude-user.txt" ^
--new ^
--template=h ^
--hostlist-exclude="%LISTS%list-exclude.txt" --hostlist-exclude="%LISTS%list-exclude-user.txt" ^
--import=i ^
--new ^
%OrchestrationTemplate% ^
%OrchestrationTemplateQuic% ^
--name="StallBreak" --filter-tcp=80 --hostlist="%LISTS%list-general.txt" --hostlist="%LISTS%list-general-user.txt" --import=h --payload=http_req --lua-desync=fake_tls_clienthello:blob=sb_http:domain=rnd:fingerprint=random:size=1200 --lua-desync=fake:blob=sb_http:tcp_ts=-600000:repeats=6 --lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=sb_http:ip_id=zero --new ^
--name="StallBreak-IP" --filter-tcp=80 --ipset="%LISTS%ipset-all.txt" --import=h --payload=http_req --lua-desync=fake_tls_clienthello:blob=sb_http_ip:domain=rnd:fingerprint=random:size=1200 --lua-desync=fake:blob=sb_http_ip:tcp_ts=-600000:repeats=6 --lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=sb_http_ip:ip_id=zero --new ^
--name="X QUIC" ^
--filter-udp=443 ^
--hostlist-domains=x.com,twitter.com,twimg.com,t.co,tweetdeck.com,ads-twitter.com,akamaized.net ^
--import=h ^
--filter-applist=browsers ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google2:repeats=6 ^
--lua-desync=fake:blob=quic_google3:repeats=1 ^
--lua-desync=udplen:increment=32:min=1200:max=1300 ^
--new ^
--name="X TLS" ^
--filter-tcp=80,443 ^
--hostlist-domains=x.com,twitter.com,twimg.com,t.co,tweetdeck.com,ads-twitter.com,akamaized.net ^
--import=h ^
--filter-applist=browsers ^
%TwitterPayload% ^
%TwitterActions% ^
--new ^
%YoutubeWSProfile% ^
%OrchestrationProfileQuic% ^
--name="Domain Quic" ^
--filter-udp=443 ^
--hostlist="%LISTS%list-general.txt"         --hostlist="%LISTS%list-general-user.txt" ^
--import=h ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google2:repeats=6 ^
--lua-desync=fake:blob=quic_google3:repeats=1 ^
--lua-desync=udplen:increment=32:min=1200:max=1300 ^
--new ^
--name="Discord Voice" ^
--filter-udp=19294-19344,50000-50100 ^
--filter-l7=discord,stun ^
--payload=discord_ip_discovery,stun ^
--lua-desync=fake:blob=ACTIVE_DISCORD:repeats=6 ^
--new ^
--name="Discord Media" ^
--filter-tcp=2053,2083,2087,2096,8443 ^
--hostlist-domains=discord.media ^
--payload=tls_client_hello ^
%DiscordStrategyActions% ^
--new ^
--name="Youtube" ^
--filter-tcp=443 ^
--hostlist="%LISTS%list-google.txt" ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=tls_google:tcp_ts=-600000:ip_id=zero:repeats=6 ^
--new ^
%OrchestrationProfile% ^
--name="Domain TLS" ^
--filter-tcp=80,443 ^
--hostlist="%LISTS%list-general.txt"         --hostlist="%LISTS%list-general-user.txt" ^
--import=h ^
--payload=tls_client_hello ^
%DomainTlsActions% ^
--new ^
--name="IP Quic" ^
--filter-udp=443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google:repeats=6 ^
--new ^
--name="IP TLS" ^
--filter-tcp=80,443,8443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=tls_client_hello ^
%IpTlsActions% ^
--new ^
--name="GameFilter TCP" ^
--filter-tcp=%GameFilterTCP% ^
--ipset="%LISTS%ipset-all.txt" ^
--import=i ^
--out-range=-n3 ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6 ^
--lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6 ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=6 ^
--payload=unknown ^
--lua-desync=fake:blob=stun:tcp_ts=-600000:repeats=6:payload=all ^
--lua-desync=fake:blob=tls_4pda:tcp_ts=-600000:repeats=6:payload=all ^
--new ^
--name="GameFilter UDP" ^
--filter-udp=%GameFilterUDP% ^
--ipset="%LISTS%ipset-all.txt" ^
--import=i ^
--out-range=-n2 ^
--payload=all ^
--lua-desync=fake:blob=ACTIVE_GAME:repeats=12:payload=all
