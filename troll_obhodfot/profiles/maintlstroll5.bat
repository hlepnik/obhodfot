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
--lua-init=@"%LUA%obhodfot-quic-upgrade.lua" ^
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
--lua-desync=fake:blob=quic_rutube:repeats=5 ^
--lua-desync=quic_upgrade ^
--new ^
--name="Discord Voice" ^
--filter-udp=19294-19344,50000-50100 ^
--filter-l7=discord,stun ^
--payload=discord_ip_discovery,stun ^
--lua-desync=fake:blob=ACTIVE_DISCORD:repeats=6 ^
--lua-desync=fake:blob=quic_google2:repeats=3 ^
--lua-desync=fake:blob=quic_google3 ^
--new ^
--name="Discord Media" ^
--filter-tcp=2053,2083,2087,2096,8443 ^
--hostlist-domains=discord.media ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=6 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5 ^
--lua-desync=multisplit:pos=sld,sld+3,endhost-1:seqovl=600:seqovl_pattern=tls_google3:ip_id=zero ^
--new ^
--name="Youtube" ^
--filter-tcp=443 ^
--hostlist="%LISTS%list-google.txt" ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=6 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5 ^
--lua-desync=multisplit:pos=sld,sld+3,endhost-1:seqovl=600:seqovl_pattern=tls_google3:ip_id=zero ^
--new ^
--name="Domain TLS" ^
--filter-tcp=80,443 ^
--hostlist="%LISTS%list-general.txt" ^
--import=h ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_seq=-10000:tcp_ack=-66000:repeats=11 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=-10000:tcp_ack=-66000:repeats=11 ^
--lua-desync=multidisorder:pos=1,midsld ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_seq=-10000:tcp_ack=-66000:repeats=11 ^
--lua-desync=multidisorder:pos=1,midsld ^
--new ^
--name="IP Quic" ^
--filter-udp=443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google:repeats=11 ^
--new ^
--name="IP TLS" ^
--filter-tcp=80,443,8443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_seq=-10000:tcp_ack=-66000:repeats=11 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=-10000:tcp_ack=-66000:repeats=11 ^
--lua-desync=multidisorder:pos=1,midsld ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_seq=-10000:tcp_ack=-66000:repeats=11 ^
--lua-desync=multidisorder:pos=1,midsld ^
--new ^
--name="Telegram MTProto" ^
--filter-tcp=443 ^
--filter-l7=mtproto ^
--payload=mtproto_initial ^
--lua-desync=fake:blob=0x00000000:repeats=3

exit /b %errorlevel%
