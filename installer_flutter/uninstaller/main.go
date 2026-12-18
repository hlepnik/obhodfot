//go:build windows

package main

import (
	"encoding/base64"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unicode/utf16"
	"unsafe"
)

const (
	appName       = "obhodfot"
	installMarker = ".obhodfot_install"
	uninstallKey  = `HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\obhodfot`
	runKey        = `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`
	runValue      = "obhodfot"
	coreTask      = "obhodfot-core"
)

const (
	mbYesNo         = 0x00000004
	mbIconError     = 0x00000010
	mbIconQuestion  = 0x00000020
	mbIconInfo      = 0x00000040
	mbSetForeground = 0x00010000
	mbTopmost       = 0x00040000
	idYes           = 6
)

var (
	user32          = syscall.NewLazyDLL("user32.dll")
	procMessageBoxW = user32.NewProc("MessageBoxW")
)

type options struct {
	dir      string
	silent   bool
	fromTemp bool
	noSystem bool
}

func main() {
	opts := parseArgs(os.Args[1:])
	logf("start dir=%q silent=%v fromTemp=%v noSystem=%v", opts.dir, opts.silent, opts.fromTemp, opts.noSystem)

	if !opts.fromTemp {
		if err := relaunchFromTemp(opts); err != nil {
			logf("relaunch failed: %v", err)
			showError(opts.silent, "Не удалось запустить удаление", err.Error())
		}
		return
	}

	defer selfDelete()

	dir := filepath.Clean(opts.dir)
	if dir == "." || dir == "" {
		showError(opts.silent, "Ошибка удаления", "Не указана папка установки.")
		return
	}
	if err := validateInstallDir(dir); err != nil {
		logf("invalid dir: %v", err)
		showError(opts.silent, "Удаление невозможно", err.Error())
		return
	}

	if !opts.silent {
		text := fmt.Sprintf(
			"Удалить obhodfot?\n\nПапка: %s\n\nБудут удалены файлы приложения, ярлык, автозапуск и запись в списке установленных приложений.",
			dir,
		)
		if messageBox(text, "Удаление obhodfot", mbYesNo|mbIconQuestion|mbSetForeground|mbTopmost) != idYes {
			logf("cancelled by user")
			return
		}
	}

	if !opts.noSystem {
		killProcesses()
		removeShortcuts()
		removeAutostart()
		removeDefenderExclusion(dir)
		removeCache()
	}

	failed := removeDirWithRetries(dir) != nil
	if !opts.noSystem {
		removeRegistryKey(uninstallKey)
	}

	if !opts.silent {
		if failed {
			showError(
				false,
				"Удаление завершено не полностью",
				"Не удалось удалить некоторые файлы.\nПерезагрузите компьютер и удалите папку вручную:\n"+dir,
			)
		} else {
			messageBox("obhodfot удалён.", "Удаление obhodfot", mbIconInfo|mbSetForeground|mbTopmost)
		}
	}
}

func parseArgs(args []string) options {
	var o options
	for i := 0; i < len(args); i++ {
		arg := args[i]
		switch {
		case arg == "--silent":
			o.silent = true
		case arg == "--from-temp":
			o.fromTemp = true
		case arg == "--no-system":
			o.noSystem = true
		case strings.HasPrefix(arg, "--dir="):
			o.dir = strings.Trim(strings.TrimPrefix(arg, "--dir="), `"`)
		case arg == "--dir" && i+1 < len(args):
			i++
			o.dir = strings.Trim(args[i], `"`)
		}
	}
	if strings.TrimSpace(o.dir) == "" {
		if exe, err := os.Executable(); err == nil {
			o.dir = filepath.Dir(exe)
		}
	}
	return o
}

