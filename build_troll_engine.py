#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
obhodfot engine builder
author: hlepnik

Собирает чистый автономный сетевой движок obhodfot (папка troll_obhodfot)
из исходной папки-сборки:

    bin/       -> winws2.exe, WinDivert, все .bin пейлоады
    lua/       -> lua-модули (переименованы под obhodfot, ссылки обновлены)
    lists/     -> list-general, list-google, list-exclude, ipset-all, ipset-exclude
    profiles/  -> 24 переработанных .bat профиля

Что делает сборщик:
  * удаляет service.bat, utils/, *.backup, *-user.txt;
  * восстанавливает полный ipset-all.txt из .backup (если основной файл - заглушка);
  * переписывает каждый профиль в единый стандарт obhodfot:
        @echo off
        chcp 65001 > nul
        rem obhodfot core profile | author: hlepnik
    с относительными путями %~dp0..\\bin, %~dp0..\\lua, %~dp0..\\lists;
  * убирает вызовы service.bat, проверки обновлений, title/pause/echo;
  * добавляет тихую зачистку зависших winws2.exe/winws.exe перед стартом;
  * убирает пустые строки внутри командной строки (пустая строка в продолжении
    через "^" добавляет символ перевода строки в следующий аргумент);
  * вырезает опциональные GameFilter-секции (широкий перехват UDP => лишний пинг),
    оставляя только целевые правила Discord/STUN из ACTIVE_DISCORD_UDP.bin;
  * встраивает YouTube-WS блок (в исходнике он включался по умолчанию);
  * пишет README.md с таблицей профилей и примером интеграции с Go.

Запуск:
    python build_troll_engine.py
    python build_troll_engine.py --src "<папка-источник>" --dst "<папка-результат>"
