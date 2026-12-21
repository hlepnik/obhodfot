@echo off
chcp 65001 >nul
setlocal EnableExtensions
cd /d "%~dp0"

echo.
echo [1/6] Поиск Go...
set "GO=go"
where go >nul 2>nul
if errorlevel 1 (
  if exist "%LOCALAPPDATA%\Temp\opencode\go-toolchain\go\bin\go.exe" (
    set "GO=%LOCALAPPDATA%\Temp\opencode\go-toolchain\go\bin\go.exe"
  ) else if exist "%LOCALAPPDATA%\Temp\opencode\go1.27.5\go\bin\go.exe" (
    set "GO=%LOCALAPPDATA%\Temp\opencode\go1.27.5\go\bin\go.exe"
  ) else (
    echo Go не найден. Установите Go или добавьте go.exe в PATH.
    exit /b 1
  )
)
"%GO%" version
if errorlevel 1 exit /b 1

echo.
echo [2/6] Подготовка иконки и манифеста...
set "RSRC=%USERPROFILE%\go\bin\rsrc.exe"
if exist "%RSRC%" (
  "%RSRC%" -ico "windows\runner\resources\app_icon.ico" -o "launcher\rsrc.syso"
  if errorlevel 1 (
    echo Не удалось собрать ресурсы иконки установщика.
    exit /b 1
  )
  "%RSRC%" -manifest "uninstaller\uninstall.manifest" -ico "windows\runner\resources\app_icon.ico" -o "uninstaller\rsrc.syso"
  if errorlevel 1 (
    echo Не удалось собрать ресурсы деинсталлятора.
    exit /b 1
  )
) else (
  if not exist "launcher\rsrc.syso" (
    echo rsrc.exe не найден. Установите: go install github.com/akavel/rsrc@latest
    exit /b 1
  )
  if exist "uninstaller\resources\uninstall.syso" (
    copy /y "uninstaller\resources\uninstall.syso" "uninstaller\rsrc.syso" >nul
  ) else (
    echo rsrc.exe не найден. Установите: go install github.com/akavel/rsrc@latest
    exit /b 1
  )
)

echo.
echo [3/6] Сборка деинсталлятора...
if not exist "assets" mkdir "assets"
if exist "assets\uninstall.exe" del /q "assets\uninstall.exe"
pushd "uninstaller"
"%GO%" build -trimpath -ldflags="-s -w -H windowsgui" -o "..\assets\uninstall_obhodfot.exe" .
set "GO_EXIT=%ERRORLEVEL%"
if exist "rsrc.syso" del /q "rsrc.syso"
popd
if not "%GO_EXIT%"=="0" exit /b %GO_EXIT%

echo.
echo [4/6] Сборка Flutter-установщика...
call flutter pub get
if errorlevel 1 exit /b 1
call flutter build windows --release --build-name 1.7.0 --build-number 9
if errorlevel 1 exit /b 1
if not exist "build\windows\x64\runner\Release\obhodfot_setup.exe" (
  echo Не найдена релизная сборка Flutter.
  exit /b 1
)

echo.
echo [5/6] Упаковка payload.zip...
if not exist "launcher" mkdir "launcher"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$src=(Resolve-Path 'build\windows\x64\runner\Release').Path; $dst=(Join-Path (Get-Location) 'launcher\payload.zip'); if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Force }; Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::CreateFromDirectory($src, $dst, [System.IO.Compression.CompressionLevel]::Optimal, $false)"
if errorlevel 1 exit /b 1

echo.
echo [6/6] Упаковка в один obhodfot-setup.exe...
if not exist "release" mkdir "release"
pushd "launcher"
"%GO%" build -trimpath -ldflags="-s -w -H windowsgui" -o "..\release\obhodfot-setup.exe" .
set "GO_EXIT=%ERRORLEVEL%"
popd
if not "%GO_EXIT%"=="0" exit /b %GO_EXIT%

echo.
for %%F in ("release\obhodfot-setup.exe") do echo Готово: %%~fF  (%%~zF байт)
echo.
endlocal
