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
--wf-tcp-empty=1 --ipcache-hostname=1 --lua-init=@"%LUA%obhodfot-wssize-compensate.lua" --lua-init=@"%LUA%obhodfot-wssize-retry.lua" ^
--blob=zero4:0x00000000 ^
--lua-init=@"%LUA%obhodfot-blobs.lua" ^
--lua-init=@"%LUA%obhodfot-lib.lua" ^
--lua-init=@"%LUA%obhodfot-antidpi.lua" ^
--lua-init="zero256=string.rep(string.char(0),256)" ^
--template=i ^
--ipset-exclude="%LISTS%ipset-exclude.txt" ^
--new ^
--template=h ^
--hostlist-exclude="%LISTS%list-exclude.txt" ^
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
--filter-l7=quic ^
--hostlist="%LISTS%list-general.txt" ^
--import=h ^
--import=i ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google2:repeats=4:ip_id=zero ^
--lua-desync=fake:blob=quic_google3:repeats=1:ip_id=zero ^
--lua-desync=send:repeats=1:dir=out:ip_id=zero ^
--new ^
--name="Discord Voice" ^
--filter-udp=19294-19344,50000-50100 ^
--filter-l7=discord,stun,unknown ^
--out-range=a ^
--payload=discord_ip_discovery,stun ^
--lua-desync=fake:blob=quic_google2:repeats=6 ^
--lua-desync=fake:blob=quic_google3:repeats=1 ^
--lua-desync=udplen:increment=32:min=1200:max=1300 ^
--out-range=-n4 ^
--payload=unknown ^
--lua-desync=fake:blob=quic_google2:repeats=6 ^
--lua-desync=fake:blob=quic_google3:repeats=1 ^
--lua-desync=udplen:increment=32:min=1200:max=1300 ^
--new ^
--name="Discord Media" ^
--filter-tcp=2053,2083,2087,2096,8443 ^
--hostlist-domains=discord.media ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=tls_google:tcp_ts=-600000:repeats=8 ^
--lua-desync=multisplit:pos=1:seqovl=681:seqovl_pattern=tls_google ^
--new ^
--name="Googlevideo" ^
--filter-tcp=443 ^
--hostlist-domains=googlevideo.com ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_ts=-600000:ip_id=zero:repeats=11 ^
--lua-desync=fake:blob=tls_sferum:tls_mod=rnd,dupsid,sni=www.google.com:tcp_ts=-600000:repeats=4 ^
--lua-desync=multisplit:pos=2,sld+2,midsld+2,endhost-3:seqovl=717:seqovl_pattern=tls_google2:ip_id=zero ^
--new ^
--name="Youtube" ^
--filter-tcp=443 ^
--hostlist="%LISTS%list-google.txt" ^
--payload=tls_client_hello ^
--lua-desync=hostfakesplit:host=www.google.com:tcp_ts=-600000:ip_id=zero ^
--new ^
--name="Domain TLS" ^
--filter-tcp=80,443 ^
--hostlist="%LISTS%list-general.txt" ^
--import=h ^
--import=i ^
--payload=tls_client_hello,http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=4 ^
--lua-desync=multisplit:pos=1:seqovl=480:seqovl_pattern=stun2 ^
--new ^
--name="IP Quic" ^
--filter-udp=443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--import=i ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google:repeats=11 ^
--new ^
--name="IP TLS" ^
--filter-tcp=80,443,8443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--hostlist-exclude-domains=fonts.googleapis.com ^
--import=i ^
--payload=tls_client_hello,http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=4 ^
--lua-desync=multisplit:pos=1:seqovl=480:seqovl_pattern=stun2 ^
--new ^
--name="Telegram MTProto" ^
--filter-tcp=443 ^
--filter-l7=mtproto ^
--payload=mtproto_initial ^
--lua-desync=fake:blob=0x00000000:repeats=3

exit /b %errorlevel%
