# obhodfot · core engine

Автор: **hlepnik**
Проект: **obhodfot**
Сборка: `troll_obhodfot`

Тихий сетевой движок (`winws2.exe` + WinDivert) для десктопного приложения obhodfot.
Запуск, остановка, переключение профилей и автозагрузка выполняются из GUI,
поэтому внутри сборки нет сервисных скриптов, меню, тестов и автообновлений.

## Структура

| Путь | Назначение |
| --- | --- |
| `bin\` | движок `winws2.exe`, `WinDivert.dll`, `WinDivert64.sys`, `cygwin1.dll`, все `.bin` пейлоады |
| `lua\` | Lua-модули движка (`obhodfot-*.lua`) |
| `lists\` | `list-general.txt`, `list-google.txt`, `list-exclude.txt`, `ipset-all.txt`, `ipset-exclude.txt` |
| `profiles\` | 24 профиля `*.bat` |

Все профили лежат в `profiles\` и обращаются к остальным папкам относительно себя:
`%~dp0..\bin\`, `%~dp0..\lua\`, `%~dp0..\lists\`. Запускать можно из любого места.

## Требования

* Windows 10/11 x64.
* Права администратора: WinDivert создаёт службу драйвера при старте.
* Запуск из GUI без видимого окна консоли: `CREATE_NO_WINDOW`
  (`0x08000000`) или `-WindowStyle Hidden`.

## Профили

| Файл | Группа | Стратегия |
| --- | --- | --- |
| `maintroll.bat` | База | multisplit pos=1 (seqovl=568, tls_4pda) для Domain/IP TLS + QUIC fake. |
| `troll1.bat` | Troll | Fake TLS (rnd/dupsid/sni) + fakedsplit pos=1,sld+1,midsld+1. |
| `troll2.bat` | Troll | multisplit pos=2 (seqovl=652, tls_google), без fake. |
| `troll3.bat` | Troll | Fake TLS + hostfakesplit по www.google.com / ya.ru. |
| `troll4.bat` | Troll | zero4 + multisplit pos=1,sld,sld+3,endhost-1 (seqovl=600). |
| `troll5.bat` | Troll | syndata + multidisorder, урезанный набор секций (без Discord Media/Youtube/IP TLS). |
| `troll6.bat` | Troll | multisplit pos=1 (seqovl=681, tls_google) без fake. |
| `troll7.bat` | Troll | multisplit pos=2,sld+2,midsld+2,endhost-3 (seqovl=600) + quic_upgrade. |
| `troll8.bat` | Troll | fake_default_tls с tcp_seq=2 / tcp_ack=-66000 (tcp_ts_up). |
| `troll9.bat` | Troll | hostfakesplit ozon.ru / www.google.com + multidisorder для googlevideo. |
| `troll10.bat` | Troll | Fake stun + tls_4pda без split. |
| `troll11.bat` | Troll | zero4 + tls_sferum + multisplit (seqovl=661). |
| `troll12.bat` | Troll | hostfakesplit www.google.com + fake stun. |
| `troll13.bat` | Troll | tls_sochi_park + hostfakesplit mail.ru. |
| `troll14.bat` | Troll | zero4 + fake_default_tls + multidisorder pos=1,sld+2,midsld+2,endhost-3. |
| `maintlstroll1.bat` | Fake TLS | QUIC google2/google3 + udplen, Discord fake_default_tls. |
| `maintlstroll2.bat` | Fake TLS | fakedsplit pos=1,sld+2,midsld-1 (nofake4). |
| `maintlstroll3.bat` | Fake TLS | fake_default_tls с tcp_seq=10000000. |
| `maintlstroll4.bat` | Fake TLS | zero4 (0x0F), quic_rutube + quic_upgrade, seqovl=717. |
| `maintlstroll5.bat` | Fake TLS | zero4 + fake_default_tls + multisplit (seqovl=600). |
| `simpletroll1.bat` | Simple fake | Только fake TLS (tls_google) + hostfakesplit для YouTube. |
| `simpletroll2.bat` | Simple fake | fake stun2 + tls_google + tls_sferum. |
| `simpletroll3.bat` | Simple fake | fake stun2 + tls_sferum. |
| `exptroll.bat` | Experimental | zero256, quic_4pda для UDP, фильтр по L7. |

## Формат профиля

```bat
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
...
exit /b %errorlevel%
```

* `winws2.exe` запускается напрямую, без `start` и без нового окна: это дочерний
  процесс `cmd.exe`, поэтому GUI получает предсказуемый жизненный цикл.
* `taskkill` перед стартом снимает зависшую копию движка при переключении профиля.
* `exit /b %errorlevel%` возвращает код движка вызывающему процессу.
* В командной строке нет пустых строк: пустая строка внутри продолжения через `^`
  добавляет символ перевода строки в следующий аргумент и ломает разбор.

## Сетевой фильтр и пинг

Движок перехватывает только:

* TCP: `80,443,2053,2083,2087,2096,8443`
* UDP: `443,19294-19344,50000-50100`

Широкие игровые диапазоны (например `1024-65535`) не перехватываются, поэтому
игровой трафик идёт напрямую и пинг не растёт. Голос Discord обрабатывается
отдельным целевым правилом (`--filter-l7=discord,stun` + `ACTIVE_DISCORD_UDP.bin`).
Пейлоад `bin\ACTIVE_GAME_UDP.bin` сохранён в сборке для будущих явных правил:
добавляйте его только с узким списком портов конкретной игры.

## Интеграция с Go

```go
engine := filepath.Join(appDir, "troll_obhodfot")

