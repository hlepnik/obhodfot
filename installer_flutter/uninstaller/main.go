//go:build windows

package main

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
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

	hostsBlockBegin = "# >>> obhodfot telegram >>>"
	hostsBlockEnd   = "# <<< obhodfot telegram <<<"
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
		restoreDNS(filepath.Join(dir, "settings.json"))
		removeTelegramHosts()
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

const dnsBackupName = "dns_backup.json"

// dnsBackupEntry — копия структуры из backend_go/main.go: состояние DNS
// интерфейсов до включения защиты.
type dnsBackupEntry struct {
	Name   string   `json:"name"`
	Index  int      `json:"index"`
	Static bool     `json:"static"`
	IPv4   []string `json:"ipv4"`
	IPv6   []string `json:"ipv6"`
}

// knownDoHServers — адреса популярных DNS-провайдеров, для которых
// core.exe мог зарегистрировать DoH-профиль в Windows.
var knownDoHServers = []string{
	"1.1.1.1", "1.0.0.1",
	"2606:4700:4700::1111", "2606:4700:4700::1001",
	"8.8.8.8", "8.8.4.4",
	"2001:4860:4860::8888", "2001:4860:4860::8844",
	"9.9.9.9", "149.112.112.112",
	"2620:fe::fe", "2620:fe::9",
	"94.140.14.14", "94.140.15.15",
	"2a10:50c0::ad1:ff", "2a10:50c0::ad2:ff",
}

// netshRunner — переменная для подмены в тестах.
var netshRunner = func(args ...string) (string, error) {
	return runHidden("netsh.exe", args...)
}

func dnsBackupPath() string {
	base, err := os.UserCacheDir()
	if err != nil || strings.TrimSpace(base) == "" {
		return ""
	}
	return filepath.Join(base, appName, dnsBackupName)
}

func cleanIPList(values []string) []string {
	seen := map[string]bool{}
	result := make([]string, 0, len(values))
	for _, value := range values {
		value = strings.TrimSpace(value)
		if value == "" || seen[value] || net.ParseIP(value) == nil {
			continue
		}
		seen[value] = true
		result = append(result, value)
	}
	return result
}

func parseDNSBackup(data []byte) ([]dnsBackupEntry, error) {
	var entries []dnsBackupEntry
	if err := json.Unmarshal(data, &entries); err != nil {
		return nil, err
	}
	valid := make([]dnsBackupEntry, 0, len(entries))
	for _, entry := range entries {
		entry.Name = strings.TrimSpace(entry.Name)
		if entry.Name == "" {
			continue
		}
		entry.IPv4 = cleanIPList(entry.IPv4)
		entry.IPv6 = cleanIPList(entry.IPv6)
		if !entry.Static {
			valid = append(valid, entry)
			continue
		}
		if len(entry.IPv4) == 0 {
			continue
		}
		valid = append(valid, entry)
	}
	return valid, nil
}

// applyDNSBackup возвращает интерфейсам сохранённые DNS-серверы.
func applyDNSBackup(
	entries []dnsBackupEntry,
	run func(args ...string) (string, error),
) []string {
	restored := make([]string, 0, len(entries))
	for _, entry := range entries {
		name := strings.TrimSpace(entry.Name)
		if name == "" {
			continue
		}
		if !entry.Static || len(entry.IPv4) == 0 {
			if _, err := run("interface", "ipv4", "set", "dnsservers",
				"name="+name, "source=dhcp"); err != nil {
				continue
			}
			_, _ = run("interface", "ipv6", "set", "dnsservers",
				"name="+name, "source=dhcp")
			restored = append(restored, name)
			continue
		}
		servers := cleanIPList(entry.IPv4)
		if len(servers) == 0 {
			continue
		}
		if _, err := run("interface", "ipv4", "set", "dnsservers",
			"name="+name, "source=static", "address="+servers[0],
			"register=primary", "validate=no"); err != nil {
			continue
		}
		for index, server := range servers[1:] {
			_, _ = run("interface", "ipv4", "add", "dnsservers",
				"name="+name, "address="+server,
				"index="+strconv.Itoa(index+2), "validate=no")
		}
		if v6 := cleanIPList(entry.IPv6); len(v6) > 0 {
			if _, err := run("interface", "ipv6", "set", "dnsservers",
				"name="+name, "source=static", "address="+v6[0],
				"register=primary", "validate=no"); err == nil {
				for index, server := range v6[1:] {
					_, _ = run("interface", "ipv6", "add", "dnsservers",
						"name="+name, "address="+server,
						"index="+strconv.Itoa(index+2), "validate=no")
				}
			}
		}
		restored = append(restored, name)
	}
	return restored
}