"""

from __future__ import annotations

import argparse
import re
import shutil
import sys
from pathlib import Path

# ----------------------------------------------------------------------------
# Конфигурация
# ----------------------------------------------------------------------------

BUILDER = "build_troll_engine.py"
PROJECT = "obhodfot"
AUTHOR = "hlepnik"
TARGET_DIRNAME = "troll_obhodfot"

TCP_PORTS = "80,443,2053,2083,2087,2096,8443"
UDP_PORTS = "443,19294-19344,50000-50100"

LUA_RENAME = {
    "blobs.lua": "obhodfot-blobs.lua",
    "zapret-lib.lua": "obhodfot-lib.lua",
    "zapret-antidpi.lua": "obhodfot-antidpi.lua",
    "quic-upgrade.lua": "obhodfot-quic-upgrade.lua",
    "wssize-compensate.lua": "obhodfot-wssize-compensate.lua",
    "wssize-retry.lua": "obhodfot-wssize-retry.lua",
}

LISTS_KEEP = [
    "list-general.txt",
    "list-google.txt",
    "list-exclude.txt",
    "ipset-all.txt",
    "ipset-exclude.txt",
]

# source .bat -> (new .bat, категория, описание)
PROFILES = [
    ("general.bat", "maintroll.bat", "База",
     "multisplit pos=1 (seqovl=568, tls_4pda) для Domain/IP TLS + QUIC fake."),
    ("general (ALT).bat", "troll1.bat", "Troll",
     "Fake TLS (rnd/dupsid/sni) + fakedsplit pos=1,sld+1,midsld+1."),
    ("general (ALT2).bat", "troll2.bat", "Troll",
     "multisplit pos=2 (seqovl=652, tls_google), без fake."),
    ("general (ALT3).bat", "troll3.bat", "Troll",
     "Fake TLS + hostfakesplit по www.google.com / ya.ru."),
    ("general (ALT4).bat", "troll4.bat", "Troll",
     "zero4 + multisplit pos=1,sld,sld+3,endhost-1 (seqovl=600)."),
    ("general (ALT5).bat", "troll5.bat", "Troll",
     "syndata + multidisorder, урезанный набор секций (без Discord Media/Youtube/IP TLS)."),
    ("general (ALT6).bat", "troll6.bat", "Troll",
     "multisplit pos=1 (seqovl=681, tls_google) без fake."),
    ("general (ALT7).bat", "troll7.bat", "Troll",
     "multisplit pos=2,sld+2,midsld+2,endhost-3 (seqovl=600) + quic_upgrade."),
    ("general (ALT8).bat", "troll8.bat", "Troll",
     "fake_default_tls с tcp_seq=2 / tcp_ack=-66000 (tcp_ts_up)."),
    ("general (ALT9).bat", "troll9.bat", "Troll",
     "hostfakesplit ozon.ru / www.google.com + multidisorder для googlevideo."),
    ("general (ALT10).bat", "troll10.bat", "Troll",
     "Fake stun + tls_4pda без split."),
    ("general (ALT11).bat", "troll11.bat", "Troll",
     "zero4 + tls_sferum + multisplit (seqovl=661)."),
    ("general (ALT12).bat", "troll12.bat", "Troll",
     "hostfakesplit www.google.com + fake stun."),
    ("general (ALT13).bat", "troll13.bat", "Troll",
     "tls_sochi_park + hostfakesplit mail.ru."),
    ("general (ALT14).bat", "troll14.bat", "Troll",
     "zero4 + fake_default_tls + multidisorder pos=1,sld+2,midsld+2,endhost-3."),
    ("general (FAKE TLS AUTO).bat", "maintlstroll1.bat", "Fake TLS",
     "QUIC google2/google3 + udplen, Discord fake_default_tls."),
    ("general (FAKE TLS AUTO ALT).bat", "maintlstroll2.bat", "Fake TLS",
     "fakedsplit pos=1,sld+2,midsld-1 (nofake4)."),
    ("general (FAKE TLS AUTO ALT2).bat", "maintlstroll3.bat", "Fake TLS",
     "fake_default_tls с tcp_seq=10000000."),
    ("general (FAKE TLS AUTO ALT3).bat", "maintlstroll4.bat", "Fake TLS",
     "zero4 (0x0F), quic_rutube + quic_upgrade, seqovl=717."),
    ("general (FAKE TLS AUTO ALT4).bat", "maintlstroll5.bat", "Fake TLS",
     "zero4 + fake_default_tls + multisplit (seqovl=600)."),
    ("general (SIMPLE FAKE).bat", "simpletroll1.bat", "Simple fake",
     "Только fake TLS (tls_google) + hostfakesplit для YouTube."),
    ("general (SIMPLE FAKE ALT).bat", "simpletroll2.bat", "Simple fake",
     "fake stun2 + tls_google + tls_sferum."),
    ("general (SIMPLE FAKE ALT2).bat", "simpletroll3.bat", "Simple fake",
     "fake stun2 + tls_sferum."),
    ("general (EXP).bat", "exptroll.bat", "Experimental",
     "zero256, quic_4pda для UDP, фильтр по L7."),
]

# YouTube-WS: в исходнике включался по умолчанию (ws-disorder).
WS_GLOBAL_LUA = (
    '--wf-tcp-empty=1 --ipcache-hostname=1 '
    '--lua-init=@"%LUA%obhodfot-wssize-compensate.lua" '
    '--lua-init=@"%LUA%obhodfot-wssize-retry.lua"'
)
WS_SECTION = [
    "--name=GooglevideoWS",
    "--filter-tcp=443",
    "--hostlist-domains=googlevideo.com",
    "--payload=all",
    "--in-range=-s1",
    "--lua-desync=wssize_first_retry",
    "--lua-desync=wssize_compensate",
    "--in-range=x",
    "--lua-desync=wssize:wsize=1:scale=1",
    "--payload=tls_client_hello",
    "--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero",
    "--new",
]

USER_LIST_REF = re.compile(
    r'\s*--(?:hostlist|ipset)(?:-exclude)?="%LISTS%[^"]*-user\.txt"'
)

FORBIDDEN = [
    "service.bat",
    "utils\\",
    "utils/",
    "-user.txt",
    ".backup",
    "File:Flowseal",
    "t.me/",
    "github.com",
]

def say(line: str = "") -> None:
    print(line)


def human(size: int) -> str:
    return f"{size:,}".replace(",", " ") + " B"


# ----------------------------------------------------------------------------
# Поиск исходника
# ----------------------------------------------------------------------------

def find_source(root: Path, dst: Path) -> Path:
    candidates = []
    for entry in sorted(root.iterdir()):
        if not entry.is_dir() or entry.resolve() == dst.resolve():
            continue
        if entry.name == TARGET_DIRNAME:
            continue
        if (entry / "bin" / "winws2.exe").exists():
            candidates.append(entry)
    if not candidates:
        raise SystemExit(
            "Не найдена исходная папка с bin\\winws2.exe.\n"
            "Укажите её явно: --src \"путь\\к\\сборке\""
        )
    if len(candidates) > 1:
        names = ", ".join(c.name for c in candidates)
        raise SystemExit(f"Найдено несколько кандидатов ({names}). Укажите --src.")
    return candidates[0]


# ----------------------------------------------------------------------------
# Профили
# ----------------------------------------------------------------------------

def read_text(path: Path) -> str:
    data = path.read_bytes()
    for enc in ("utf-8-sig", "cp1251"):
        try:
            return data.decode(enc)
        except UnicodeDecodeError:
            continue
    return data.decode("utf-8", "replace")


def extract_args(path: Path) -> list[str]:
    """Достаёт список аргументов winws2 из исходного профиля."""
    lines = read_text(path).replace("\r\n", "\n").replace("\r", "\n").split("\n")
    try:
        launch = next(i for i, line in enumerate(lines) if "winws2.exe" in line)
    except StopIteration:
        raise SystemExit(f"{path.name}: не найдена строка запуска winws2.exe")

    args: list[str] = []
    for raw in lines[launch + 1:]:
        item = raw.strip()
        if not item:
            continue
        if item.endswith("^"):
            item = item[:-1].strip()
        if not item:
            continue
        if item.startswith("rem ") or item.startswith("::"):
            continue
        if item.startswith("%YoutubeWSProfile%"):
            # Маркер места для WS-секции: вставляем её перед первым --name=
            continue
        args.append(item)
    return args


def clean_args(args: list[str]) -> list[str]:
    out: list[str] = []
    skip_section = False
    for item in args:
        if skip_section:
            if item == "--new":
                skip_section = False
            continue

        item = USER_LIST_REF.sub("", item)
        item = re.sub(r"[ \t]{2,}", " ", item).strip()
        if not item:
            continue

        # Опциональный GameFilter (широкий перехват всех игровых портов).
        if item.startswith("--name=") and "GameFilter" in item:
            skip_section = True
            continue

        out.append(item)
    return out


def rename_lua_refs(item: str) -> str:
    item = item.replace("zapret-lib.lua", "obhodfot-lib.lua")
    item = item.replace("zapret-antidpi.lua", "obhodfot-antidpi.lua")
    item = item.replace("blobs.lua", "obhodfot-blobs.lua")
    item = item.replace("quic-upgrade.lua", "obhodfot-quic-upgrade.lua")
    return item


def build_profile(src: Path, new_name: str) -> tuple[str, dict]:
    args = [rename_lua_refs(a) for a in clean_args(extract_args(src))]

    # WS-секция ставится перед первым именованным профилем.
    insert_at = next((i for i, a in enumerate(args) if a.startswith("--name=")), len(args))
    args[insert_at:insert_at] = list(WS_SECTION)

    # Финальный "--new" без следующей секции не нужен.
    if args and args[-1] == "--new":
        args.pop()

    allowed_vars = {"BIN", "LISTS", "LUA", "WINWS"}
    leftover = sorted(
        {
            var
            for item in args
            for var in re.findall(r"%([A-Za-z_][A-Za-z0-9_]*)%", item)
            if var not in allowed_vars
        }
    )
    if leftover:
        raise SystemExit(
            f"{src.name}: остались неразвёрнутые переменные: {leftover}"
        )

    if any(not a.strip() or a != a.strip() for a in args):
        raise SystemExit(f"{src.name}: пустые/неотформатированные аргументы")

    ws_present = any(a.startswith("--ipcache-hostname=") for a in args)
    globals_line = WS_GLOBAL_LUA if not ws_present else WS_GLOBAL_LUA.replace(
        "--ipcache-hostname=1 ", ""
    )

    cmd = [f'"%WINWS%" --wf-tcp-out={TCP_PORTS} ^']
    cmd.append(f"--wf-udp-out={UDP_PORTS} ^")
    cmd.append(f"{globals_line} ^")
    for idx, item in enumerate(args):
        caret = " ^" if idx < len(args) - 1 else ""
        cmd.append(item + caret)

    header = [
        "@echo off",
        "chcp 65001 > nul",
        f"rem {PROJECT} core profile | author: {AUTHOR}",
        "",
        "setlocal",
        'set "BIN=%~dp0..\\bin\\"',
        'set "LISTS=%~dp0..\\lists\\"',
        'set "LUA=%~dp0..\\lua\\"',
        'set "WINWS=%BIN%winws2.exe"',
        "",
        "rem stop a leftover instance so switching profiles never conflicts",
        "taskkill /F /IM winws2.exe > nul 2>&1",
        "taskkill /F /IM winws.exe > nul 2>&1",
        "",
        'cd /d "%BIN%"',
        "",
    ]
    footer = ["", "exit /b %errorlevel%", ""]

    text = "\n".join(header + cmd + footer)
    joined = " ".join(a.rstrip(" ^") for a in cmd)
    if len(joined) > 8000:
        raise SystemExit(f"{new_name}: командная строка {len(joined)} символов > 8000")

    stats = {
        "sections": sum(1 for a in args if a.startswith("--name=")),
        "args": len(args),
        "cmd_len": len(joined),
        "bytes": len(text.encode("utf-8")),
    }
    return text, stats


# ----------------------------------------------------------------------------
# Сборка
# ----------------------------------------------------------------------------

def write_crlf(path: Path, text: str) -> None:
    path.write_bytes(text.replace("\r\n", "\n").replace("\n", "\r\n").encode("utf-8"))


def copy_bin(src: Path, dst: Path) -> int:
    files = sorted((src / "bin").iterdir())
    total = 0
    for item in files:
        if not item.is_file():
            continue
        shutil.copy2(item, dst / "bin" / item.name)
        total += item.stat().st_size
        say(f"      bin      {item.name:<40} {human(item.stat().st_size):>12}")
    return total


def copy_lua(src: Path, dst: Path) -> None:
    for item in sorted((src / "lua").glob("*.lua")):
        new_name = LUA_RENAME.get(item.name, item.name)
        text = read_text(item)
        text = text.replace("zapret-lib.lua", "obhodfot-lib.lua")
        text = text.replace("zapret-antidpi.lua", "obhodfot-antidpi.lua")
        text = text.replace("blobs.lua:", "obhodfot-blobs.lua:")
        text = text.replace("-- шаблон", "-- obhodfot: blob name -> payload file in bin/")
        text = text.replace(
            "Use pktws and lua scripts from the same release !",
            "Use the obhodfot engine and lua scripts from the same release !",
        )
        banner = f"-- {PROJECT} engine module | author: {AUTHOR}\n"
        body = banner + text
        write_crlf(dst / "lua" / new_name, body)
        mark = "" if new_name == item.name else f"  ({item.name} -> {new_name})"
        say(f"      lua      {new_name}{mark}")


def copy_lists(src: Path, dst: Path) -> None:
    for name in LISTS_KEEP:
        source = src / "lists" / name
        if not source.exists():
            raise SystemExit(f"Не найден обязательный список: {source}")

        if name == "ipset-all.txt":
            backup = src / "lists" / "ipset-all.txt.backup"
            if backup.exists() and backup.stat().st_size > source.stat().st_size:
                source = backup
                say(f"      lists    ipset-all.txt   <- полный список из .backup "
                    f"({human(backup.stat().st_size)})")

        shutil.copy2(source, dst / "lists" / name)
        lines = len(read_text(dst / "lists" / name).splitlines())
        say(f"      lists    {name:<24} {lines:>7} строк {human((dst / 'lists' / name).stat().st_size):>12}")


def build_readme(dst: Path, stats_rows: list[tuple[str, str, str, str, dict]]) -> None:
    rows = "\n".join(
        f"| `{new}` | {cat} | {desc} |" for _, new, cat, desc, _ in stats_rows
    )
    text = f"""# {PROJECT} · core engine

