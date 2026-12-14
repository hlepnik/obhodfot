@echo off
setlocal
cd /d "%~dp0"

where flutter >nul 2>nul
if errorlevel 1 goto :no_flutter

if not exist "assets\icons\shield.svg" goto :no_icons

rem --- Locate Go: PATH first, then the portable copy in TEMP ---
where go >nul 2>nul
if not errorlevel 1 goto :go_ready
if not exist "%LOCALAPPDATA%\Temp\opencode\go\bin\go.exe" goto :go_ready
set "PATH=%LOCALAPPDATA%\Temp\opencode\go\bin;%PATH%"
:go_ready

rem --- Rebuild core.exe only if main.go is newer than the binary ---
set "NEED_BUILD=0"
if exist "backend_go\core.exe" goto :check_newer

:build_needed
set "NEED_BUILD=1"
goto :do_build

:check_newer
powershell -NoProfile -Command "if ((Get-Item -LiteralPath 'backend_go\main.go').LastWriteTime -gt (Get-Item -LiteralPath 'backend_go\core.exe').LastWriteTime) { '1' } else { '0' }" > "%TEMP%\obhodfot_build.txt" 2>nul
set /p NEED_BUILD=<"%TEMP%\obhodfot_build.txt"
del "%TEMP%\obhodfot_build.txt" >nul 2>nul
if "%NEED_BUILD%"=="1" goto :do_build
if "%NEED_BUILD%"=="" goto :build_needed
goto :skip_build

:do_build
echo [0/3] Building core.exe (Go backend)...
where go >nul 2>nul
if errorlevel 1 goto :no_go
taskkill /F /IM core.exe >nul 2>nul
pushd "backend_go"
go vet ./...
if errorlevel 1 goto :vet_failed
go build -trimpath -ldflags "-s -w" -o core.exe .
if errorlevel 1 goto :build_failed
popd
echo       core.exe rebuilt.
goto :deps

:skip_build
echo [0/3] core.exe is up to date.

:deps
echo [1/3] Installing dependencies (flutter pub get)...
call flutter pub get
if errorlevel 1 goto :pub_failed

echo.
echo [2/3] Launching obhodfot on Windows...
call flutter run -d windows
if errorlevel 1 goto :run_failed
goto :done

:no_flutter
echo [ERROR] Flutter SDK not found in PATH.
echo Add your flutter\bin directory to PATH and try again.
goto :fail

:no_icons
echo [ERROR] SVG icons not found in "assets\icons\".
echo Put the required SVG icons into that folder.
goto :fail

:no_go
echo [ERROR] Go toolchain not found in PATH.
echo Install Go 1.21+ and try again.
goto :fail

:vet_failed
echo.
echo [ERROR] "go vet" failed.
popd
goto :fail

:build_failed
echo.
echo [ERROR] "go build core.exe" failed.
popd
goto :fail

:pub_failed
echo.
echo [ERROR] "flutter pub get" failed.
goto :fail

:run_failed
echo.
echo [ERROR] App exited with an error.
goto :fail

:fail
pause
exit /b 1

:done
endlocal
exit /b 0
