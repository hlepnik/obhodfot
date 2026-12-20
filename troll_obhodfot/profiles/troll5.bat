@echo off
chcp 65001 > nul
rem obhodfot core profile | author: hlepnik

setlocal
set "BIN=%~dp0..\bin\"
set "LISTS=%~dp0..\lists\"
set "LUA=%~dp0..\lua\"
set "WINWS=%BIN%winws2.exe"

rem stop a leftover instance so switching profiles never conflicts
taskkill /F /IM winws2.exe > nul 2>&1
taskkill /F /IM winws.exe > nul 2>&1

cd /d "%BIN%"

"%WINWS%" --wf-tcp-out=80,443,2053,2083,2087,2096,8443 ^
--wf-udp-out=443,19294-19344,50000-50100 ^
--wf-tcp-empty=1 --lua-init=@"%LUA%obhodfot-wssize-compensate.lua" --lua-init=@"%LUA%obhodfot-wssize-retry.lua" ^
--ipcache-hostname=1 ^
--ipcache-lifetime=86400 ^
--lua-init=@"%LUA%obhodfot-blobs.lua" ^
--lua-init=@"%LUA%obhodfot-lib.lua" ^
--lua-init=@"%LUA%obhodfot-antidpi.lua" ^
--template=i ^
--ipset-exclude="%LISTS%ipset-exclude.txt" ^
--new ^
--template=h ^
--hostlist-exclude="%LISTS%list-exclude.txt" ^
--import=i ^
--new ^
--name=GooglevideoWS ^
--filter-tcp=443 ^
--hostlist-domains=googlevideo.com ^
--payload=all ^
--in-range=-s1 ^
--lua-desync=wssize_first_retry ^
--lua-desync=wssize_compensate ^
--in-range=x ^
--lua-desync=wssize:wsize=1:scale=1 ^
--payload=tls_client_hello ^
--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero ^
--new ^
--name="Domain Quic" ^
--filter-udp=443 ^
--hostlist="%LISTS%list-general.txt" ^
--import=h ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google2:repeats=5 ^
--lua-desync=fake:blob=quic_google3:repeats=1 ^
--lua-desync=udplen:increment=32:min=1200:max=1300 ^
--new ^
--name="Discord Voice" ^
--filter-udp=19294-19344,50000-50100 ^
--filter-l7=discord,stun ^
--payload=discord_ip_discovery,stun ^
--lua-desync=fake:blob=ACTIVE_DISCORD:repeats=6 ^
--lua-desync=fake:blob=quic_google3:repeats=1 ^
--new ^
--name="Domain TLS" ^
--filter-tcp=80,443,2053,2083,2087,2096,8443 ^
--hostlist="%LISTS%list-general.txt" ^
--hostlist="%LISTS%list-google.txt" ^
--import=h ^
--lua-desync=syndata ^
--payload=tls_client_hello,http_req ^
--lua-desync=fake:blob=tls_google3:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=7 ^
--lua-desync=fake:blob=stun2:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=3 ^
--lua-desync=multidisorder:pos=1,midsld:ip_id=zero ^
--new ^
--name="IP Quic" ^
--filter-udp=443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google:repeats=6 ^
--new ^
--name="Telegram MTProto" ^
--filter-tcp=443 ^
--filter-l7=mtproto ^
--payload=mtproto_initial ^
--lua-desync=fake:blob=0x00000000:repeats=3

exit /b %errorlevel%