Автор: **{AUTHOR}**
Проект: **{PROJECT}**
Сборка: `{TARGET_DIRNAME}`

Тихий сетевой движок (`winws2.exe` + WinDivert) для десктопного приложения {PROJECT}.
Запуск, остановка, переключение профилей и автозагрузка выполняются из GUI,
поэтому внутри сборки нет сервисных скриптов, меню, тестов и автообновлений.

## Структура

| Путь | Назначение |
| --- | --- |
| `bin\\` | движок `winws2.exe`, `WinDivert.dll`, `WinDivert64.sys`, `cygwin1.dll`, все `.bin` пейлоады |
| `lua\\` | Lua-модули движка (`obhodfot-*.lua`) |
| `lists\\` | `list-general.txt`, `list-google.txt`, `list-exclude.txt`, `ipset-all.txt`, `ipset-exclude.txt` |
| `profiles\\` | 24 профиля `*.bat` |

Все профили лежат в `profiles\\` и обращаются к остальным папкам относительно себя:
`%~dp0..\\bin\\`, `%~dp0..\\lua\\`, `%~dp0..\\lists\\`. Запускать можно из любого места.

## Требования

* Windows 10/11 x64.
* Права администратора: WinDivert создаёт службу драйвера при старте.
* Запуск из GUI без видимого окна консоли: `CREATE_NO_WINDOW`
  (`0x08000000`) или `-WindowStyle Hidden`.