func validateInstallDir(dir string) error {
	clean := filepath.Clean(strings.Trim(dir, `"`))
	if !filepath.IsAbs(clean) {
		return fmt.Errorf("указан относительный путь: %s", clean)
	}

	volume := filepath.VolumeName(clean)
	if volume != "" && strings.EqualFold(clean, volume+`\`) {
		return fmt.Errorf("нельзя удалить корень диска: %s", clean)
	}

	forbidden := []string{
		os.Getenv("SystemRoot"),
		os.Getenv("windir"),
		os.Getenv("ProgramFiles"),
		os.Getenv("ProgramFiles(x86)"),
		os.Getenv("ProgramData"),
		os.Getenv("USERPROFILE"),
		os.Getenv("PUBLIC"),
		os.TempDir(),
	}
	for _, item := range forbidden {
		if item == "" {
			continue
		}
		if strings.EqualFold(clean, filepath.Clean(item)) {
			return fmt.Errorf("нельзя удалить системную папку: %s", clean)
		}
	}

	if !fileExists(filepath.Join(clean, "obhodfot.exe")) &&
		!fileExists(filepath.Join(clean, installMarker)) {
		return fmt.Errorf("в папке нет obhodfot.exe или %s: %s", installMarker, clean)
	}
	return nil
}

func relaunchFromTemp(o options) error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}

	tmp, err := os.CreateTemp("", "obhodfot-uninstall-*.exe")
	if err != nil {
		return err
	}
	tmpPath := tmp.Name()
	_ = tmp.Close()

	if err := copyFile(exe, tmpPath); err != nil {
		_ = os.Remove(tmpPath)
		return err
	}

	args := []string{"--from-temp", "--dir", filepath.Clean(o.dir)}
	if o.silent {
		args = append(args, "--silent")
	}
	if o.noSystem {
		args = append(args, "--no-system")
	}

	cmd := exec.Command(tmpPath, args...)
	// Не держим рабочую папку внутри удаляемого каталога установки.
	cmd.Dir = filepath.Dir(tmpPath)
	cmd.SysProcAttr = hiddenAttr()
	if err := cmd.Start(); err != nil {
		_ = os.Remove(tmpPath)
		return err
	}
	logf("relaunched from %s pid=%d", tmpPath, cmd.Process.Pid)
	return nil
}

func copyFile(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()

	out, err := os.OpenFile(dst, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o755)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		_ = out.Close()
		return err
	}
	return out.Close()
}

func killProcesses() {
	for _, name := range []string{"obhodfot.exe", "core.exe", "winws2.exe", "winws.exe"} {
		runHidden("taskkill.exe", "/F", "/T", "/IM", name)
	}
	time.Sleep(400 * time.Millisecond)
	stopWinDivert()
}

// stopWinDivert останавливает службу kernel-драйвера WinDivert. После
// принудительного завершения winws2.exe драйвер может оставаться загруженным
// и не давать удалить/перезаписать WinDivert64.sys (errno 32).
func stopWinDivert() {
	script := `$ErrorActionPreference = 'SilentlyContinue'
# WinDivert — kernel-драйвер, Get-Service его не показывает.
foreach ($n in @('WinDivert', 'WinDivert1.4', 'WinDivert1.3', 'WinDivert1.2')) {
  & sc.exe stop $n 2>$null | Out-Null
}
for ($i = 0; $i -lt 25; $i++) {
  $running = @(Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'WinDivert*' -and $_.State -ne 'Stopped' })
  if ($running.Count -eq 0) { break }
  foreach ($d in $running) {
    & sc.exe stop $d.Name 2>$null | Out-Null
  }
  Start-Sleep -Milliseconds 200
}
foreach ($d in @(Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'WinDivert*' })) {
  if ($d.State -eq 'Stopped') {
    & sc.exe delete $d.Name 2>$null | Out-Null
  }
  Write-Output ($d.Name + '=' + $d.State)
}`
	out, _ := runPowerShellHidden(script)
	if strings.TrimSpace(out) != "" {
		logf("windivert: %s", strings.TrimSpace(out))
	}
}

func removeShortcuts() {
	// Используем Known Folders, чтобы учесть перенаправленный рабочий стол
	// (например, OneDrive), а также резервные пути из переменных окружения.
	script := `$ErrorActionPreference = 'SilentlyContinue'
