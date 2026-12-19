@echo off
setlocal
chcp 65001 > nul
cd /d "%~dp0"

echo [obhodfot] Сборка core.exe...

where go >nul 2>&1
if errorlevel 1 (
    echo [ОШИБКА] Go не найден в PATH.
    echo Установите Go с https://go.dev/dl/ и перезапустите терминал.
    pause
    exit /b 1
)

if not exist go.mod (
    echo [obhodfot] Создаю go.mod...
    go mod init obhodfot-core >nul
)

set CGO_ENABLED=0
set GOOS=windows
set GOARCH=amd64

rem Если старая версия core.exe ещё работает — останавливаем её,
rem иначе Windows не даст перезаписать файл.
taskkill /F /IM core.exe >nul 2>nul

go vet .
if errorlevel 1 (
    echo [ОШИБКА] go vet нашёл проблемы.
    pause
    exit /b 1
)

rem -H windowsgui: core.exe работает в фоне без консольного окна
rem (задача планировщика/автозапуск не должны показывать окно cmd).
go build -trimpath -ldflags "-s -w -H windowsgui" -o core.exe .
if errorlevel 1 (
    echo [ОШИБКА] Не удалось собрать core.exe.
    pause
    exit /b 1
)

echo.
echo [obhodfot] Готово: %~dp0core.exe
echo [obhodfot] Рядом должны лежать obhodfot.exe и папка troll_obhodfot\.
endlocal
exit /b 0