## Профили

| Файл | Группа | Стратегия |
| --- | --- | --- |
{rows}

## Формат профиля

```bat
@echo off
chcp 65001 > nul
rem {PROJECT} core profile | author: {AUTHOR}

setlocal
set "BIN=%~dp0..\\bin\\"
set "LISTS=%~dp0..\\lists\\"
set "LUA=%~dp0..\\lua\\"
set "WINWS=%BIN%winws2.exe"

rem stop a leftover instance so switching profiles never conflicts
taskkill /F /IM winws2.exe > nul 2>&1
taskkill /F /IM winws.exe > nul 2>&1

cd /d "%BIN%"
"%WINWS%" --wf-tcp-out={TCP_PORTS} ^
--wf-udp-out={UDP_PORTS} ^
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

* TCP: `{TCP_PORTS}`
* UDP: `{UDP_PORTS}`

Широкие игровые диапазоны (например `1024-65535`) не перехватываются, поэтому
игровой трафик идёт напрямую и пинг не растёт. Голос Discord обрабатывается
отдельным целевым правилом (`--filter-l7=discord,stun` + `ACTIVE_DISCORD_UDP.bin`).
Пейлоад `bin\\ACTIVE_GAME_UDP.bin` сохранён в сборке для будущих явных правил:
добавляйте его только с узким списком портов конкретной игры.

## Интеграция с Go

```go
engine := filepath.Join(appDir, "{TARGET_DIRNAME}")