start := exec.Command("cmd", "/c",
    filepath.Join(engine, "profiles", profile+".bat"))
start.Dir = filepath.Join(engine, "bin")
start.SysProcAttr = &syscall.SysProcAttr{
    HideWindow:    true,
    CreationFlags: 0x08000000, // CREATE_NO_WINDOW
}
if err := start.Start(); err != nil {
    return err
}

stop := exec.Command("taskkill", "/F", "/IM", "winws2.exe")
stop.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
_ = stop.Run()
```

`cmd.exe` живёт столько же, сколько `winws2.exe`. Профиль не завершается, пока
работает движок, поэтому запускайте его через `Start()` (асинхронно) или в
отдельной горутине: `Run()` дождётся остановки движка и вернёт его код выхода.
Чтобы гарантированно снимать движок вместе с GUI, запускайте процесс в Job Object
с `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`.

## Списки

* `list-general.txt` — домены общего профиля (Discord, Cloudflare, медиа).
* `list-google.txt` — домены YouTube/Google.
* `list-exclude.txt` — домены, которые никогда не трогаем.
* `ipset-all.txt` — IP-подсети для правил «IP TLS» / «IP Quic».
* `ipset-exclude.txt` — локальные и служебные подсети.

Формат: один домен или подсеть на строку, `^` перед доменом — точное совпадение
без поддоменов. Файлы читаются при старте профиля, поэтому после правки списков
профиль нужно перезапустить.

## Что изменено при сборке

* Сборка самодостаточна: только `bin\`, `lua\`, `lists\`, `profiles\` и этот файл.
* Убраны меню, тесты, автообновления, проверки версий, `title`, `pause`, `echo`.
* Профили переименованы и приведены к единому стандарту obhodfot.
* Абсолютные пути `%~dp0bin\` заменены на `%~dp0..\bin\` (профили в подпапке).
* `start "..." /min` заменён на прямой запуск движка.
* Добавлена тихая зачистка зависших копий `winws2.exe` / `winws.exe`.
* Убраны пустые строки внутри командной строки (баг с переводом строки в аргументе).
* Опциональный GameFilter (перехват всех UDP-портов) удалён из профилей: он давал
  лишний пинг; целевые правила Discord/STUN сохранены.
* YouTube-WS блок (по умолчанию включён) встроен в каждый профиль.
* Списки собраны в единый набор из пяти файлов, правки вносятся прямо в них.