// customDNSServersFromSettings читает пользовательские DNS-серверы из
// settings.json, чтобы удалить их DoH-профили при деинсталляции.
func customDNSServersFromSettings(settingsPath string) []string {
	if strings.TrimSpace(settingsPath) == "" {
		return nil
	}
	data, err := os.ReadFile(settingsPath)
	if err != nil {
		return nil
	}
	var parsed struct {
		Primary   string `json:"dns_custom_primary"`
		Secondary string `json:"dns_custom_secondary"`
	}
	if err := json.Unmarshal(data, &parsed); err != nil {
		return nil
	}
	return cleanIPList([]string{parsed.Primary, parsed.Secondary})
}

func removeDoHProfiles(extra ...string) {
	seen := map[string]bool{}
	servers := make([]string, 0, len(knownDoHServers)+len(extra))
	for _, server := range append(append([]string{}, knownDoHServers...), extra...) {
		server = strings.TrimSpace(server)
		if server == "" || seen[server] {
			continue
		}
		seen[server] = true
		servers = append(servers, server)
	}
	for _, server := range servers {
		if _, err := netshRunner("dns", "delete", "encryption", "server="+server); err != nil {
			logf("doh delete %s: %v", server, err)
		}
	}
}

// restoreDNS возвращает DNS-настройки, сохранённые core.exe перед включением
// защиты, удаляет DoH-профили и файл резервной копии.
func restoreDNS(settingsPath string) []string {
	path := dnsBackupPath()
	if path == "" {
		return nil
	}
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		logf("dns backup read failed: %v", err)
		return nil
	}
	entries, parseErr := parseDNSBackup(data)
	var restored []string
	if parseErr != nil {
		logf("dns backup parse failed: %v", parseErr)
	} else {
		restored = applyDNSBackup(entries, netshRunner)
		if len(restored) == 0 {
			logf("dns restore: no interfaces restored")
		} else {
			logf("dns restored: %v", restored)
		}
	}
	removeDoHProfiles(customDNSServersFromSettings(settingsPath)...)
	if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
		logf("dns backup remove failed: %v", err)
	}
	return restored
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

func defaultHostsPath() string {
	root := strings.TrimSpace(os.Getenv("SystemRoot"))
	if root == "" {
		root = `C:\Windows`
	}
	return filepath.Join(root, "System32", "drivers", "etc", "hosts")
}

func hostsLineIsMarker(line, marker string) bool {
	return strings.TrimSpace(strings.TrimSuffix(line, "\r")) == marker
}

// stripTelegramHostsBlock удаляет только управляемый блок obhodfot из hosts,
// сохраняя остальные записи пользователя.
func stripTelegramHostsBlock(data []byte) ([]byte, bool) {
	lines := strings.Split(string(data), "\n")
	begin, end := -1, -1
	for index, line := range lines {
		if begin < 0 {
			if hostsLineIsMarker(line, hostsBlockBegin) {
				begin = index
			}
			continue
		}
		if hostsLineIsMarker(line, hostsBlockEnd) {
			end = index
			break
		}
	}
	if begin < 0 {
		return data, false
	}
	if end < 0 {
		end = len(lines) - 1
		// Не съедаем завершающий перевод строки файла, если маркер конца
		// потерян: пустая строка в конце не является частью блока.
		if end >= 0 && lines[end] == "" {
			end--
		}
	}
	remaining := make([]string, 0, len(lines)-(end-begin+1))
	remaining = append(remaining, lines[:begin]...)
	remaining = append(remaining, lines[end+1:]...)
	return []byte(strings.Join(remaining, "\n")), true
}

// removeTelegramHostsBlock убирает управляемый блок Telegram из hosts и
// сообщает, изменился ли файл. Используется в тестах с временным путём.
func removeTelegramHostsBlock(path string) (bool, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return false, nil
		}
		return false, err
	}
	next, changed := stripTelegramHostsBlock(data)
	if !changed {
		return false, nil
	}
	if err := os.WriteFile(path, next, 0o644); err != nil {
		return false, err
	}
	return true, nil
}

func removeTelegramHosts() {
	path := defaultHostsPath()
	changed, err := removeTelegramHostsBlock(path)
	if err != nil {
		logf("telegram hosts cleanup failed: %v", err)
		return
	}
	if changed {
		runHidden("ipconfig.exe", "/flushdns")
		logf("telegram hosts cleanup: removed managed block from %s", path)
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