start := exec.Command("cmd", "/c",
    filepath.Join(engine, "profiles", profile+".bat"))
start.Dir = filepath.Join(engine, "bin")
start.SysProcAttr = &syscall.SysProcAttr{{
    HideWindow:    true,
    CreationFlags: 0x08000000, // CREATE_NO_WINDOW
}}
if err := start.Start(); err != nil {{
    return err
}}

stop := exec.Command("taskkill", "/F", "/IM", "winws2.exe")
stop.SysProcAttr = &syscall.SysProcAttr{{HideWindow: true}}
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

* Сборка самодостаточна: только `bin\\`, `lua\\`, `lists\\`, `profiles\\` и этот файл.
* Убраны меню, тесты, автообновления, проверки версий, `title`, `pause`, `echo`.
* Профили переименованы и приведены к единому стандарту {PROJECT}.
* Абсолютные пути `%~dp0bin\\` заменены на `%~dp0..\\bin\\` (профили в подпапке).
* `start "..." /min` заменён на прямой запуск движка.
* Добавлена тихая зачистка зависших копий `winws2.exe` / `winws.exe`.
* Убраны пустые строки внутри командной строки (баг с переводом строки в аргументе).
* Опциональный GameFilter (перехват всех UDP-портов) удалён из профилей: он давал
  лишний пинг; целевые правила Discord/STUN сохранены.