$paths = @()
foreach ($name in @('Desktop', 'CommonDesktopDirectory', 'Programs', 'CommonPrograms')) {
  $dir = [Environment]::GetFolderPath($name)
  if ($dir) { $paths += (Join-Path $dir 'obhodfot.lnk') }
}
foreach ($profile in @($env:USERPROFILE, $env:PUBLIC)) {
  if ($profile) { $paths += (Join-Path $profile 'Desktop\obhodfot.lnk') }
}
foreach ($p in $paths | Select-Object -Unique) {
  if (Test-Path -LiteralPath $p) {
    Remove-Item -LiteralPath $p -Force
    Write-Output ("removed " + $p)
  }
}`
	out, _ := runPowerShellHidden(script)
	if strings.TrimSpace(out) != "" {
		logf("shortcuts: %s", strings.TrimSpace(out))
	}
}

func removeAutostart() {
	runHidden("reg.exe", "delete", runKey, "/v", runValue, "/f")
	runHidden("schtasks.exe", "/Delete", "/TN", coreTask, "/F")
}

func removeRegistryKey(key string) {
	runHidden("reg.exe", "delete", key, "/f")
}

func removeCache() {
	base, err := os.UserCacheDir()
	if err != nil || strings.TrimSpace(base) == "" {
		return
	}
	dir := filepath.Join(base, appName)
	if _, err := os.Stat(dir); err == nil {
		if err := removeDirWithRetries(dir); err != nil {
			logf("cache remove failed: %v", err)
		}
	}
}

func removeDefenderExclusion(dir string) {
	script := fmt.Sprintf(
		`$ErrorActionPreference = 'SilentlyContinue'; Remove-MpPreference -ExclusionPath '%s'`,
		strings.ReplaceAll(dir, "'", "''"),
	)
	runPowerShellHidden(script)
}

func runPowerShellHidden(script string) (string, error) {
	encoded := base64.StdEncoding.EncodeToString(utf16LE(script))
	return runHidden(
		"powershell.exe",
		"-NoLogo",
		"-NoProfile",
		"-NonInteractive",
		"-ExecutionPolicy",
		"Bypass",
		"-WindowStyle",
		"Hidden",
		"-EncodedCommand",
		encoded,
	)
}

func removeDirWithRetries(dir string) error {
	if _, err := os.Stat(dir); os.IsNotExist(err) {
		return nil
	}

	// Снимаем read-only/скрытые атрибуты, иначе RemoveAll может споткнуться.
	runHidden("attrib.exe", "-R", "-H", "-S", filepath.Join(dir, "*"), "/S", "/D")

	var lastErr error
	for i := 0; i < 12; i++ {
		lastErr = os.RemoveAll(dir)
		if lastErr == nil {
			if _, err := os.Stat(dir); os.IsNotExist(err) {
				logf("removed dir %s", dir)
				return nil
			}
		}
		time.Sleep(300 * time.Millisecond)
	}

	// Последняя попытка через rmdir — иногда он справляется с залоченными файлами.
	runHidden("cmd.exe", "/c", "rmdir", "/s", "/q", dir)
	time.Sleep(500 * time.Millisecond)
	if _, err := os.Stat(dir); os.IsNotExist(err) {
		logf("removed dir via rmdir %s", dir)
		return nil
	}
	if lastErr == nil {
		lastErr = fmt.Errorf("папка всё ещё существует: %s", dir)
	}
	return lastErr
}

func selfDelete() {
	self, err := os.Executable()
	if err != nil {
		return
	}
	cmd := exec.Command("cmd.exe", "/c",
		fmt.Sprintf(`ping 127.0.0.1 -n 3 >nul & del /f /q "%s"`, self))
	cmd.SysProcAttr = hiddenAttr()
	if err := cmd.Start(); err != nil {
		logf("self delete failed: %v", err)
	}
}

func hiddenAttr() *syscall.SysProcAttr {
	return &syscall.SysProcAttr{
		HideWindow:    true,
		CreationFlags: 0x08000000, // CREATE_NO_WINDOW
	}
}

func runHidden(name string, args ...string) (string, error) {
	cmd := exec.Command(name, args...)
	cmd.SysProcAttr = hiddenAttr()
	out, err := cmd.CombinedOutput()
	if err != nil {
		logf("%s %v: %v (%s)", name, args, err, strings.TrimSpace(string(out)))
	}
	return string(out), err
}

func messageBox(text, title string, flags uintptr) int {
	t, _ := syscall.UTF16PtrFromString(text)
	c, _ := syscall.UTF16PtrFromString(title)
	result, _, _ := procMessageBoxW.Call(
		0,
		uintptr(unsafe.Pointer(t)),
		uintptr(unsafe.Pointer(c)),
		flags,
	)
	return int(result)
}

func showError(silent bool, title, text string) {
	logf("%s: %s", title, text)
	if silent {
		return
	}
	messageBox(text, title, mbIconError|mbSetForeground|mbTopmost)
}

func utf16LE(value string) []byte {
	units := utf16.Encode([]rune(value))
	result := make([]byte, len(units)*2)
	for i, unit := range units {
		result[i*2] = byte(unit)
		result[i*2+1] = byte(unit >> 8)
	}
	return result
}

func fileExists(path string) bool {
	info, err := os.Stat(path)
	return err == nil && !info.IsDir()
}

func logf(format string, args ...any) {
	line := time.Now().Format("2006-01-02 15:04:05") +
		" " + fmt.Sprintf(format, args...) + "\r\n"
	file, err := os.OpenFile(
		filepath.Join(os.TempDir(), "obhodfot-uninstall.log"),
		os.O_CREATE|os.O_WRONLY|os.O_APPEND,
		0o644,
	)
	if err != nil {
		return
	}
	_, _ = file.WriteString(line)
	_ = file.Close()
}