* YouTube-WS блок (по умолчанию включён) встроен в каждый профиль.
* Списки собраны в единый набор из пяти файлов, правки вносятся прямо в них.
"""
    write_crlf(dst / "README.md", text)


def verify(dst: Path) -> None:
    problems: list[str] = []
    scopes = [
        (dst / "profiles", "*.bat"),
        (dst / "lua", "*.lua"),
        (dst / "lists", "*.txt"),
    ]
    for folder, pattern in scopes:
        for path in sorted(folder.glob(pattern)):
            text = read_text(path).lower()
            for token in FORBIDDEN:
                if token.lower() in text:
                    problems.append(f"{path.relative_to(dst)}: найдено «{token}»")
    if problems:
        raise SystemExit("Проверка не пройдена:\n  " + "\n  ".join(problems))


def main() -> int:
    parser = argparse.ArgumentParser(description=f"{PROJECT} engine builder")
    parser.add_argument("--src", help="папка-источник с bin\\winws2.exe")
    parser.add_argument("--dst", help=f"папка-результат (по умолчанию {TARGET_DIRNAME})")
    options = parser.parse_args()

    root = Path(__file__).resolve().parent
    dst = Path(options.dst).resolve() if options.dst else root / TARGET_DIRNAME
    src = Path(options.src).resolve() if options.src else find_source(root, dst)

    if not (src / "bin" / "winws2.exe").exists():
        raise SystemExit(f"{src}: нет bin\\winws2.exe")

    say(f"{PROJECT} engine builder | author: {AUTHOR}")
    say(f"  source : {src}")
    say(f"  target : {dst}")
    say()

    if dst.exists():
        shutil.rmtree(dst)
        say("  существующая папка результата удалена")
    for sub in ("bin", "lua", "lists", "profiles"):
        (dst / sub).mkdir(parents=True, exist_ok=True)

    say("[1/5] bin")
    total = copy_bin(src, dst)
    say(f"      итого: {len(list((dst / 'bin').iterdir()))} файлов, {human(total)}")
    say()

    say("[2/5] lua")
    copy_lua(src, dst)
    say()

    say("[3/5] lists")
    copy_lists(src, dst)
    say()

    say("[4/5] profiles")
    rows = []
    for src_name, new_name, category, desc in PROFILES:
        source = src / src_name
        if not source.exists():
            raise SystemExit(f"Не найден профиль: {source}")
        text, stats = build_profile(source, new_name)
        write_crlf(dst / "profiles" / new_name, text)
        rows.append((src_name, new_name, category, desc, stats))
        say(
            f"      {src_name:<32} -> {new_name:<20} "
            f"секций {stats['sections']:>2}, аргументов {stats['args']:>3}, "
            f"{human(stats['bytes']):>10}, cmd {stats['cmd_len']:>5} симв."
        )
    say(f"      итого: {len(rows)} профилей")
    say()

    say("[5/5] документация")
    build_readme(dst, rows)
    say("      README.md")
    say()

    verify(dst)
    say("  проверка: сторонних ссылок и запрещённых файлов нет - OK")
    say()
    say("Готово.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
