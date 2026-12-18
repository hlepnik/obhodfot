//go:build windows

// core.exe — фоновый сервис obhodfot.
//
// Только стандартная библиотека Go. Слушает 127.0.0.1:17890, управляет
// winws2.exe (WinDivert-фильтр), хранит настройки в settings.json и отдаёт
// Flutter-интерфейсу состояние, профили, списки и результаты автоподбора.
package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

const (
	defaultListenAddress = "127.0.0.1:17890"

	engineDirName = "troll_obhodfot"
	coreVersion   = "1.4.0"

	winwsImage    = "winws2.exe"
	legacyImage   = "winws.exe"
	systemProfile = "maintroll.bat"

	createNoWindow  = 0x08000000
	maxBodyBytes    = 4 << 20 // 4 MiB
	maxCheckTargets = 128

	runRegistryKey    = `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`
	runRegistryValue  = "obhodfot"
	coreAutostartTask = "obhodfot-core"

	cloudflareDNS1   = "1.1.1.1"
	cloudflareDNS2   = "1.0.0.1"
	cloudflareDNS1v6 = "2606:4700:4700::1111"
	cloudflareDNS2v6 = "2606:4700:4700::1001"
	dohTemplate      = "https://cloudflare-dns.com/dns-query"
)

var (
	engineRoot  string
	binDir      string
	profilesDir string
	listsDir    string
	luaDir      string

	stateFile    string
	logFile      string
	engineLog    string
	settingsFile string

	// dnsBackupFile хранит DNS, которые были до включения защиты.
	dnsBackupFile string

	// opMu сериализует операции с процессами (start/stop/autotest/delete).
	opMu sync.Mutex

	// mu защищает активный профиль и ссылку на cmd.
	mu            sync.Mutex
	activeProfile string
	engineCmd     *exec.Cmd

	logMu sync.Mutex

	// listsMu сериализует обновление файлов списков.
	listsMu sync.Mutex

	// settingsMu защищает appSettings.
	settingsMu  sync.Mutex
	appSettings = Settings{
		AutostartWindows:   true,
		AutostartBypass:    true,
		MinimizeToTray:     true,
		AutoRestartNetwork: true,
	}

	// autoMu защищает состояние автоподбора.
	autoMu     sync.Mutex
	autoState  = emptyAutotestState()
	autoCancel chan struct{}
)

// ---------------------------------------------------------------------------
// Windows API
// ---------------------------------------------------------------------------

var (
	shell32           = syscall.NewLazyDLL("shell32.dll")
	procIsUserAnAdmin = shell32.NewProc("IsUserAnAdmin")
	adminOnce         sync.Once
	adminCached       bool
)

// isAdmin — настоящая проверка прав администратора. Права процесса не
// меняются во время работы, поэтому результат кэшируется.
func isAdmin() bool {
	adminOnce.Do(func() { adminCached = detectAdmin() })
	return adminCached
}

func detectAdmin() (admin bool) {
	defer func() {
		if recover() != nil {
			admin = canOpenPhysicalDrive()
		}
	}()

	if r, _, _ := procIsUserAnAdmin.Call(); r != 0 {
		return true
	}
	return canOpenPhysicalDrive()
}

// canOpenPhysicalDrive — запасной способ: обычному пользователю
// открыть \\.\PHYSICALDRIVE0 на чтение нельзя.
func canOpenPhysicalDrive() bool {
	name, err := syscall.UTF16PtrFromString(`\\.\PHYSICALDRIVE0`)
	if err != nil {
		return false
	}
	handle, err := syscall.CreateFile(
		name,
		syscall.GENERIC_READ,
		syscall.FILE_SHARE_READ|syscall.FILE_SHARE_WRITE,
		nil,
		syscall.OPEN_EXISTING,
		0,
		0,
	)
	if err != nil {
		return false
	}
	_ = syscall.CloseHandle(handle)
	return true
}

// ---------------------------------------------------------------------------
// Пути и файлы
// ---------------------------------------------------------------------------

func resolveEngineRoot() string {
	if custom := strings.TrimSpace(os.Getenv("OBHODFOT_ENGINE_ROOT")); custom != "" {
		return filepath.Clean(custom)
	}
	fallback := ""
	if exe, err := os.Executable(); err == nil {
		if resolved, err := filepath.EvalSymlinks(exe); err == nil {
			exe = resolved
		}
		base := filepath.Dir(exe)
		fallback = filepath.Join(base, engineDirName)

		candidates := []string{
			fallback,
		}
		// Ищем troll_obhodfot рядом с exe и на несколько уровней выше
		// (build\windows\x64\runner\Debug → корень проекта).
		dir := base
		for i := 0; i < 6; i++ {
			parent := filepath.Dir(dir)
			if parent == dir {
				break
			}
			dir = parent
			candidates = append(candidates, filepath.Join(dir, engineDirName))
		}
		if wd, err := os.Getwd(); err == nil {
			candidates = append(candidates,
				filepath.Join(wd, engineDirName),
				filepath.Join(wd, "..", engineDirName),
			)
		}
		for _, candidate := range candidates {
			if info, err := os.Stat(candidate); err == nil && info.IsDir() {
				return filepath.Clean(candidate)
			}
		}
	}
	if wd, err := os.Getwd(); err == nil {
		return filepath.Join(wd, engineDirName)
	}
	return fallback
}

func engineFound() bool {
	if info, err := os.Stat(binDir); err != nil || !info.IsDir() {
		return false
	}
	if info, err := os.Stat(profilesDir); err != nil || !info.IsDir() {
		return false
	}
	if info, err := os.Stat(filepath.Join(binDir, winwsImage)); err != nil || info.IsDir() {
		return false
	}
	return true
}

func fileExists(path string) bool {
	info, err := os.Stat(path)
	return err == nil && !info.IsDir()
}

func cacheDir() string {
	base, err := os.UserCacheDir()
	if err != nil || strings.TrimSpace(base) == "" {
		base = os.TempDir()
	}
	dir := filepath.Join(base, "obhodfot")
	_ = os.MkdirAll(dir, 0o755)
	return dir
}

func loadState() string {
	data, err := os.ReadFile(stateFile)
	if err != nil {
		return ""
	}
	var state struct {
		ActiveProfile string `json:"active_profile"`
	}
	if json.Unmarshal(data, &state) != nil {
		return ""
	}
	return strings.TrimSpace(state.ActiveProfile)
}

// writeFileAtomic пишет файл через уникальный временный файл и rename.
func writeFileAtomic(path string, payload []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	temp, err := os.CreateTemp(dir, filepath.Base(path)+".*.tmp")
	if err != nil {
		return err
	}
	tempPath := temp.Name()
	if _, err := temp.Write(payload); err != nil {
		_ = temp.Close()
		_ = os.Remove(tempPath)
		return err
	}
	if err := temp.Close(); err != nil {
		_ = os.Remove(tempPath)
		return err
	}
	if err := os.Rename(tempPath, path); err != nil {
		_ = os.Remove(tempPath)
		return err
	}
	return nil
}

func saveState(profile string) {
	payload, err := json.Marshal(struct {
		ActiveProfile string `json:"active_profile"`
	}{ActiveProfile: profile})
	if err != nil {
		return
	}
	dir := filepath.Dir(stateFile)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return
	}
	temp, err := os.CreateTemp(dir, "core_state-*.tmp")
	if err != nil {
		return
	}
	tempPath := temp.Name()
	if _, err := temp.Write(payload); err != nil {
		_ = temp.Close()
		_ = os.Remove(tempPath)
		return
	}
	if err := temp.Close(); err != nil {
		_ = os.Remove(tempPath)
		return
	}
	if err := os.Rename(tempPath, stateFile); err != nil {
		_ = os.Remove(tempPath)
	}
}

func clearState() {
	_ = os.Remove(stateFile)
}

// ---------------------------------------------------------------------------
// Настройки (troll_obhodfot\settings.json)
// ---------------------------------------------------------------------------

// Settings — то, что переключается в окне «НАСТРОЙКИ».
type Settings struct {
	AutostartWindows   bool     `json:"autostart_windows"`
	AutostartBypass    bool     `json:"autostart_bypass"`
	MinimizeToTray     bool     `json:"minimize_to_tray"`
	DNSProtection      bool     `json:"dns_protection"`
	AutoRestartNetwork bool     `json:"auto_restart_network"`
	LastProfile        string   `json:"last_profile"`
	PinnedProfiles     []string `json:"pinned_profiles"`
}

// normalizePinnedProfiles оставляет только валидные имена .bat без дублей.
func normalizePinnedProfiles(raw []string) []string {
	result := make([]string, 0, len(raw))
	seen := map[string]bool{}
	for _, item := range raw {
		name, err := validateProfileName(item)
		if err != nil {
			continue
		}
		key := strings.ToLower(name)
		if seen[key] {
			continue
		}
		seen[key] = true
		result = append(result, name)
	}
	return result
}

func loadSettings() Settings {
	defaults := Settings{
		AutostartWindows:   true,
		AutostartBypass:    true,
		MinimizeToTray:     true,
		AutoRestartNetwork: true,
		PinnedProfiles:     []string{},
	}
	data, err := os.ReadFile(settingsFile)
	if err != nil {
		return defaults
	}
	var parsed Settings
	if json.Unmarshal(data, &parsed) != nil {
		return defaults
	}
	// В старых settings.json полей автостарта может не быть — включаем
	// автозапуск по умолчанию, но уважаем явное значение из файла.
	var raw map[string]json.RawMessage
	if json.Unmarshal(data, &raw) == nil {
		if _, ok := raw["auto_restart_network"]; !ok {
			parsed.AutoRestartNetwork = true
		}
		if _, ok := raw["autostart_windows"]; !ok {
			parsed.AutostartWindows = true
		}
		if _, ok := raw["autostart_bypass"]; !ok {
			parsed.AutostartBypass = true
		}
	}
	parsed.LastProfile = strings.TrimSpace(parsed.LastProfile)
	if parsed.LastProfile != "" {
		if name, err := validateProfileName(parsed.LastProfile); err == nil {
			parsed.LastProfile = name
		} else {
			parsed.LastProfile = ""
		}
	}
	parsed.PinnedProfiles = normalizePinnedProfiles(parsed.PinnedProfiles)
	return parsed
}

func currentSettings() Settings {
	settingsMu.Lock()
	defer settingsMu.Unlock()
	return appSettings
}

// writeSettingsLocked атомарно пишет настройки в settings.json.
// Вызывать только с захваченным settingsMu.
func writeSettingsLocked(next Settings) error {
	if !engineFound() {
		return errors.New("движок troll_obhodfot не найден")
	}
	if next.PinnedProfiles == nil {
		next.PinnedProfiles = []string{}
	}
	payload, err := json.MarshalIndent(next, "", "  ")
	if err != nil {
		return err
	}
	dir := filepath.Dir(settingsFile)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	temp, err := os.CreateTemp(dir, "settings-*.tmp")
	if err != nil {
		return err
	}
	tempPath := temp.Name()
	if _, err := temp.Write(payload); err != nil {
		_ = temp.Close()
		_ = os.Remove(tempPath)
		return err
	}
	if err := temp.Close(); err != nil {
		_ = os.Remove(tempPath)
		return err
	}
	if err := os.Rename(tempPath, settingsFile); err != nil {
		_ = os.Remove(tempPath)
		return err
	}
	appSettings = next
	return nil
}

func storeSettings(next Settings) error {
	settingsMu.Lock()
	defer settingsMu.Unlock()
	// Закрепления меняются только через /profiles/toggle-pin, поэтому не
	// затираем их значением из устаревшего снимка.
	next.PinnedProfiles = append([]string{}, appSettings.PinnedProfiles...)
	return writeSettingsLocked(next)
}

func setLastProfile(profile string) {
	settingsMu.Lock()
	defer settingsMu.Unlock()
	if appSettings.LastProfile == profile {
		return
	}
	next := appSettings
	next.PinnedProfiles = append([]string{}, appSettings.PinnedProfiles...)
	next.LastProfile = profile
	if err := writeSettingsLocked(next); err != nil {
		logLine("save last profile failed: %v", err)
	}
}

// pinnedProfileSet возвращает набор закреплённых профилей (в нижнем регистре).
func pinnedProfileSet() map[string]bool {
	settings := currentSettings()
	set := make(map[string]bool, len(settings.PinnedProfiles))
	for _, name := range settings.PinnedProfiles {
		set[strings.ToLower(name)] = true
	}
	return set
}

// setPinnedProfile закрепляет или открепляет .bat в settings.json.
func setPinnedProfile(name string, pinned bool) error {
	target, err := validateProfileName(name)
	if err != nil {
		return err
	}
	settingsMu.Lock()
	defer settingsMu.Unlock()
	next := appSettings
	next.PinnedProfiles = append([]string{}, appSettings.PinnedProfiles...)
	list := next.PinnedProfiles
	found := -1
	for index, item := range list {
		if strings.EqualFold(item, target) {
			found = index
			break
		}
	}
	if pinned {
		if found < 0 {
			list = append(list, target)
		}
	} else if found >= 0 {
		list = append(list[:found], list[found+1:]...)
	}
	next.PinnedProfiles = list
	return writeSettingsLocked(next)
}

// ---------------------------------------------------------------------------
// Автозапуск с Windows (HKCU\...\Run)
// ---------------------------------------------------------------------------

func autostartRegistered() bool {
	out, err := hiddenCommand("reg", "query", runRegistryKey, "/v", runRegistryValue).CombinedOutput()
	if err != nil {
		return false
	}
	return strings.Contains(strings.ToLower(string(out)), strings.ToLower(runRegistryValue))
}

func setAutostart(exePath string) error {
	exePath = strings.TrimSpace(strings.Trim(exePath, `"`))
	if exePath == "" || !fileExists(exePath) {
		return errors.New("не удалось определить путь к obhodfot.exe для автозапуска")
	}
	value := `"` + exePath + `"`
	out, err := hiddenCommand(
		"reg", "add", runRegistryKey,
		"/v", runRegistryValue,
		"/t", "REG_SZ",
		"/d", value,
		"/f",
	).CombinedOutput()
	if err != nil {
		return fmt.Errorf("reg add: %v (%s)", err, strings.TrimSpace(string(out)))
	}
	return nil
}

func removeAutostart() error {
	if !autostartRegistered() {
		return nil
	}
	out, err := hiddenCommand(
		"reg", "delete", runRegistryKey,
		"/v", runRegistryValue,
		"/f",
	).CombinedOutput()
	if err != nil {
		return fmt.Errorf("reg delete: %v (%s)", err, strings.TrimSpace(string(out)))
	}
	return nil
}

// migrateAutostartDefaults один раз включает автозапуск приложения и обхода
// после обновления со старых версий, где эти флаги по умолчанию были выключены.
// Дальше пользователь может выключить их в настройках — маркер не даст
// включить их повторно.
func migrateAutostartDefaults() {
	marker := filepath.Join(cacheDir(), "autostart_v14.migrated")
	if fileExists(marker) {
		return
	}
	settingsMu.Lock()
	next := appSettings
	next.AutostartWindows = true
	next.AutostartBypass = true
	err := writeSettingsLocked(next)
	if err == nil {
		appSettings = next
	}
	settingsMu.Unlock()
	if err == nil {
		_ = os.WriteFile(marker, []byte("1\n"), 0o644)
		logLine("autostart defaults migrated: windows=true bypass=true")
	} else {
		logLine("autostart defaults migration skipped: %v", err)
	}
}

func coreAutostartRegistered() bool {
	return hiddenCommand("schtasks", "/Query", "/TN", coreAutostartTask).Run() == nil
}

// registerCoreAutostart создаёт задачу планировщика для фонового запуска
// core.exe при входе в Windows с правами администратора — без запроса UAC.
func registerCoreAutostart() error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	exe, err = filepath.Abs(exe)
	if err != nil {
		return err
	}
	if !fileExists(exe) {
		return errors.New("не найден core.exe для автозапуска")
	}
	out, err := hiddenCommand(
		"schtasks", "/Create",
		"/TN", coreAutostartTask,
		"/TR", `"`+exe+`"`,
		"/SC", "ONLOGON",
		"/RL", "HIGHEST",
		"/F",
	).CombinedOutput()
	if err != nil {
		return fmt.Errorf("schtasks create: %v (%s)", err, strings.TrimSpace(string(out)))
	}
	return nil
}

func removeCoreAutostart() error {
	if !coreAutostartRegistered() {
		return nil
	}
	out, err := hiddenCommand(
		"schtasks", "/Delete",
		"/TN", coreAutostartTask,
		"/F",
	).CombinedOutput()
	if err != nil {
		return fmt.Errorf("schtasks delete: %v (%s)", err, strings.TrimSpace(string(out)))
	}
	return nil
}

// detectAppExe ищет obhodfot.exe рядом с core.exe и в соседних папках.
func detectAppExe() string {
	exe, err := os.Executable()
	if err != nil {
		return ""
	}
	base := filepath.Dir(exe)
	dirs := []string{
		base,
		filepath.Dir(base),
		filepath.Dir(filepath.Dir(base)),
	}
	if engineRoot != "" {
		dirs = append(dirs,
			filepath.Dir(engineRoot),
			filepath.Dir(filepath.Dir(engineRoot)),
		)
	}
	seen := map[string]bool{}
	for _, dir := range dirs {
		if dir == "" || seen[dir] {
			continue
		}
		seen[dir] = true
		candidate := filepath.Join(dir, "obhodfot.exe")
		if fileExists(candidate) {
			return candidate
		}
	}
	return exe
}

// ---------------------------------------------------------------------------
// DNS (Cloudflare 1.1.1.1 / DoH)
// ---------------------------------------------------------------------------

type netAdapter struct {
	Name  string `json:"Name"`
	Index int    `json:"InterfaceIndex"`
}

type dnsReport struct {
	Interfaces []string `json:"interfaces"`
	Method     string   `json:"method"`
	DOH        bool     `json:"doh"`
	Warnings   []string `json:"warnings,omitempty"`
}

// runPowerShell запускает скрытый PowerShell. Вывод возвращается как есть.
func runPowerShell(script string) (string, error) {
	const prefix = `[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; `
	cmd := hiddenCommand(
		"powershell",
		"-NoProfile",
		"-NonInteractive",
		"-ExecutionPolicy", "Bypass",
		"-WindowStyle", "Hidden",
		"-Command", prefix+script,
	)
	out, err := cmd.CombinedOutput()
	text := strings.TrimSpace(string(out))
	if err != nil {
		if text == "" {
			text = err.Error()
		}
		return "", errors.New(text)
	}
	return text, nil
}

// activeAdapters перечисляет физические подключённые интерфейсы.
// JSON кодируется в Base64, чтобы не зависеть от кодовой страницы консоли.
func activeAdapters() ([]netAdapter, error) {
	script := `$ErrorActionPreference='SilentlyContinue';` +
		`$items = @(Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' } | Select-Object Name, InterfaceIndex);` +
		`$json = ConvertTo-Json -InputObject $items -Compress;` +
		`[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))`
	out, err := runPowerShell(script)
	if err != nil {
		return nil, err
	}
	out = strings.TrimSpace(out)
	if out == "" {
		return nil, errors.New("пустой ответ PowerShell")
	}
	raw, err := base64.StdEncoding.DecodeString(out)
	if err != nil {
		return nil, fmt.Errorf("base64: %v", err)
	}
	text := strings.TrimSpace(strings.TrimPrefix(string(raw), "\ufeff"))
	if text == "" || text == "null" {
		return nil, nil
	}

	var parsed []netAdapter
	if strings.HasPrefix(text, "[") {
		if err := json.Unmarshal(raw, &parsed); err != nil {
			return nil, err
		}
	} else {
		var single netAdapter
		if err := json.Unmarshal(raw, &single); err != nil {
			return nil, err
		}
		parsed = append(parsed, single)
	}

	result := make([]netAdapter, 0, len(parsed))
	for _, adapter := range parsed {
		if strings.TrimSpace(adapter.Name) == "" || adapter.Index <= 0 {
			continue
		}
		result = append(result, netAdapter{
			Name:  strings.TrimSpace(adapter.Name),
			Index: adapter.Index,
		})
	}
	return result, nil
}

func runNetsh(args ...string) (string, error) {
	out, err := hiddenCommand("netsh", args...).CombinedOutput()
	text := strings.TrimSpace(string(out))
	if err != nil {
		if text == "" {
			text = err.Error()
		}
		return text, errors.New(text)
	}
	return text, nil
}

// dnsBackupEntry — состояние DNS до включения защиты, чтобы при выключении
// вернуть ровно то, что было (DHCP или статические серверы провайдера).
type dnsBackupEntry struct {
	Name   string   `json:"name"`
	Index  int      `json:"index"`
	Static bool     `json:"static"`
	IPv4   []string `json:"ipv4"`
	IPv6   []string `json:"ipv6"`
}

// captureDNSBackup запоминает текущие DNS-серверы всех активных интерфейсов.
// Вызывается только перед первой установкой Cloudflare DNS.
func captureDNSBackup() {
	if dnsBackupFile == "" || fileExists(dnsBackupFile) {
		return
	}
	script := `$ErrorActionPreference='SilentlyContinue';` +
		`$items = foreach ($a in (Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' })) {` +
		`$reg = Get-ItemProperty ("HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\" + $a.InterfaceGuid);` +
		`$v4 = @((Get-DnsClientServerAddress -InterfaceIndex $a.InterfaceIndex -AddressFamily IPv4).ServerAddresses | Where-Object { $_ });` +
		`$v6 = @((Get-DnsClientServerAddress -InterfaceIndex $a.InterfaceIndex -AddressFamily IPv6).ServerAddresses | Where-Object { $_ });` +
		`[pscustomobject]@{ name=$a.Name; index=$a.InterfaceIndex; static=[bool]$reg.NameServer; ipv4=$v4; ipv6=$v6 } };` +
		`$json = ConvertTo-Json -InputObject @($items) -Compress;` +
		`[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))`
	out, err := runPowerShell(script)
	if err != nil {
		logLine("dns backup failed: %v", err)
		return
	}
	raw, err := base64.StdEncoding.DecodeString(strings.TrimSpace(out))
	if err != nil {
		logLine("dns backup decode failed: %v", err)
		return
	}
	if err := os.WriteFile(dnsBackupFile, raw, 0o644); err != nil {
		logLine("dns backup write failed: %v", err)
		return
	}
	logLine("dns backup saved: %s", string(raw))
}

// restoreDNSBackup возвращает DNS, сохранённые перед включением защиты.
// Возвращает имена восстановленных интерфейсов.
func restoreDNSBackup() []string {
	data, err := os.ReadFile(dnsBackupFile)
	if err != nil {
		return nil
	}
	var entries []dnsBackupEntry
	if err := json.Unmarshal(data, &entries); err != nil {
		return nil
	}

	restored := make([]string, 0, len(entries))
	for _, entry := range entries {
		name := strings.TrimSpace(entry.Name)
		if name == "" {
			continue
		}
		if !entry.Static || len(entry.IPv4) == 0 {
			if _, err := runNetsh("interface", "ipv4", "set", "dnsservers",
				"name="+name, "source=dhcp"); err != nil {
				continue
			}
			_, _ = runNetsh("interface", "ipv6", "set", "dnsservers",
				"name="+name, "source=dhcp")
			restored = append(restored, name)
			continue
		}

		servers := cleanDNSServers(entry.IPv4)
		if len(servers) == 0 {
			continue
		}
		if _, err := runNetsh("interface", "ipv4", "set", "dnsservers",
			"name="+name, "source=static", "address="+servers[0],
			"register=primary", "validate=no"); err != nil {
			continue
		}
		for index, server := range servers[1:] {
			_, _ = runNetsh("interface", "ipv4", "add", "dnsservers",
				"name="+name, "address="+server,
				"index="+strconv.Itoa(index+2), "validate=no")
		}
		if v6 := cleanDNSServers(entry.IPv6); len(v6) > 0 {
			if _, err := runNetsh("interface", "ipv6", "set", "dnsservers",
				"name="+name, "source=static", "address="+v6[0],
				"register=primary", "validate=no"); err == nil {
				for index, server := range v6[1:] {
					_, _ = runNetsh("interface", "ipv6", "add", "dnsservers",
						"name="+name, "address="+server,
						"index="+strconv.Itoa(index+2), "validate=no")
				}
			}
		}
		restored = append(restored, name)
	}
	return restored
}

// cleanDNSServers убирает пустые значения и дубликаты.
func cleanDNSServers(values []string) []string {
	seen := map[string]bool{}
	result := make([]string, 0, len(values))
	for _, value := range values {
		value = strings.TrimSpace(value)
		if value == "" || seen[value] {
			continue
		}
		seen[value] = true
		result = append(result, value)
	}
	return result
}

// enableDNS ставит Cloudflare DNS на все активные интерфейсы и, если ОС
// умеет (Windows 11), включает DoH через netsh dns add encryption.
func enableDNS() (dnsReport, error) {
	report := dnsReport{Interfaces: []string{}, Method: "netsh"}
	adapters, err := activeAdapters()
	if err != nil {
		return report, fmt.Errorf("не удалось получить список сетевых интерфейсов: %v", err)
	}
	if len(adapters) == 0 {
		return report, errors.New("не найден активный сетевой интерфейс")
	}

	// Запоминаем исходные DNS, чтобы выключение вернуло их один в один.
	captureDNSBackup()

	var failures []string
	for _, adapter := range adapters {
		applied := false
		if _, err := runNetsh(
			"interface", "ipv4", "set", "dnsservers",
			"name="+adapter.Name,
			"source=static",
			"address="+cloudflareDNS1,
			"register=primary",
			"validate=no",
		); err == nil {
			_, _ = runNetsh("interface", "ipv4", "add", "dnsservers",
				"name="+adapter.Name, "address="+cloudflareDNS2, "index=2", "validate=no")
			_, _ = runNetsh("interface", "ipv6", "set", "dnsservers",
				"name="+adapter.Name, "source=static", "address="+cloudflareDNS1v6,
				"register=primary", "validate=no")
			_, _ = runNetsh("interface", "ipv6", "add", "dnsservers",
				"name="+adapter.Name, "address="+cloudflareDNS2v6, "index=2", "validate=no")
			applied = true
		} else {
			script := fmt.Sprintf(
				`Set-DnsClientServerAddress -InterfaceIndex %d -ServerAddresses @('%s','%s','%s','%s')`,
				adapter.Index, cloudflareDNS1, cloudflareDNS2, cloudflareDNS1v6, cloudflareDNS2v6,
			)
			if _, psErr := runPowerShell(script); psErr == nil {
				applied = true
				report.Method = "powershell"
			} else {
				failures = append(failures, fmt.Sprintf("%s: %v", adapter.Name, psErr))
			}
		}
		if applied {
			report.Interfaces = append(report.Interfaces, adapter.Name)
		}
	}

	dohOK := 0
	for _, server := range []string{cloudflareDNS1, cloudflareDNS2, cloudflareDNS1v6, cloudflareDNS2v6} {
		if _, err := runNetsh(
			"dns", "add", "encryption",
			"server="+server,
			"dohtemplate="+dohTemplate,
			"autoupgrade=yes",
			"udpfallback=no",
		); err == nil {
			dohOK++
		}
	}
	report.DOH = dohOK > 0
	if dohOK == 0 {
		report.Warnings = append(report.Warnings,
			"DoH-профиль недоступен (нужна Windows 11) — включён быстрый DNS 1.1.1.1")
	}
	if len(report.Interfaces) == 0 {
		return report, fmt.Errorf("не удалось применить DNS: %s", strings.Join(failures, "; "))
	}
	if len(failures) > 0 {
		report.Warnings = append(report.Warnings, failures...)
	}
	return report, nil
}

// removeDoHProfiles удаляет DoH-профили Cloudflare, добавленные защитой.
func removeDoHProfiles() {
	for _, server := range []string{cloudflareDNS1, cloudflareDNS2, cloudflareDNS1v6, cloudflareDNS2v6} {
		_, _ = runNetsh("dns", "delete", "encryption", "server="+server)
	}
}

// disableDNS возвращает DNS, которые были до включения защиты: статические
// серверы провайдера или автоматические от DHCP.
func disableDNS() (dnsReport, error) {
	report := dnsReport{Interfaces: []string{}, Method: "netsh"}

	// 1. Есть снимок исходного состояния — возвращаем его один в один.
	if restored := restoreDNSBackup(); len(restored) > 0 {
		removeDoHProfiles()
		_ = os.Remove(dnsBackupFile)
		report.Interfaces = append(report.Interfaces, restored...)
		report.Method = "restore"
		return report, nil
	}

	// 2. Снимка нет — стандартный возврат на DHCP.
	adapters, err := activeAdapters()
	if err != nil {
		return report, fmt.Errorf("не удалось получить список сетевых интерфейсов: %v", err)
	}
	if len(adapters) == 0 {
		return report, errors.New("не найден активный сетевой интерфейс")
	}

	var failures []string
	for _, adapter := range adapters {
		applied := false
		if _, err := runNetsh("interface", "ipv4", "set", "dnsservers",
			"name="+adapter.Name, "source=dhcp"); err == nil {
			applied = true
		}
		_, _ = runNetsh("interface", "ipv6", "set", "dnsservers",
			"name="+adapter.Name, "source=dhcp")
		if !applied {
			script := fmt.Sprintf(
				`Set-DnsClientServerAddress -InterfaceIndex %d -ResetServerAddresses -ErrorAction SilentlyContinue`,
				adapter.Index,
			)
			if _, psErr := runPowerShell(script); psErr == nil {
				applied = true
				report.Method = "powershell"
			} else {
				failures = append(failures, fmt.Sprintf("%s: %v", adapter.Name, psErr))
			}
		}
		if applied {
			report.Interfaces = append(report.Interfaces, adapter.Name)
		}
	}

	removeDoHProfiles()

	if len(report.Interfaces) == 0 {
		return report, fmt.Errorf("не удалось вернуть DNS на DHCP: %s", strings.Join(failures, "; "))
	}
	return report, nil
}

// dnsActiveNow — быстрая проверка реального состояния DNS через ipconfig.
func dnsActiveNow() bool {
	out, err := hiddenCommand("ipconfig", "/all").Output()
	if err != nil {
		return currentSettings().DNSProtection
	}
	return strings.Contains(string(out), cloudflareDNS1)
}

// ---------------------------------------------------------------------------
// Списки доменов
// ---------------------------------------------------------------------------

// aiDomains — сервисы, которым нужен устойчивый DPI-обход.
var aiDomains = []string{
	// ChatGPT / OpenAI
	"chatgpt.com", "chat.openai.com", "openai.com", "api.openai.com",
	"auth.openai.com", "auth0.openai.com", "cdn.openai.com",
	"platform.openai.com", "oaistatic.com", "oaiusercontent.com",
	// Gemini / Google AI
	"gemini.google.com", "aistudio.google.com", "makersuite.google.com",
	"generativelanguage.googleapis.com", "bard.google.com",
	"notebooklm.google.com",
	// Claude / Anthropic
	"claude.ai", "api.anthropic.com", "anthropic.com", "console.anthropic.com",
	"claudeusercontent.com",
	// OpenCode
	"opencode.ai", "api.opencode.ai", "models.dev",
	// DeepSeek
	"deepseek.com", "chat.deepseek.com", "api.deepseek.com", "cdn.deepseek.com",
	// прочие ИИ-чаты
	"perplexity.ai", "www.perplexity.ai", "copilot.microsoft.com",
	"grok.com", "x.ai", "api.x.ai", "poe.com",
}

// blockedGeneralDomains — то, что провайдер в РФ режет чаще всего.
var blockedGeneralDomains = []string{
	// YouTube
	"youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be",
	"youtube-nocookie.com", "ytimg.com", "i.ytimg.com", "s.ytimg.com",
	"googlevideo.com", "yt.be",
	// Discord
	"discord.com", "discordapp.com", "discordapp.net", "discord.gg",
	"discord.media", "discordcdn.com", "discordactivities.com",
	"gateway.discord.gg", "cdn.discordapp.com", "media.discordapp.net",
	// соцсети
	"x.com", "twitter.com", "t.co", "twimg.com",
	"instagram.com", "cdninstagram.com", "facebook.com", "fbcdn.net",
	"telegram.org", "t.me", "web.telegram.org",
	// заблокированные медиа/сервисы
	"rutracker.org", "nnmclub.to", "libgen.is", "z-lib.io",
}

// ruExcludeDomains — российские домены: их нельзя трогать, пинг должен быть 0.
var ruExcludeDomains = []string{
	".ru", ".рф", ".xn--p1ai",
	"vk.com", "vk.ru", "vk.me", "vkvideo.ru", "userapi.com",
	"ok.ru", "mail.ru", "mycdn.me", "okcdn.ru", "odkl.ru",
	"yandex.ru", "yandex.com", "yandex.net", "ya.ru", "yastatic.net",
	"dzen.ru", "kinopoisk.ru", "rutube.ru", "ria.ru", "rbc.ru",
	"gosuslugi.ru", "mos.ru", "nalog.ru", "gov.ru",
	"sber.ru", "sberbank.ru", "tbank.ru", "vtb.ru", "alfabank.ru",
	"ozon.ru", "wildberries.ru", "avito.ru", "dns-shop.ru", "citilink.ru",
	"mts.ru", "megafon.ru", "beeline.ru", "t2.ru", "tele2.ru",
	"rostelecom.ru", "domru.ru", "russianpost.ru", "2ip.ru", "habr.ru",
}

// gameExcludeDomains — Fortnite / Epic / античит: строго нативный маршрут.
var gameExcludeDomains = []string{
	"epicgames.com", "www.epicgames.com", "epicgames.dev",
	"fortnite.com", "www.fortnite.com", "unrealengine.com",
	"easyanticheat.net", "easyanticheat.com", "eac-cdn.com",
	"battlepass.ru", "steamcommunity.com", "steampowered.com",
	"riotgames.com", "riotcdn.net", "leagueoflegends.com", "playvalorant.com",
	"xboxlive.com", "minecraft.net",
}

type listMutation struct {
	added   int
	removed int
	total   int
}

func listPath(name string) string {
	return filepath.Join(listsDir, name)
}

func readListLines(path string) ([]string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return []string{}, nil
		}
		return nil, err
	}
	text := strings.TrimPrefix(string(data), "\ufeff")
	text = strings.ReplaceAll(text, "\r\n", "\n")
	text = strings.ReplaceAll(text, "\r", "\n")
	lines := strings.Split(text, "\n")
	if len(lines) > 0 && strings.TrimSpace(lines[len(lines)-1]) == "" {
		lines = lines[:len(lines)-1]
	}
	return lines, nil
}

func normalizeListKey(line string) string {
	value := strings.TrimSpace(line)
	value = strings.TrimPrefix(value, "^")
	value = strings.TrimSpace(value)
	return strings.ToLower(value)
}

func countListDomains(path string) int {
	lines, err := readListLines(path)
	if err != nil {
		return 0
	}
	seen := map[string]bool{}
	for _, line := range lines {
		if strings.HasPrefix(strings.TrimSpace(line), "#") {
			continue
		}
		key := normalizeListKey(line)
		if key != "" {
			seen[key] = true
		}
	}
	return len(seen)
}

// ensureListDomains добавляет отсутствующие домены и (если removeKeys задан)
// вычищает конфликтующие записи. Возвращает честную статистику.
func ensureListDomains(name string, add []string, removeKeys map[string]bool) (listMutation, error) {
	var result listMutation
	path := listPath(name)
	lines, err := readListLines(path)
	if err != nil {
		return result, err
	}

	existing := make(map[string]bool, len(lines)+len(add))
	kept := make([]string, 0, len(lines)+len(add))
	for _, line := range lines {
		key := normalizeListKey(line)
		isComment := strings.HasPrefix(strings.TrimSpace(line), "#")
		if key != "" && !isComment && removeKeys[key] {
			result.removed++
			continue
		}
		if key != "" && !isComment {
			existing[key] = true
		}
		kept = append(kept, line)
	}
	for _, domain := range add {
		key := normalizeListKey(domain)
		if key == "" || existing[key] {
			continue
		}
		existing[key] = true
		kept = append(kept, key)
		result.added++
	}
	result.total = len(existing)

	if result.added == 0 && result.removed == 0 && fileExists(path) {
		return result, nil
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return result, err
	}
	payload := strings.Join(kept, "\n")
	if payload != "" {
		payload += "\n"
	}
	temp := path + ".tmp"
	if err := os.WriteFile(temp, []byte(payload), 0o644); err != nil {
		_ = os.Remove(temp)
		return result, err
	}
	if err := os.Rename(temp, path); err != nil {
		_ = os.Remove(temp)
		return result, err
	}
	return result, nil
}

type listsReport struct {
	Checked       int    `json:"checked"`
	Added         int    `json:"added"`
	Removed       int    `json:"removed"`
	ExcludedAdded int    `json:"excluded_added"`
	Total         int    `json:"total"`
	ExcludedTotal int    `json:"excluded_total"`
	UpdatedAt     string `json:"updated_at"`
	GeneralFile   string `json:"general_file"`
	ExcludeFile   string `json:"exclude_file"`
}

func updateDomainLists() (listsReport, error) {
	listsMu.Lock()
	defer listsMu.Unlock()

	report := listsReport{
		UpdatedAt:   time.Now().Format(time.RFC3339),
		GeneralFile: listPath("list-general.txt"),
		ExcludeFile: listPath("list-exclude.txt"),
	}
	report.Checked = countListDomains(listPath("list-general.txt"))

	generalAdd := make([]string, 0, len(aiDomains)+len(blockedGeneralDomains))
	generalAdd = append(generalAdd, aiDomains...)
	generalAdd = append(generalAdd, blockedGeneralDomains...)
	general, err := ensureListDomains("list-general.txt", generalAdd, nil)
	if err != nil {
		return report, err
	}
	report.Added = general.added
	report.Total = general.total

	// Отдельный список для ИИ-сервисов: используется правилом AI TLS.
	if _, aiErr := ensureListDomains("list-ai.txt", aiDomains, nil); aiErr != nil {
		logLine("list-ai update failed: %v", aiErr)
	}

	excludeAdd := make([]string, 0, len(ruExcludeDomains)+len(gameExcludeDomains))
	excludeAdd = append(excludeAdd, ruExcludeDomains...)
	excludeAdd = append(excludeAdd, gameExcludeDomains...)
	removeAI := make(map[string]bool, len(aiDomains))
	for _, domain := range aiDomains {
		removeAI[normalizeListKey(domain)] = true
	}
	exclude, err := ensureListDomains("list-exclude.txt", excludeAdd, removeAI)
	if err != nil {
		return report, err
	}
	report.ExcludedAdded = exclude.added
	report.Removed = exclude.removed
	report.ExcludedTotal = exclude.total
	return report, nil
}

// ---------------------------------------------------------------------------
// Пресет «ИИ + Игры (РФ)»: игровые UDP-порты не трогаем
// ---------------------------------------------------------------------------

func isGameUDPPort(value string) bool {
	if value == "5222" {
		return true
	}
	if port, err := strconv.Atoi(value); err == nil {
		return port >= 9000 && port <= 9100
	}
	parts := strings.SplitN(value, "-", 2)
	if len(parts) == 2 {
		start, err1 := strconv.Atoi(strings.TrimSpace(parts[0]))
		end, err2 := strconv.Atoi(strings.TrimSpace(parts[1]))
		if err1 == nil && err2 == nil {
			return start <= 9100 && end >= 9000
		}
	}
	return false
}

func stripGameUDPPortsFromLine(line string) (string, bool) {
	for _, prefix := range []string{"--wf-udp-out=", "--wf-udp="} {
		idx := strings.Index(line, prefix)
		if idx < 0 {
			continue
		}
		start := idx + len(prefix)
		end := start
		for end < len(line) {
			c := line[end]
			if c == ' ' || c == '\t' || c == '^' || c == '\r' {
				break
			}
			end++
		}
		spec := line[start:end]
		parts := strings.Split(spec, ",")
		kept := make([]string, 0, len(parts))
		changed := false
		for _, part := range parts {
			part = strings.TrimSpace(part)
			if part == "" {
				continue
			}
			if isGameUDPPort(part) {
				changed = true
				continue
			}
			kept = append(kept, part)
		}
		if !changed {
			return line, false
		}
		if len(kept) == 0 {
			kept = append(kept, "443")
		}
		return line[:start] + strings.Join(kept, ",") + line[end:], true
	}
	return line, false
}

// stripGameUDPPorts убирает 9000-9100 и 5222 из UDP-фильтра winws2,
// чтобы Fortnite шёл нативным маршрутом (0 мс добавочной задержки).
func stripGameUDPPorts(content string) (string, bool) {
	lines := strings.Split(content, "\n")
	changedAny := false
	for i, line := range lines {
		updated, changed := stripGameUDPPortsFromLine(line)
		if changed {
			lines[i] = updated
			changedAny = true
		}
	}
	if !changedAny {
		return content, false
	}
	patched := strings.Join(lines, "\n")
	if !strings.Contains(patched, "rem game-udp-native") {
		patched = strings.TrimRight(patched, "\r\n") +
			"\r\nrem game-udp-native: 9000-9100, 5222 (Fortnite / native routing)\r\n"
	}
	return patched, true
}

func applyPresetToProfile(content string) (string, bool) {
	lower := strings.ToLower(content)
	if !strings.Contains(lower, "ai_games_ru") && !strings.Contains(lower, "preset: ai") {
		return content, false
	}
	patched, _ := stripGameUDPPorts(content)
	return patched, true
}

type optimizeReport struct {
	Profiles      int      `json:"profiles"`
	Patched       []string `json:"patched_profiles"`
	GeneralAdded  int      `json:"general_added"`
	ExcludedAdded int      `json:"excluded_added"`
	Total         int      `json:"total"`
	ExcludedTotal int      `json:"excluded_total"`
	UpdatedAt     string   `json:"updated_at"`
}

func optimizePresets() (optimizeReport, error) {
	report := optimizeReport{Patched: []string{}}
	lists, err := updateDomainLists()
	if err != nil {
		return report, err
	}
	report.GeneralAdded = lists.Added
	report.ExcludedAdded = lists.ExcludedAdded
	report.Total = lists.Total
	report.ExcludedTotal = lists.ExcludedTotal
	report.UpdatedAt = lists.UpdatedAt

	names := listProfileNames()
	opMu.Lock()
	defer opMu.Unlock()
	for _, name := range names {
		path := filepath.Join(profilesDir, name)
		content := readProfileContent(path)
		if strings.TrimSpace(content) == "" {
			continue
		}
		report.Profiles++
		patched, changed := stripGameUDPPorts(content)
		if !changed {
			continue
		}
		backup := path + ".bak"
		if !fileExists(backup) {
			_ = os.WriteFile(backup, []byte(content), 0o644)
		}
		if err := writeFileAtomic(path, []byte(normalizeProfileContent(patched))); err != nil {
			logLine("preset patch failed: %s: %v", name, err)
			continue
		}
		report.Patched = append(report.Patched, name)
	}
	if len(report.Patched) > 0 {
		logLine("preset patch applied to: %s", strings.Join(report.Patched, ", "))
	}
	return report, nil
}

// ---------------------------------------------------------------------------
// Автоподбор лучшего .bat
// ---------------------------------------------------------------------------

var autotestURLs = []string{
	"https://www.youtube.com",
	"https://discord.com",
	"https://chat.deepseek.com",
	"https://chatgpt.com",
}

type autotestCheck struct {
	URL       string `json:"url"`
	OK        bool   `json:"ok"`
	LatencyMs int    `json:"latency_ms"`
	Error     string `json:"error,omitempty"`
}

type autotestResult struct {
	Profile   string          `json:"profile"`
	Passed    int             `json:"passed"`
	Total     int             `json:"total"`
	LatencyMs int             `json:"latency_ms"`
	Checks    []autotestCheck `json:"checks,omitempty"`
	Error     string          `json:"error,omitempty"`
}

type autotestState struct {
	Running       bool             `json:"running"`
	Current       string           `json:"current"`
	CurrentIndex  int              `json:"current_index"`
	TotalProfiles int              `json:"total_profiles"`
	Results       []autotestResult `json:"results"`
	Best          string           `json:"best"`
	BestLatency   int              `json:"best_latency"`
	Applied       bool             `json:"applied"`
	Message       string           `json:"message,omitempty"`
	Error         string           `json:"error,omitempty"`
	StartedAt     string           `json:"started_at,omitempty"`
	FinishedAt    string           `json:"finished_at,omitempty"`
}

func emptyAutotestState() autotestState {
	return autotestState{Results: []autotestResult{}}
}

func snapshotAutotest() autotestState {
	autoMu.Lock()
	defer autoMu.Unlock()
	copied := autoState
	copied.Results = append([]autotestResult{}, autoState.Results...)
	return copied
}

func mutateAutotest(mutate func(*autotestState)) {
	autoMu.Lock()
	mutate(&autoState)
	autoMu.Unlock()
}

func autotestRunning() bool {
	autoMu.Lock()
	defer autoMu.Unlock()
	return autoState.Running
}

func beginAutotest() error {
	if !isAdmin() {
		return errors.New("требуются права администратора")
	}
	// opMu сериализует переход: ни start/stop, ни автоподбор не могут
	// провалидировать состояние и вклиниться друг в друга.
	opMu.Lock()
	defer opMu.Unlock()
	autoMu.Lock()
	if autoState.Running {
		autoMu.Unlock()
		return errors.New("автоподбор уже выполняется")
	}
	autoState = autotestState{
		Running:   true,
		Results:   []autotestResult{},
		StartedAt: time.Now().Format(time.RFC3339),
		Message:   "Автоподбор запущен",
	}
	cancel := make(chan struct{})
	autoCancel = cancel
	autoMu.Unlock()

	go runAutotest(cancel)
	return nil
}

func finishAutotest(best string, latency int, message string, failure error) {
	mutateAutotest(func(state *autotestState) {
		state.Running = false
		state.Current = ""
		state.Best = best
		state.BestLatency = latency
		state.Message = message
		state.Applied = best != "" && failure == nil
		if failure != nil {
			state.Error = failure.Error()
		} else {
			state.Error = ""
		}
		state.FinishedAt = time.Now().Format(time.RFC3339)
		autoCancel = nil
	})
	logLine("autotest finished: best=%q latency=%d err=%v", best, latency, failure)
}

func betterAutotestResult(candidate, current autotestResult) bool {
	if candidate.Passed != current.Passed {
		return candidate.Passed > current.Passed
	}
	if candidate.LatencyMs != current.LatencyMs {
		return candidate.LatencyMs < current.LatencyMs
	}
	return strings.ToLower(candidate.Profile) < strings.ToLower(current.Profile)
}

func runAutotest(cancel <-chan struct{}) {
	defer func() {
		if recovered := recover(); recovered != nil {
			finishAutotest("", 0, "", fmt.Errorf("сбой автоподбора: %v", recovered))
		}
	}()

	names := listProfileNames()
	mutateAutotest(func(state *autotestState) {
		state.TotalProfiles = len(names)
	})
	if len(names) == 0 {
		finishAutotest("", 0, "", errors.New("в папке profiles нет .bat файлов"))
		return
	}

	mu.Lock()
	previous := activeProfile
	mu.Unlock()

	best := autotestResult{}
	hasBest := false
	cancelled := false

	for index, name := range names {
		select {
		case <-cancel:
			cancelled = true
		default:
		}
		if cancelled {
			break
		}

		mutateAutotest(func(state *autotestState) {
			state.Current = name
			state.CurrentIndex = index
			state.Message = fmt.Sprintf("Тест: %s (%d/%d)", name, index+1, len(names))
		})
		logLine("autotest: testing %s", name)
		result := testProfileOnce(name)
		mutateAutotest(func(state *autotestState) {
			state.Results = append(state.Results, result)
		})
		if result.Passed > 0 && (!hasBest || betterAutotestResult(result, best)) {
			best = result
			hasBest = true
		}
	}

	if cancelled {
		restorePreviousProfile(previous)
		finishAutotest("", 0, "Автоподбор отменён", nil)
		return
	}
	if !hasBest {
		restorePreviousProfile(previous)
		finishAutotest("", 0, "", errors.New("ни один профиль не открыл проверяемые ресурсы"))
		return
	}

	applyErr := applyProfileNow(best.Profile)
	message := fmt.Sprintf("Лучший: %s (%d мс)", best.Profile, best.LatencyMs)
	if applyErr != nil {
		message = fmt.Sprintf("Лучший: %s (%d мс), но применить не удалось: %v",
			best.Profile, best.LatencyMs, applyErr)
	}
	finishAutotest(best.Profile, best.LatencyMs, message, applyErr)
}

func testProfileOnce(name string) autotestResult {
	result := autotestResult{Profile: name, Checks: []autotestCheck{}}
	batPath := filepath.Join(profilesDir, name)

	opMu.Lock()
	if !killEngineLocked() {
		opMu.Unlock()
		result.Error = "не удалось остановить " + winwsImage
		result.Total = len(autotestURLs)
		return result
	}
	time.Sleep(120 * time.Millisecond)
	_, startErr := launchProfile(batPath)
	opMu.Unlock()

	if startErr != nil {
		result.Error = "не удалось запустить: " + startErr.Error()
		result.Total = len(autotestURLs)
		return result
	}

	// Даём winws2.exe 500 мс, затем до 1 секунды ждём появления процесса.
	time.Sleep(500 * time.Millisecond)
	if !isEngineRunningNow() {
		for i := 0; i < 5; i++ {
			time.Sleep(200 * time.Millisecond)
			if isEngineRunningNow() {
				break
			}
		}
	}
	if !isEngineRunningNow() {
		opMu.Lock()
		killEngineLocked()
		opMu.Unlock()
		result.Error = strings.TrimSpace(logTail(400))
		if result.Error == "" {
			result.Error = winwsImage + " не запустился"
		}
		result.Total = len(autotestURLs)
		return result
	}

	result.Checks = runConnectivityChecks()
	totalLatency := 0
	okCount := 0
	for _, check := range result.Checks {
		if check.OK {
			okCount++
			totalLatency += check.LatencyMs
		}
	}
	result.Passed = okCount
	result.Total = len(result.Checks)
	if okCount > 0 {
		result.LatencyMs = totalLatency / okCount
	}
	if result.LatencyMs < 1 {
		result.LatencyMs = 1
	}

	opMu.Lock()
	killEngineLocked()
	opMu.Unlock()
	return result
}

func runConnectivityChecks() []autotestCheck {
	results := make([]autotestCheck, len(autotestURLs))
	transport := &http.Transport{
		Proxy:                 nil,
		ForceAttemptHTTP2:     true,
		TLSHandshakeTimeout:   5 * time.Second,
		ResponseHeaderTimeout: 5 * time.Second,
		IdleConnTimeout:       10 * time.Second,
		MaxIdleConns:          16,
		MaxIdleConnsPerHost:   2,
	}
	client := &http.Client{
		Timeout:   5 * time.Second,
		Transport: transport,
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	defer transport.CloseIdleConnections()

	var wg sync.WaitGroup
	for index, url := range autotestURLs {
		wg.Add(1)
		go func(index int, url string) {
			defer wg.Done()
			started := time.Now()
			response, err := client.Get(url)
			latency := int(time.Since(started).Milliseconds())
			if latency < 1 {
				latency = 1
			}
			if err == nil {
				_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, 4096))
				_ = response.Body.Close()
				results[index] = autotestCheck{URL: url, OK: true, LatencyMs: latency}
				return
			}
			message := err.Error()
			if len(message) > 160 {
				message = message[:160]
			}
			results[index] = autotestCheck{URL: url, OK: false, LatencyMs: latency, Error: message}
		}(index, url)
	}

	wg.Wait()
	return results
}

// applyProfileNow убивает текущий фильтр и применяет указанный профиль.
func applyProfileNow(name string) error {
	if _, err := validateProfileName(name); err != nil {
		return err
	}
	path := filepath.Join(profilesDir, name)
	if !fileExists(path) {
		return fmt.Errorf("профиль не найден: %s", name)
	}
	opMu.Lock()
	defer opMu.Unlock()
	if !killEngineLocked() {
		return errors.New("не удалось остановить предыдущий " + winwsImage)
	}
	time.Sleep(150 * time.Millisecond)
	pid, err := startProfileLocked(name)
	if err != nil {
		return err
	}
	logLine("profile applied: %s (cmd pid %d)", name, pid)
	return nil
}

func restorePreviousProfile(previous string) {
	if previous == "" {
		return
	}
	if _, err := validateProfileName(previous); err != nil {
		return
	}
	if !fileExists(filepath.Join(profilesDir, previous)) {
		return
	}
	if err := applyProfileNow(previous); err != nil {
		logLine("restore previous profile failed: %v", err)
	}
}

// ---------------------------------------------------------------------------
// Логирование
// ---------------------------------------------------------------------------

func logLine(format string, args ...any) {
	logMu.Lock()
	defer logMu.Unlock()

	file, err := os.OpenFile(logFile, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return
	}
	defer file.Close()
	_, _ = fmt.Fprintf(file, "%s  %s\n",
		time.Now().Format("2006-01-02 15:04:05"),
		fmt.Sprintf(format, args...))
}

func rotateLog() {
	if info, err := os.Stat(logFile); err == nil && info.Size() > 1<<20 {
		_ = os.Remove(logFile + ".old")
		_ = os.Rename(logFile, logFile+".old")
	}
}

func logTail(limit int) string {
	data, err := os.ReadFile(engineLog)
	if err != nil || len(data) == 0 {
		return ""
	}
	text := strings.TrimSpace(string(data))
	if len(text) > limit {
		text = text[len(text)-limit:]
	}
	text = strings.ReplaceAll(text, "\r", "")
	text = strings.ReplaceAll(text, "\n", " | ")
	return strings.TrimSpace(text)
}

// ---------------------------------------------------------------------------
// Процессы
// ---------------------------------------------------------------------------

func hiddenCommand(name string, args ...string) *exec.Cmd {
	cmd := exec.Command(name, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{
		HideWindow:    true,
		CreationFlags: createNoWindow,
	}
	return cmd
}

var (
	engineCheckMu  sync.Mutex
	engineCheckAt  time.Time
	engineCheckVal bool
)

// isEngineRunning проверяет, что winws2.exe реально висит в памяти.
// Короткий кэш нужен, чтобы частый /status не запускал tasklist каждый раз.
func isEngineRunning() bool {
	return checkEngineRunning(true)
}

// isEngineRunningNow — проверка без кэша для запуска/остановки/удаления.
func isEngineRunningNow() bool {
	return checkEngineRunning(false)
}

func checkEngineRunning(useCache bool) bool {
	engineCheckMu.Lock()
	defer engineCheckMu.Unlock()
	if useCache && time.Since(engineCheckAt) < 3*time.Second {
		return engineCheckVal
	}
	cmd := hiddenCommand("tasklist", "/FI", "IMAGENAME eq "+winwsImage, "/NH", "/FO", "CSV")
	out, err := cmd.Output()
	engineCheckVal = err == nil && strings.Contains(strings.ToLower(string(out)), strings.ToLower(winwsImage))
	engineCheckAt = time.Now()
	return engineCheckVal
}

func invalidateEngineCheck() {
	engineCheckMu.Lock()
	engineCheckAt = time.Time{}
	engineCheckMu.Unlock()
}

func killImage(image string) {
	cmd := hiddenCommand("taskkill", "/F", "/T", "/IM", image)
	_, _ = cmd.CombinedOutput()
}

// killEngineLocked убивает фильтр и дожидается выгрузки WinDivert.
// Возвращает true, только если процесс движка действительно завершился;
// при неудаче активный профиль и core_state.json сохраняются.
// Вызывать только с захваченным opMu.
func killEngineLocked() bool {
	mu.Lock()
	cmd := engineCmd
	engineCmd = nil
	mu.Unlock()

	killImage(winwsImage)
	killImage(legacyImage)

	if cmd != nil && cmd.Process != nil {
		_ = cmd.Process.Kill()
	}

	for i := 0; i < 30; i++ {
		if !isEngineRunningNow() {
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	if isEngineRunningNow() {
		logLine("killEngine: %s still running after kill", winwsImage)
		return false
	}

	mu.Lock()
	activeProfile = ""
	mu.Unlock()
	clearState()
	invalidateEngineCheck()
	return true
}

func killEngine() {
	opMu.Lock()
	defer opMu.Unlock()
	killEngineLocked()
}

func launchProfile(batPath string) (*exec.Cmd, error) {
	cmd := exec.Command("cmd.exe", "/C", batPath)
	cmd.Dir = profilesDir
	cmd.SysProcAttr = &syscall.SysProcAttr{
		HideWindow:    true,
		CreationFlags: createNoWindow,
	}

	// Вывод профиля пишем в лог: если winws2 не поднялся, покажем хвост.
	var logHandle *os.File
	if handle, err := os.OpenFile(engineLog, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644); err == nil {
		logHandle = handle
		cmd.Stdout = handle
		cmd.Stderr = handle
	}

	if err := cmd.Start(); err != nil {
		if logHandle != nil {
			_ = logHandle.Close()
		}
		return nil, err
	}

	mu.Lock()
	engineCmd = cmd
	mu.Unlock()

	go func() {
		waitErr := cmd.Wait()
		if logHandle != nil {
			_ = logHandle.Close()
		}

		mu.Lock()
		if engineCmd == cmd {
			engineCmd = nil
			activeProfile = ""
			mu.Unlock()
			clearState()
		} else {
			mu.Unlock()
		}

		invalidateEngineCheck()
		if waitErr != nil {
			logLine("engine process finished: %v", waitErr)
		} else {
			logLine("engine process finished")
		}
	}()

	return cmd, nil
}

// startProfileLocked запускает .bat и ждёт появления winws2.exe.
// Вызывать только с захваченным opMu.
func startProfileLocked(name string) (int, error) {
	batPath := filepath.Join(profilesDir, name)

	if !killEngineLocked() {
		return 0, fmt.Errorf("не удалось остановить предыдущий %s", winwsImage)
	}
	time.Sleep(150 * time.Millisecond)

	cmd, err := launchProfile(batPath)
	if err != nil {
		return 0, fmt.Errorf("не удалось запустить профиль: %v", err)
	}

	started := false
	time.Sleep(400 * time.Millisecond)
	if isEngineRunningNow() {
		started = true
	} else {
		for i := 0; i < 8; i++ {
			time.Sleep(200 * time.Millisecond)
			if isEngineRunningNow() {
				started = true
				break
			}
		}
	}

	if !started {
		killEngineLocked()
		detail := logTail(1200)
		message := winwsImage + " не запустился"
		if detail != "" {
			message += ": " + detail
		}
		return 0, errors.New(message)
	}

	pid := 0
	if cmd.Process != nil {
		pid = cmd.Process.Pid
	}
	mu.Lock()
	activeProfile = name
	mu.Unlock()
	invalidateEngineCheck()
	saveState(name)
	setLastProfile(name)
	return pid, nil
}

// ---------------------------------------------------------------------------
// Профили
// ---------------------------------------------------------------------------

func validateProfileName(raw string) (string, error) {
	name := strings.TrimSpace(raw)
	if name == "" {
		return "", errors.New("имя профиля пустое")
	}
	if len(name) > 120 {
		return "", errors.New("слишком длинное имя профиля")
	}
	if name != filepath.Base(name) || strings.ContainsAny(name, `/\`) {
		return "", errors.New("недопустимое имя профиля")
	}
	if strings.Contains(name, "..") {
		return "", errors.New("недопустимое имя профиля")
	}
	if strings.ContainsAny(name, `:*?"<>|`) {
		return "", errors.New("недопустимое имя профиля")
	}
	// cmd.exe воспринимает эти символы как служебные даже внутри аргумента
	// без кавычек — запрещаем их в именах .bat.
	if strings.ContainsAny(name, "&^%()!`\r\n\t") {
		return "", errors.New("недопустимое имя профиля")
	}
	if !strings.EqualFold(filepath.Ext(name), ".bat") {
		return "", errors.New("профиль должен быть .bat файлом")
	}
	if strings.TrimSuffix(name, filepath.Ext(name)) == "" {
		return "", errors.New("недопустимое имя профиля")
	}
	return name, nil
}

// profileRank задаёт порядок: maintroll.bat, trollN, maintlstrollN, остальные.
func profileRank(name string) (group int, number int) {
	lower := strings.ToLower(name)
	if lower == systemProfile {
		return 0, 0
	}
	if strings.HasPrefix(lower, "troll") && strings.HasSuffix(lower, ".bat") {
		digits := strings.TrimSuffix(strings.TrimPrefix(lower, "troll"), ".bat")
		if digits != "" {
			if value, err := strconv.Atoi(digits); err == nil {
				return 1, value
			}
		}
	}
	if strings.HasPrefix(lower, "maintlstroll") && strings.HasSuffix(lower, ".bat") {
		digits := strings.TrimSuffix(strings.TrimPrefix(lower, "maintlstroll"), ".bat")
		if value, err := strconv.Atoi(digits); err == nil {
			return 2, value
		}
	}
	return 3, 0
}

func sortProfileNames(names []string) {
	sort.SliceStable(names, func(i, j int) bool {
		groupI, numberI := profileRank(names[i])
		groupJ, numberJ := profileRank(names[j])
		if groupI != groupJ {
			return groupI < groupJ
		}
		if numberI != numberJ && (groupI == 1 || groupI == 2) {
			return numberI < numberJ
		}
		return strings.ToLower(names[i]) < strings.ToLower(names[j])
	})
}

func listProfileNames() []string {
	entries, err := os.ReadDir(profilesDir)
	if err != nil {
		return []string{}
	}
	names := make([]string, 0, len(entries))
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		name := entry.Name()
		if !strings.EqualFold(filepath.Ext(name), ".bat") {
			continue
		}
		names = append(names, name)
	}
	sortProfileNames(names)
	return names
}

func readProfileContent(path string) string {
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	text := string(data)
	// Убираем UTF-8 BOM, чтобы редактор не показывал мусор.
	text = strings.TrimPrefix(text, "\ufeff")
	return text
}

func normalizeProfileContent(content string) string {
	if strings.ContainsRune(content, '\x00') {
		content = strings.ReplaceAll(content, "\x00", "")
	}
	content = strings.ReplaceAll(content, "\r\n", "\n")
	content = strings.ReplaceAll(content, "\r", "\n")
	content = strings.TrimRight(content, "\n")
	content += "\n"
	return strings.ReplaceAll(content, "\n", "\r\n")
}

// ---------------------------------------------------------------------------
// Кастомные профили (окно «Создать»)
// ---------------------------------------------------------------------------

type customServiceTemplate struct {
	Name    string
	Domains []string
	Ports   []string
}

// serviceCatalog повторяет каталог из lib/main.dart. Ключ — slug из CDN.
var serviceCatalog = map[string]customServiceTemplate{
	"youtube": {
		Name:    "YouTube",
		Domains: []string{"youtube.com", "googlevideo.com", "ytimg.com", "youtu.be"},
	},
	"discord": {
		Name:    "Discord",
		Domains: []string{"discord.com", "discord.gg", "discordapp.com", "discord.media"},
		Ports:   []string{"UDP 50000-65535"},
	},
	"telegram": {
		Name:    "Telegram",
		Domains: []string{"telegram.org", "t.me", "tdesktop.com"},
	},
	"soundcloud": {
		Name:    "SoundCloud",
		Domains: []string{"soundcloud.com", "sndcdn.com"},
	},
	"spotify": {
		Name:    "Spotify",
		Domains: []string{"spotify.com", "scdn.co", "spotifycdn.com"},
	},
	"roblox": {
		Name:    "Roblox (Войс)",
		Domains: []string{"roblox.com", "rbxcdn.com", "rbxinfra.net"},
		Ports:   []string{"UDP 49152-65535"},
	},
	"fortnite": {
		Name:    "Fortnite (EOS и EAC)",
		Domains: []string{"fortnite.com", "epicgames.com", "epicgames.dev", "easyanticheat.net", "eac-cdn.com"},
	},
	"rust": {
		Name:    "Rust (Серверы и EAC)",
		Domains: []string{"facepunch.com", "rust.facepunch.com", "easyanticheat.net", "eac-cdn.com", "epicgames.dev"},
	},
	"supercell": {
		Name:    "Brawl Stars / Supercell",
		Domains: []string{"supercell.com", "brawlstarsgame.com", "clashroyaleapp.com", "clashofclans.com"},
	},
	"deadbydaylight": {
		Name:    "Dead by Daylight",
		Domains: []string{"deadbydaylight.com", "bhvrdbd.com", "easyanticheat.net"},
	},
	"ea": {
		Name:    "EA App / Apex",
		Domains: []string{"ea.com", "origin.com", "respawn.com"},
	},
	"ubisoft": {
		Name:    "Ubisoft Connect",
		Domains: []string{"ubisoft.com", "ubi.com"},
	},
	"battledotnet": {
		Name:    "Battle.net",
		Domains: []string{"battle.net", "blizzard.com", "blz-contentstack.com"},
	},
	"rockstargames": {
		Name:    "GTA Online",
		Domains: []string{"rockstargames.com", "rsg.sc"},
	},
	"minecraft": {
		Name:    "Minecraft",
		Domains: []string{"minecraft.net", "mojang.com", "modrinth.com", "curseforge.com"},
	},
	"vrchat": {
		Name:    "VRChat",
		Domains: []string{"vrchat.com", "vrchat.cloud"},
	},
	"instagram": {
		Name:    "Instagram / Threads",
		Domains: []string{"instagram.com", "cdninstagram.com", "threads.net"},
	},
	"x": {
		Name:    "X (Twitter)",
		Domains: []string{"x.com", "twitter.com", "twimg.com", "t.co"},
	},
	"patreon": {
		Name:    "Patreon",
		Domains: []string{"patreon.com", "patreonusercontent.com"},
	},
	"deepseek": {
		Name:    "DeepSeek",
		Domains: []string{"deepseek.com", "chat.deepseek.com", "api.deepseek.com"},
	},
	"gnubash": {
		Name:    "OpenCode",
		Domains: []string{"opencode.ai", "api.opencode.ai"},
	},
	"figma": {
		Name:    "Figma / Canva / Notion",
		Domains: []string{"figma.com", "canva.com", "notion.so", "miro.com"},
	},
	"openai": {
		Name:    "ChatGPT",
		Domains: []string{"chatgpt.com", "openai.com", "oaistatic.com", "oaiusercontent.com", "auth.openai.com"},
	},
	"googlegemini": {
		Name:    "Gemini",
		Domains: []string{"gemini.google.com", "aistudio.google.com", "generativelanguage.googleapis.com"},
	},
	"anthropic": {
		Name:    "Claude",
		Domains: []string{"claude.ai", "anthropic.com", "claudeusercontent.com"},
	},
	"perplexity": {
		Name:    "Perplexity",
		Domains: []string{"perplexity.ai", "www.perplexity.ai"},
	},
	"grok": {
		Name:    "Grok / xAI",
		Domains: []string{"grok.com", "x.ai", "api.x.ai"},
	},
}

var cyrillicToLatin = map[rune]string{
	'а': "a", 'б': "b", 'в': "v", 'г': "g", 'д': "d", 'е': "e", 'ё': "e",
	'ж': "zh", 'з': "z", 'и': "i", 'й': "y", 'к': "k", 'л': "l", 'м': "m",
	'н': "n", 'о': "o", 'п': "p", 'р': "r", 'с': "s", 'т': "t", 'у': "u",
	'ф': "f", 'х': "h", 'ц': "ts", 'ч': "ch", 'ш': "sh", 'щ': "sch",
	'ъ': "", 'ы': "y", 'ь': "", 'э': "e", 'ю': "yu", 'я': "ya",
	'і': "i", 'ї': "i", 'є': "e", 'ґ': "g",
}

// slugifyName превращает произвольное название в безопасное латинское имя.
func slugifyName(raw string) string {
	var builder strings.Builder
	lastUnderscore := false
	for _, char := range strings.ToLower(strings.TrimSpace(raw)) {
		piece := ""
		switch {
		case (char >= 'a' && char <= 'z') || (char >= '0' && char <= '9'):
			piece = string(char)
		case char == ' ' || char == '-' || char == '_' || char == '.':
			piece = "_"
		default:
			if mapped, ok := cyrillicToLatin[char]; ok {
				piece = mapped
			}
		}
		if piece == "" {
			continue
		}
		if piece == "_" {
			if builder.Len() == 0 || lastUnderscore {
				continue
			}
			builder.WriteByte('_')
			lastUnderscore = true
			continue
		}
		builder.WriteString(piece)
		lastUnderscore = false
	}
	slug := strings.Trim(builder.String(), "_")
	if len(slug) > 32 {
		slug = strings.TrimRight(slug[:32], "_")
	}
	if slug == "" {
		slug = "profile"
	}
	return slug
}

func uniqueCustomNames(base string) (string, string, error) {
	for attempt := 1; attempt <= 999; attempt++ {
		slug := base
		if attempt > 1 {
			slug = fmt.Sprintf("%s_%d", base, attempt)
		}
		batName := "custom_" + slug + ".bat"
		listName := "list-custom-" + slug + ".txt"
		if fileExists(filepath.Join(profilesDir, batName)) {
			continue
		}
		if fileExists(filepath.Join(listsDir, listName)) {
			continue
		}
		return batName, listName, nil
	}
	return "", "", errors.New("не удалось подобрать свободное имя для custom-профиля")
}

func validDomainToken(value string) bool {
	value = strings.Trim(value, ".-")
	if value == "" || len(value) > 253 || !strings.Contains(value, ".") {
		return false
	}
	for _, label := range strings.Split(value, ".") {
		if label == "" || len(label) > 63 {
			return false
		}
		for index, char := range label {
			if (char >= 'a' && char <= 'z') || (char >= '0' && char <= '9') || char == '-' {
				if char == '-' && (index == 0 || index == len(label)-1) {
					return false
				}
				continue
			}
			return false
		}
	}
	return true
}

// parseDomainTokens вытаскивает домены из строки, списка или списка URL.
func parseDomainTokens(raw string) []string {
	fields := strings.FieldsFunc(raw, func(char rune) bool {
		return char == ',' || char == ';' || char == '\n' || char == '\r' || char == ' ' || char == '\t'
	})
	result := make([]string, 0, len(fields))
	seen := map[string]bool{}
	for _, field := range fields {
		value := strings.ToLower(strings.TrimSpace(field))
		value = strings.TrimPrefix(value, "https://")
		value = strings.TrimPrefix(value, "http://")
		if slash := strings.IndexByte(value, '/'); slash >= 0 {
			value = value[:slash]
		}
		if colon := strings.IndexByte(value, ':'); colon >= 0 {
			value = value[:colon]
		}
		value = strings.TrimPrefix(value, "*.")
		value = strings.Trim(value, ".-")
		if !validDomainToken(value) || seen[value] {
			continue
		}
		seen[value] = true
		result = append(result, value)
	}
	return result
}

type portInterval struct {
	start int
	end   int
}

func parsePortToken(token string) (portInterval, bool) {
	token = strings.TrimSpace(token)
	if token == "" {
		return portInterval{}, false
	}
	if dash := strings.IndexByte(token, '-'); dash > 0 {
		left, errLeft := strconv.Atoi(strings.TrimSpace(token[:dash]))
		right, errRight := strconv.Atoi(strings.TrimSpace(token[dash+1:]))
		if errLeft != nil || errRight != nil || left < 1 || right > 65535 || left > right {
			return portInterval{}, false
		}
		return portInterval{start: left, end: right}, true
	}
	value, err := strconv.Atoi(token)
	if err != nil || value < 1 || value > 65535 {
		return portInterval{}, false
	}
	return portInterval{start: value, end: value}, true
}

func mergePortList(current string, extra []string) string {
	intervals := []portInterval{}
	others := []string{}
	otherSeen := map[string]bool{}
	appendToken := func(token string) {
		token = strings.TrimSpace(token)
		if token == "" {
			return
		}
		if value, ok := parsePortToken(token); ok {
			intervals = append(intervals, value)
			return
		}
		if !otherSeen[token] {
			otherSeen[token] = true
			others = append(others, token)
		}
	}
	for _, token := range strings.Split(current, ",") {
		appendToken(token)
	}
	for _, token := range extra {
		appendToken(token)
	}
	if len(intervals) == 0 {
		return strings.Join(others, ",")
	}
	sort.Slice(intervals, func(i, j int) bool {
		return intervals[i].start < intervals[j].start
	})
	merged := []portInterval{intervals[0]}
	for _, item := range intervals[1:] {
		last := &merged[len(merged)-1]
		if item.start <= last.end+1 {
			if item.end > last.end {
				last.end = item.end
			}
			continue
		}
		merged = append(merged, item)
	}
	parts := make([]string, 0, len(merged)+len(others))
	for _, item := range merged {
		if item.start == item.end {
			parts = append(parts, strconv.Itoa(item.start))
		} else {
			parts = append(parts, fmt.Sprintf("%d-%d", item.start, item.end))
		}
	}
	parts = append(parts, others...)
	return strings.Join(parts, ",")
}

func splitPortSpec(raw string) (kind string, value string, ok bool) {
	token := strings.TrimSpace(raw)
	upper := strings.ToUpper(token)
	switch {
	case strings.HasPrefix(upper, "UDP"):
		kind = "udp"
		value = strings.TrimSpace(token[3:])
	case strings.HasPrefix(upper, "TCP"):
		kind = "tcp"
		value = strings.TrimSpace(token[3:])
	default:
		kind = "both"
		value = token
	}
	if _, valid := parsePortToken(value); !valid {
		return "", "", false
	}
	return kind, value, true
}

// collectPorts разбирает custom_ports и добавляет порты к TCP/UDP.
func collectPorts(raw string, tcpExtra, udpExtra *[]string) {
	for _, segment := range strings.FieldsFunc(raw, func(char rune) bool {
		return char == ',' || char == ';' || char == '\n' || char == '\r'
	}) {
		segment = strings.TrimSpace(segment)
		if segment == "" {
			continue
		}
		handle := func(candidate string) {
			kind, value, ok := splitPortSpec(candidate)
			if !ok {
				return
			}
			if kind == "tcp" || kind == "both" {
				*tcpExtra = append(*tcpExtra, value)
			}
			if kind == "udp" || kind == "both" {
				*udpExtra = append(*udpExtra, value)
			}
		}
		if _, _, ok := splitPortSpec(segment); ok {
			handle(segment)
			continue
		}
		for _, token := range strings.Fields(segment) {
			handle(token)
		}
	}
}

func commentSafe(value string) string {
	// В rem-строке .bat символы & | < > ^ % ( ) ! тоже опасны: cmd может
	// выполнить часть комментария как команду. Заменяем их на пробелы.
	replacer := strings.NewReplacer(
		"\r", " ", "\n", " ",
		"&", " ", "|", " ", "<", " ", ">", " ",
		"^", " ", "%", " ", "(", " ", ")", " ", "!", " ",
	)
	return strings.Join(strings.Fields(replacer.Replace(value)), " ")
}

// buildCustomProfile создаёт custom_<slug>.bat и list-custom-<slug>.txt.
func buildCustomProfile(request customProfileRequest) (string, string, []string, error) {
	templatePath := filepath.Join(profilesDir, systemProfile)
	templateBytes, err := os.ReadFile(templatePath)
	if err != nil {
		return "", "", nil, fmt.Errorf("не найден шаблон %s: %v", systemProfile, err)
	}
	text := strings.TrimPrefix(string(templateBytes), "\ufeff")

	domains := parseDomainTokens(request.CustomDomains)
	domainSeen := map[string]bool{}
	for _, domain := range domains {
		domainSeen[domain] = true
	}
	selectedNames := make([]string, 0, len(request.Services))
	tcpExtra := []string{}
	udpExtra := []string{}
	discordSelected := false

	addService := func(rawSlug string) {
		slug := strings.ToLower(strings.TrimSpace(rawSlug))
		template, ok := serviceCatalog[slug]
		if !ok {
			return
		}
		if slug == "discord" {
			discordSelected = true
		}
		selectedNames = append(selectedNames, template.Name)
		for _, domain := range template.Domains {
			if !domainSeen[domain] {
				domainSeen[domain] = true
				domains = append(domains, domain)
			}
		}
		for _, port := range template.Ports {
			collectPorts(port, &tcpExtra, &udpExtra)
		}
	}
	for _, slug := range request.Services {
		addService(slug)
	}
	collectPorts(request.CustomPorts, &tcpExtra, &udpExtra)

	// Если ничего не выбрано, используем общий список — профиль останется рабочим.
	if len(domains) == 0 {
		if data, readErr := os.ReadFile(filepath.Join(listsDir, "list-general.txt")); readErr == nil {
			for _, domain := range parseDomainTokens(string(data)) {
				if !domainSeen[domain] {
					domainSeen[domain] = true
					domains = append(domains, domain)
				}
			}
		}
	}
	if len(domains) == 0 {
		domains = []string{"youtube.com"}
	}

	base := slugifyName(request.Name)
	if strings.TrimSpace(request.Name) == "" && len(selectedNames) > 0 {
		base = slugifyName(selectedNames[0])
	}
	batName, listName, err := uniqueCustomNames(base)
	if err != nil {
		return "", "", nil, err
	}

	// Домены выбранных сервисов — в отдельный список.
	payload := strings.Join(domains, "\r\n") + "\r\n"
	if err := os.MkdirAll(listsDir, 0o755); err != nil {
		return "", "", nil, err
	}
	if err := os.WriteFile(filepath.Join(listsDir, listName), []byte(payload), 0o644); err != nil {
		return "", "", nil, err
	}

	text = strings.ReplaceAll(text, "list-general.txt", listName)
	// В custom-профиле отдельный список ИИ не нужен: правило AI TLS должно
	// работать только с доменами выбранных пользователем сервисов.
	text = strings.ReplaceAll(text, "list-ai.txt", listName)

	lines := strings.Split(text, "\n")
	for index, line := range lines {
		replacePortValue := func(marker string, extra []string) {
			start := strings.Index(line, marker)
			if start < 0 {
				return
			}
			valueStart := start + len(marker)
			rest := line[valueStart:]
			end := strings.IndexAny(rest, " \t")
			value := rest
			suffix := ""
			if end >= 0 {
				value = rest[:end]
				suffix = rest[end:]
			}
			lines[index] = line[:valueStart] + mergePortList(strings.TrimSpace(value), extra) + suffix
		}
		switch {
		case strings.Contains(line, "--wf-tcp-out="):
			replacePortValue("--wf-tcp-out=", tcpExtra)
		case strings.Contains(line, "--wf-udp-out="):
			replacePortValue("--wf-udp-out=", udpExtra)
		case discordSelected && strings.Contains(line, "--filter-udp=19294-19344,50000-50100"):
			lines[index] = strings.Replace(line, "50000-50100", "50000-65535", 1)
		}
	}
	text = strings.Join(lines, "\n")

	header := []string{
		"rem custom profile: " + commentSafe(request.Name),
		"rem app: " + commentSafe(request.Exe),
		"rem services: " + commentSafe(strings.Join(selectedNames, ", ")),
	}
	headerLines := strings.Split(text, "\n")
	for index, line := range headerLines {
		if strings.Contains(line, "obhodfot core profile") {
			combined := make([]string, 0, len(headerLines)+len(header))
			combined = append(combined, headerLines[:index+1]...)
			combined = append(combined, header...)
			combined = append(combined, headerLines[index+1:]...)
			headerLines = combined
			break
		}
	}
	text = strings.Join(headerLines, "\n")

	// Исключения обязательны: игровой трафик не должен идти через фильтр.
	if !strings.Contains(text, "--hostlist-exclude=") || !strings.Contains(text, "--ipset-exclude=") {
		_ = os.Remove(filepath.Join(listsDir, listName))
		return "", "", nil, errors.New("в шаблоне maintroll.bat нет обязательных исключений list-exclude/ipset-exclude")
	}

	content := normalizeProfileContent(text)
	batPath := filepath.Join(profilesDir, batName)
	if err := writeFileAtomic(batPath, []byte(content)); err != nil {
		_ = os.Remove(filepath.Join(listsDir, listName))
		return "", "", nil, err
	}

	return batName, listName, selectedNames, nil
}

// ---------------------------------------------------------------------------
// Реальная проверка доступности сервисов
// ---------------------------------------------------------------------------

var defaultCheckURLs = []string{
	"https://www.youtube.com",
	"https://discord.com",
	"https://rust.facepunch.com",
	"https://www.fortnite.com",
	"https://chat.deepseek.com",
	"https://chatgpt.com",
}

type serviceCheckResult struct {
	URL       string `json:"url"`
	Status    string `json:"status"`
	Code      int    `json:"code"`
	LatencyMS int64  `json:"latency_ms"`
	Error     string `json:"error,omitempty"`
}

func isBlockedHostname(host string) bool {
	if host == "" || host == "localhost" {
		return true
	}
	for _, suffix := range []string{".localhost", ".local", ".internal", ".home.arpa", ".lan"} {
		if strings.HasSuffix(host, suffix) {
			return true
		}
	}
	return false
}

// isPublicIP запрещает внутренние, служебные и документационные диапазоны.
func isPublicIP(ip net.IP) bool {
	if ip == nil {
		return false
	}
	if v4 := ip.To4(); v4 != nil {
		ip = v4
	}
	if ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() ||
		ip.IsLinkLocalMulticast() || ip.IsUnspecified() || ip.IsMulticast() {
		return false
	}
	if v4 := ip.To4(); v4 != nil {
		switch {
		case v4[0] == 0:
			return false
		case v4[0] == 100 && v4[1] >= 64 && v4[1] <= 127: // CGNAT
			return false
		case v4[0] == 192 && v4[1] == 0 && v4[2] == 0: // 192.0.0.0/24
			return false
		case v4[0] == 198 && (v4[1] == 18 || v4[1] == 19): // benchmarking
			return false
		case v4[0] >= 224:
			return false
		}
		return true
	}
	// Документационный IPv6 2001:db8::/32.
	if len(ip) == net.IPv6len && ip[0] == 0x20 && ip[1] == 0x01 && ip[2] == 0x0d && ip[3] == 0xb8 {
		return false
	}
	return ip.IsGlobalUnicast()
}

var checkDialer = &net.Dialer{
	Timeout:   2 * time.Second,
	KeepAlive: 30 * time.Second,
}

// safeDialContext резолвит имя и подключается только к публичным адресам,
// чтобы DNS-имя не могло перенаправить проверку сервисов во внутреннюю сеть.
func safeDialContext(ctx context.Context, network, address string) (net.Conn, error) {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	host = strings.ToLower(strings.TrimSuffix(strings.TrimSpace(host), "."))
	if ip := net.ParseIP(host); ip != nil {
		if !isPublicIP(ip) {
			return nil, errors.New("внутренние адреса проверять нельзя")
		}
		return checkDialer.DialContext(ctx, network, net.JoinHostPort(ip.String(), port))
	}
	if isBlockedHostname(host) {
		return nil, errors.New("локальные адреса проверять нельзя")
	}

	resolveCtx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	addresses, err := net.DefaultResolver.LookupIPAddr(resolveCtx, host)
	if err != nil {
		return nil, err
	}
	var lastErr error
	for _, entry := range addresses {
		if !isPublicIP(entry.IP) {
			continue
		}
		conn, dialErr := checkDialer.DialContext(
			ctx, network, net.JoinHostPort(entry.IP.String(), port))
		if dialErr == nil {
			return conn, nil
		}
		lastErr = dialErr
	}
	if lastErr != nil {
		return nil, lastErr
	}
	return nil, errors.New("домен не разрешается в публичный IP")
}

func normalizeCheckURL(raw string) (string, error) {
	value := strings.TrimSpace(raw)
	if value == "" {
		return "", errors.New("пустой URL")
	}
	lower := strings.ToLower(value)
	if !strings.HasPrefix(lower, "http://") && !strings.HasPrefix(lower, "https://") {
		value = "https://" + value
	}
	parsed, err := url.Parse(value)
	if err != nil || parsed.Host == "" {
		return "", errors.New("некорректный URL: " + raw)
	}
	parsed.Scheme = strings.ToLower(parsed.Scheme)
	if parsed.Scheme != "http" && parsed.Scheme != "https" {
		return "", errors.New("поддерживаются только http/https: " + raw)
	}
	host := strings.ToLower(strings.TrimSuffix(parsed.Hostname(), "."))
	if isBlockedHostname(host) {
		return "", errors.New("локальные адреса проверять нельзя: " + raw)
	}
	if ip := net.ParseIP(host); ip != nil {
		if !isPublicIP(ip) {
			return "", errors.New("внутренние адреса проверять нельзя: " + raw)
		}
	} else if !strings.Contains(host, ".") {
		return "", errors.New("локальные адреса проверять нельзя: " + raw)
	}
	if parsed.User != nil {
		return "", errors.New("URL с логином/паролем не поддерживается: " + raw)
	}
	parsed.Fragment = ""
	return parsed.String(), nil
}

func probeHTTP(client *http.Client, method, target string) (int, error) {
	request, err := http.NewRequest(method, target, nil)
	if err != nil {
		return 0, err
	}
	request.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36")
	request.Header.Set("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
	if method == http.MethodGet {
		request.Header.Set("Range", "bytes=0-2047")
	}
	response, err := client.Do(request)
	if err != nil {
		return 0, err
	}
	defer response.Body.Close()
	_, _ = io.CopyN(io.Discard, response.Body, 2048)
	return response.StatusCode, nil
}

func classifyServiceCode(code int) string {
	switch {
	case code >= 200 && code < 400:
		return "working"
	case code >= 400 && code < 500:
		// Сервер ответил (403/429 и другие ограничения) — блокировка не по DPI.
		return "partial"
	default:
		return "broken"
	}
}

func checkServiceURL(client *http.Client, target string) serviceCheckResult {
	started := time.Now()
	code, err := probeHTTP(client, http.MethodHead, target)
	if err != nil || code == http.StatusMethodNotAllowed || code == http.StatusNotImplemented ||
		(code >= 400 && code != http.StatusForbidden && code != http.StatusTooManyRequests) {
		if getCode, getErr := probeHTTP(client, http.MethodGet, target); getErr == nil {
			code, err = getCode, nil
		} else if err == nil {
			err = getErr
		}
	}
	elapsed := time.Since(started).Milliseconds()
	result := serviceCheckResult{
		URL:       target,
		LatencyMS: elapsed,
		Status:    "broken",
	}
	if err != nil || code == 0 {
		if err != nil {
			result.Error = err.Error()
		}
		return result
	}
	result.Code = code
	result.Status = classifyServiceCode(code)
	return result
}

// ---------------------------------------------------------------------------
// HTTP
// ---------------------------------------------------------------------------

type profileItem struct {
	Name    string `json:"name"`
	Content string `json:"content"`
	Pinned  bool   `json:"pinned"`
}

type customProfileRequest struct {
	Name          string   `json:"name"`
	Exe           string   `json:"exe"`
	Services      []string `json:"services"`
	CustomDomains string   `json:"custom_domains"`
	CustomPorts   string   `json:"custom_ports"`
	Pin           bool     `json:"pin"`
	StartNow      bool     `json:"start_now"`
}

type togglePinRequest struct {
	Name string `json:"name"`
}

type checkServicesRequest struct {
	URLs    []string `json:"urls"`
	Domains []string `json:"domains"`
}

type startRequest struct {
	Profile string `json:"profile"`
}

type saveRequest struct {
	Name    string `json:"name"`
	Content string `json:"content"`
}

type deleteRequest struct {
	Name string `json:"name"`
}

type statusResponse struct {
	Running       bool   `json:"running"`
	ActiveProfile string `json:"active_profile"`
	IsAdmin       bool   `json:"is_admin"`
	EngineFound   bool   `json:"engine_found"`
	Autotest      bool   `json:"autotest"`
}

type okResponse struct {
	OK      bool   `json:"ok"`
	Profile string `json:"profile,omitempty"`
	Running bool   `json:"running"`
	Message string `json:"message,omitempty"`
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	enc := json.NewEncoder(w)
	enc.SetEscapeHTML(false)
	_ = enc.Encode(payload)
}

func writeError(w http.ResponseWriter, status int, message string) {
	writeJSON(w, status, map[string]any{
		"ok":    false,
		"error": message,
	})
}

func decodeJSON(r *http.Request, dst any) error {
	decoder := json.NewDecoder(io.LimitReader(r.Body, maxBodyBytes))
	if err := decoder.Decode(dst); err != nil {
		return err
	}
	return nil
}

func requirePost(w http.ResponseWriter, r *http.Request) bool {
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", http.MethodPost)
		writeError(w, http.StatusMethodNotAllowed, "требуется POST")
		return false
	}
	return true
}

func handleStatus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		writeError(w, http.StatusMethodNotAllowed, "требуется GET")
		return
	}

	running := isEngineRunning()
	auto := snapshotAutotest()

	mu.Lock()
	profile := activeProfile
	mu.Unlock()

	if !running {
		profile = ""
	} else if auto.Running {
		// Во время автоподбора реально работает тестируемый профиль,
		// а не предыдущий активный.
		profile = auto.Current
	}

	writeJSON(w, http.StatusOK, statusResponse{
		Running:       running,
		ActiveProfile: profile,
		IsAdmin:       isAdmin(),
		EngineFound:   engineFound(),
		Autotest:      autotestRunning(),
	})
}

func handleProfiles(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		writeError(w, http.StatusMethodNotAllowed, "требуется GET")
		return
	}

	names := listProfileNames()
	pinned := pinnedProfileSet()
	// Порядок: maintroll.bat, закреплённые, остальные.
	sort.SliceStable(names, func(i, j int) bool {
		rank := func(name string) int {
			if strings.EqualFold(name, systemProfile) {
				return 0
			}
			if pinned[strings.ToLower(name)] {
				return 1
			}
			return 2
		}
		left, right := rank(names[i]), rank(names[j])
		if left != right {
			return left < right
		}
		return false
	})

	items := make([]profileItem, 0, len(names))
	for _, name := range names {
		items = append(items, profileItem{
			Name:    name,
			Content: readProfileContent(filepath.Join(profilesDir, name)),
			Pinned:  pinned[strings.ToLower(name)],
		})
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":       true,
		"profiles": items,
		"count":    len(items),
	})
}

func handleCreateCustom(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}

	var request customProfileRequest
	if err := decodeJSON(r, &request); err != nil {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}

	batName, listName, services, err := buildCustomProfile(request)
	if err != nil {
		logLine("create custom failed: %v", err)
		writeError(w, http.StatusInternalServerError, "не удалось создать профиль: "+err.Error())
		return
	}

	pinned := false
	if request.Pin {
		if err := setPinnedProfile(batName, true); err != nil {
			logLine("pin custom profile failed: %v", err)
		} else {
			pinned = true
		}
	}

	started := false
	message := ""
	if request.StartNow {
		switch {
		case !isAdmin():
			message = "профиль создан, но для запуска нужны права администратора"
		case autotestRunning():
			message = "профиль создан, но идёт автоподбор профилей"
		case !fileExists(filepath.Join(binDir, winwsImage)):
			message = "профиль создан, но bin\\" + winwsImage + " не найден"
		default:
			opMu.Lock()
			if autotestRunning() {
				opMu.Unlock()
				message = "профиль создан, но идёт автоподбор профилей"
				break
			}
			logLine("start requested (custom): %s", batName)
			pid, startErr := startProfileLocked(batName)
			opMu.Unlock()
			if startErr != nil {
				message = "профиль создан, но запуск не удался: " + startErr.Error()
				logLine("custom start failed: %s: %v", batName, startErr)
			} else {
				started = true
				logLine("started custom: %s (cmd pid %d)", batName, pid)
			}
		}
	}

	logLine("custom profile created: %s (list %s, services %d)", batName, listName, len(services))
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":       true,
		"profile":  batName,
		"list":     listName,
		"services": services,
		"pinned":   pinned,
		"started":  started,
		"running":  started,
		"message":  message,
	})
}

func handleTogglePin(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}

	var request togglePinRequest
	if err := decodeJSON(r, &request); err != nil {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}
	name, err := validateProfileName(request.Name)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	if !fileExists(filepath.Join(profilesDir, name)) {
		writeError(w, http.StatusNotFound, "профиль не найден: "+name)
		return
	}

	pinned := !pinnedProfileSet()[strings.ToLower(name)]
	if err := setPinnedProfile(name, pinned); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось сохранить закрепление: "+err.Error())
		return
	}
	logLine("profile pin toggled: %s -> %v", name, pinned)
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":     true,
		"name":   name,
		"pinned": pinned,
	})
}

func handleCheckServices(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}

	var request checkServicesRequest
	if err := decodeJSON(r, &request); err != nil && !errors.Is(err, io.EOF) {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}

	targets := make([]string, 0, len(request.URLs)+len(request.Domains))
	targets = append(targets, request.URLs...)
	targets = append(targets, request.Domains...)
	if len(targets) == 0 {
		targets = append(targets, defaultCheckURLs...)
	}
	if len(targets) > maxCheckTargets {
		writeError(w, http.StatusBadRequest, fmt.Sprintf("слишком много адресов для проверки (максимум %d)", maxCheckTargets))
		return
	}

	type checkJob struct {
		target string
		err    error
	}
	jobs := make([]checkJob, 0, len(targets))
	seen := map[string]bool{}
	for _, item := range targets {
		normalized, err := normalizeCheckURL(item)
		if err != nil {
			jobs = append(jobs, checkJob{target: strings.TrimSpace(item), err: err})
			continue
		}
		if seen[normalized] {
			continue
		}
		seen[normalized] = true
		jobs = append(jobs, checkJob{target: normalized})
	}

	results := make([]serviceCheckResult, len(jobs))
	client := &http.Client{
		Timeout: 2500 * time.Millisecond,
		Transport: &http.Transport{
			Proxy:                 nil,
			DialContext:           safeDialContext,
			ForceAttemptHTTP2:     true,
			TLSHandshakeTimeout:   2500 * time.Millisecond,
			ResponseHeaderTimeout: 2500 * time.Millisecond,
			IdleConnTimeout:       10 * time.Second,
			MaxIdleConns:          16,
			MaxIdleConnsPerHost:   2,
		},
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			if len(via) >= 4 {
				return errors.New("слишком много перенаправлений")
			}
			_, err := normalizeCheckURL(req.URL.String())
			return err
		},
	}
	defer client.CloseIdleConnections()

	semaphore := make(chan struct{}, 8)
	var wait sync.WaitGroup
	for index, job := range jobs {
		if job.err != nil {
			results[index] = serviceCheckResult{
				URL:    job.target,
				Status: "broken",
				Error:  job.err.Error(),
			}
			continue
		}
		wait.Add(1)
		go func(index int, target string) {
			defer wait.Done()
			semaphore <- struct{}{}
			defer func() { <-semaphore }()
			results[index] = checkServiceURL(client, target)
		}(index, job.target)
	}
	wait.Wait()

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":         true,
		"checked_at": time.Now().Format(time.RFC3339),
		"results":    results,
	})
}

func handleStart(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	if !isAdmin() {
		writeError(w, http.StatusForbidden, "нет прав администратора: запустите core.exe от имени администратора")
		return
	}
	if autotestRunning() {
		writeError(w, http.StatusConflict, "идёт автоподбор профилей — дождитесь завершения")
		return
	}

	var request startRequest
	if err := decodeJSON(r, &request); err != nil {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}

	name, err := validateProfileName(request.Profile)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}

	batPath := filepath.Join(profilesDir, name)
	if !fileExists(batPath) {
		writeError(w, http.StatusNotFound, "профиль не найден: "+name)
		return
	}
	if !fileExists(filepath.Join(binDir, winwsImage)) {
		writeError(w, http.StatusInternalServerError, "движок не найден: bin\\"+winwsImage)
		return
	}

	opMu.Lock()
	if autotestRunning() {
		opMu.Unlock()
		writeError(w, http.StatusConflict, "идёт автоподбор профилей — дождитесь завершения")
		return
	}
	mu.Lock()
	currentProfile := activeProfile
	mu.Unlock()
	if strings.EqualFold(currentProfile, name) && isEngineRunningNow() {
		opMu.Unlock()
		writeJSON(w, http.StatusOK, okResponse{
			OK:      true,
			Profile: name,
			Running: true,
		})
		return
	}
	logLine("start requested: %s", name)
	pid, err := startProfileLocked(name)
	opMu.Unlock()

	if err != nil {
		logLine("start failed: %s: %v", name, err)
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}

	logLine("started: %s (cmd pid %d)", name, pid)
	writeJSON(w, http.StatusOK, okResponse{
		OK:      true,
		Profile: name,
		Running: true,
	})
}

func handleStop(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	if autotestRunning() {
		writeError(w, http.StatusConflict, "идёт автоподбор профилей — сначала остановите тест")
		return
	}

	opMu.Lock()
	if autotestRunning() {
		opMu.Unlock()
		writeError(w, http.StatusConflict, "идёт автоподбор профилей — сначала остановите тест")
		return
	}
	logLine("stop requested")
	stopped := killEngineLocked()
	opMu.Unlock()

	if !stopped || isEngineRunningNow() {
		writeError(w, http.StatusInternalServerError, winwsImage+" всё ещё работает")
		return
	}

	writeJSON(w, http.StatusOK, okResponse{OK: true, Running: false})
}

func handleSaveProfile(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}

	var request saveRequest
	if err := decodeJSON(r, &request); err != nil {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}

	name, err := validateProfileName(request.Name)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	if strings.EqualFold(name, systemProfile) {
		writeError(w, http.StatusForbidden, "системный профиль maintroll.bat изменять нельзя")
		return
	}
	if strings.TrimSpace(request.Content) == "" {
		writeError(w, http.StatusBadRequest, "содержимое профиля пустое")
		return
	}

	content := normalizeProfileContent(request.Content)
	if patched, isPreset := applyPresetToProfile(content); isPreset {
		content = normalizeProfileContent(patched)
		if _, listErr := updateDomainLists(); listErr != nil {
			logLine("preset list update failed: %v", listErr)
		}
	}

	path := filepath.Join(profilesDir, name)
	if existing, readErr := os.ReadFile(path); readErr == nil {
		backupPath := path + ".bak"
		if _, statErr := os.Stat(backupPath); os.IsNotExist(statErr) {
			_ = os.WriteFile(backupPath, existing, 0o644)
		}
	}
	temp, err := os.CreateTemp(profilesDir, name+".*.tmp")
	if err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось сохранить профиль: "+err.Error())
		return
	}
	tempPath := temp.Name()
	if _, err := temp.Write([]byte(content)); err != nil {
		_ = temp.Close()
		_ = os.Remove(tempPath)
		writeError(w, http.StatusInternalServerError, "не удалось сохранить профиль: "+err.Error())
		return
	}
	if err := temp.Close(); err != nil {
		_ = os.Remove(tempPath)
		writeError(w, http.StatusInternalServerError, "не удалось сохранить профиль: "+err.Error())
		return
	}
	if err := os.Rename(tempPath, path); err != nil {
		_ = os.Remove(tempPath)
		writeError(w, http.StatusInternalServerError, "не удалось сохранить профиль: "+err.Error())
		return
	}

	logLine("profile saved: %s", name)
	writeJSON(w, http.StatusOK, okResponse{OK: true, Profile: name})
}

func handleDeleteProfile(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	if autotestRunning() {
		writeError(w, http.StatusConflict, "идёт автоподбор профилей — дождитесь завершения")
		return
	}

	var request deleteRequest
	if err := decodeJSON(r, &request); err != nil {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}

	name, err := validateProfileName(request.Name)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	if strings.EqualFold(name, systemProfile) {
		writeError(w, http.StatusForbidden, "системный профиль maintroll.bat удалять нельзя")
		return
	}

	path := filepath.Join(profilesDir, name)
	if !fileExists(path) {
		writeError(w, http.StatusNotFound, "профиль не найден: "+name)
		return
	}

	opMu.Lock()
	defer opMu.Unlock()
	if autotestRunning() {
		writeError(w, http.StatusConflict, "идёт автоподбор профилей — дождитесь завершения")
		return
	}

	mu.Lock()
	isActive := strings.EqualFold(activeProfile, name)
	mu.Unlock()

	if isActive {
		if !killEngineLocked() || isEngineRunningNow() {
			writeError(w, http.StatusInternalServerError, "не удалось остановить активный профиль перед удалением")
			return
		}
	}

	if err := os.Remove(path); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось удалить профиль: "+err.Error())
		return
	}
	_ = os.Remove(path + ".bak")
	// Удаляем список, созданный вместе с custom-профилем (list-custom-<slug>.txt).
	lowerName := strings.ToLower(name)
	if strings.HasPrefix(lowerName, "custom_") && strings.HasSuffix(lowerName, ".bat") {
		slug := strings.TrimSuffix(strings.TrimPrefix(lowerName, "custom_"), ".bat")
		if slug != "" {
			_ = os.Remove(filepath.Join(listsDir, "list-custom-"+slug+".txt"))
		}
	}
	if err := setPinnedProfile(name, false); err != nil {
		logLine("unpin deleted profile failed: %v", err)
	}

	logLine("profile deleted: %s", name)
	writeJSON(w, http.StatusOK, okResponse{OK: true, Profile: name})
}

// handleShutdown отвечает, затем гасит фильтр и выходит.
func handleShutdown(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}

	writeJSON(w, http.StatusOK, okResponse{OK: true})
	if flusher, ok := w.(http.Flusher); ok {
		flusher.Flush()
	}

	go func() {
		time.Sleep(100 * time.Millisecond)
		logLine("shutdown requested via API")
		killEngine()
		os.Exit(0)
	}()
}

// ---------------------------------------------------------------------------
// Настройки
// ---------------------------------------------------------------------------

type settingsRequest struct {
	Settings
	AppPath string `json:"app_path"`
}

func handleSettings(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		settings := currentSettings()
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":                   true,
			"settings":             settings,
			"autostart_registered": autostartRegistered(),
			"autostart_target":     detectAppExe(),
			"dns_active":           dnsActiveNow(),
			"run_key":              runRegistryKey,
			"settings_file":        settingsFile,
		})
	case http.MethodPost:
		handleSaveSettings(w, r)
	default:
		w.Header().Set("Allow", http.MethodGet+", "+http.MethodPost)
		writeError(w, http.StatusMethodNotAllowed, "требуется GET или POST")
	}
}

func handleSaveSettings(w http.ResponseWriter, r *http.Request) {
	var request settingsRequest
	if err := decodeJSON(r, &request); err != nil {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}
	if !engineFound() {
		writeError(w, http.StatusInternalServerError, "движок troll_obhodfot не найден")
		return
	}

	current := currentSettings()
	next := request.Settings
	// Закреплённые профили меняются только через /profiles/toggle-pin.
	next.PinnedProfiles = append([]string{}, current.PinnedProfiles...)
	next.LastProfile = strings.TrimSpace(next.LastProfile)
	if next.LastProfile == "" {
		next.LastProfile = current.LastProfile
	}
	if name, err := validateProfileName(next.LastProfile); err == nil {
		next.LastProfile = name
	} else {
		next.LastProfile = ""
	}

	warnings := []string{}
	dnsApplied := dnsReport{Interfaces: []string{}, Method: "unchanged"}

	// Автозапуск: reg add / reg delete в HKCU текущего пользователя.
	if next.AutostartWindows {
		target := strings.TrimSpace(request.AppPath)
		if target == "" {
			target = detectAppExe()
		}
		if strings.EqualFold(filepath.Base(target), "core.exe") {
			writeError(w, http.StatusBadRequest, "для автозапуска нужен obhodfot.exe, а не core.exe")
			return
		}
		if err := setAutostart(target); err != nil {
			writeError(w, http.StatusInternalServerError, "автозапуск: "+err.Error())
			return
		}
		if err := registerCoreAutostart(); err != nil {
			warnings = append(warnings, "фоновый автозапуск core.exe: "+err.Error())
		}
	} else if current.AutostartWindows || autostartRegistered() || coreAutostartRegistered() {
		if err := removeAutostart(); err != nil {
			writeError(w, http.StatusInternalServerError, "автозапуск: "+err.Error())
			return
		}
		if err := removeCoreAutostart(); err != nil {
			warnings = append(warnings, "фоновый автозапуск core.exe: "+err.Error())
		}
	}

	// DNS: при включении — Cloudflare + DoH, при выключении — DHCP.
	if next.DNSProtection != current.DNSProtection {
		if next.DNSProtection {
			report, err := enableDNS()
			if err != nil {
				_, _ = disableDNS()
				writeError(w, http.StatusInternalServerError, "DNS: "+err.Error())
				return
			}
			dnsApplied = report
			warnings = append(warnings, report.Warnings...)
		} else {
			report, err := disableDNS()
			if err != nil {
				writeError(w, http.StatusInternalServerError, "DNS: "+err.Error())
				return
			}
			dnsApplied = report
		}
	}

	if err := storeSettings(next); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось сохранить настройки: "+err.Error())
		return
	}

	logLine("settings saved: autostart=%v bypass=%v tray=%v dns=%v net_restart=%v",
		next.AutostartWindows, next.AutostartBypass, next.MinimizeToTray, next.DNSProtection, next.AutoRestartNetwork)

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":                        true,
		"settings":                  next,
		"warnings":                  warnings,
		"dns":                       dnsApplied,
		"autostart_registered":      autostartRegistered(),
		"core_autostart_registered": coreAutostartRegistered(),
	})
}

// ---------------------------------------------------------------------------
// Списки и пресеты
// ---------------------------------------------------------------------------

func handleUpdateLists(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	report, err := updateDomainLists()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось обновить списки: "+err.Error())
		return
	}
	logLine("lists updated: checked=%d added=%d total=%d exclude_added=%d",
		report.Checked, report.Added, report.Total, report.ExcludedAdded)
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":             true,
		"report":         report,
		"checked":        report.Checked,
		"added":          report.Added,
		"total":          report.Total,
		"excluded_added": report.ExcludedAdded,
	})
}

func handleOptimizePresets(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	report, err := optimizePresets()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось оптимизировать пресеты: "+err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":               true,
		"report":           report,
		"profiles":         report.Profiles,
		"patched_profiles": report.Patched,
		"general_added":    report.GeneralAdded,
		"excluded_added":   report.ExcludedAdded,
	})
}

// ---------------------------------------------------------------------------
// Автоподбор
// ---------------------------------------------------------------------------

func handleAutotestStart(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	if !isAdmin() {
		writeError(w, http.StatusForbidden, "нет прав администратора: запустите core.exe от имени администратора")
		return
	}
	if err := beginAutotest(); err != nil {
		writeError(w, http.StatusConflict, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"running": true,
		"message": "Автоподбор запущен",
	})
}

func handleAutotestStatus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		writeError(w, http.StatusMethodNotAllowed, "требуется GET")
		return
	}
	state := snapshotAutotest()
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":             true,
		"running":        state.Running,
		"current":        state.Current,
		"current_index":  state.CurrentIndex,
		"total_profiles": state.TotalProfiles,
		"results":        state.Results,
		"best":           state.Best,
		"best_latency":   state.BestLatency,
		"applied":        state.Applied,
		"message":        state.Message,
		"error":          state.Error,
		"started_at":     state.StartedAt,
		"finished_at":    state.FinishedAt,
	})
}

func handleAutotestCancel(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}

	autoMu.Lock()
	running := autoState.Running
	cancel := autoCancel
	if running {
		autoState.Message = "Остановка автоподбора..."
		autoCancel = nil
	}
	autoMu.Unlock()

	if running && cancel != nil {
		close(cancel)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"running": running,
	})
}

// ---------------------------------------------------------------------------
// Защита локального API и авто-перезапуск при смене сети
// ---------------------------------------------------------------------------

// localGuard не пускает в loopback-API браузерные страницы (CSRF/DNS
// rebinding) и требует JSON для POST-запросов.
func localGuard(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'")
		w.Header().Set("Cache-Control", "no-store")
		if strings.EqualFold(strings.TrimSpace(r.Header.Get("Sec-Fetch-Site")), "cross-site") {
			writeError(w, http.StatusForbidden, "forbidden fetch site")
			return
		}
		host := r.Host
		if parsedHost, _, err := net.SplitHostPort(host); err == nil {
			host = parsedHost
		}
		host = strings.Trim(strings.ToLower(host), "[]")
		if host != "127.0.0.1" && host != "localhost" && host != "::1" {
			writeError(w, http.StatusForbidden, "forbidden host")
			return
		}
		if origin := strings.TrimSpace(r.Header.Get("Origin")); origin != "" {
			parsed, err := url.Parse(origin)
			originHost := ""
			if err == nil {
				originHost = strings.ToLower(parsed.Hostname())
			}
			if originHost != "127.0.0.1" && originHost != "localhost" && originHost != "::1" {
				writeError(w, http.StatusForbidden, "forbidden origin")
				return
			}
		}
		if r.Method == http.MethodPost &&
			!strings.HasPrefix(strings.ToLower(strings.TrimSpace(r.Header.Get("Content-Type"))), "application/json") {
			writeError(w, http.StatusUnsupportedMediaType, "ожидается Content-Type: application/json")
			return
		}
		next.ServeHTTP(w, r)
	})
}

func handleVersion(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		writeError(w, http.StatusMethodNotAllowed, "требуется GET")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":           true,
		"version":      coreVersion,
		"engine_found": engineFound(),
		"is_admin":     isAdmin(),
	})
}

// networkSignature описывает активные (не loopback) интерфейсы: индекс,
// MAC, флаги и адреса. Смена подписи = смена сети или пробуждение из сна.
func networkSignature() string {
	ifaces, err := net.Interfaces()
	if err != nil {
		return ""
	}
	parts := make([]string, 0, len(ifaces))
	for _, iface := range ifaces {
		if iface.Flags&net.FlagLoopback != 0 {
			continue
		}
		addrs, _ := iface.Addrs()
		addrText := make([]string, 0, len(addrs))
		for _, addr := range addrs {
			addrText = append(addrText, addr.String())
		}
		sort.Strings(addrText)
		parts = append(parts, fmt.Sprintf("%d|%s|%s|%s",
			iface.Index, iface.HardwareAddr.String(), iface.Flags.String(),
			strings.Join(addrText, ",")))
	}
	sort.Strings(parts)
	return strings.Join(parts, ";")
}

func restartActiveForNetworkChange(reason string) {
	if autotestRunning() || !isEngineRunning() {
		// Перезапускаем только реально работающий обход.
		return
	}
	opMu.Lock()
	defer opMu.Unlock()
	if autotestRunning() {
		return
	}
	mu.Lock()
	profile := activeProfile
	mu.Unlock()
	if profile == "" {
		return
	}
	name, err := validateProfileName(profile)
	if err != nil || !fileExists(filepath.Join(profilesDir, name)) {
		return
	}
	logLine("network change (%s): restarting profile %s", reason, name)
	pid, err := startProfileLocked(name)
	if err != nil {
		logLine("network restart failed: %v", err)
		return
	}
	logLine("network restart: %s started (cmd pid %d)", name, pid)
}

// watchNetworkChanges следит за сменой сети и выходом из сна. Если обход был
// активен и настройка auto_restart_network включена — перезапускает профиль.
func watchNetworkChanges() {
	lastSig := networkSignature()
	lastWallMs := time.Now().UnixMilli()
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	for now := range ticker.C {
		sig := networkSignature()
		wallDelta := now.UnixMilli() - lastWallMs
		resumed := wallDelta > 15_000
		lastWallMs = now.UnixMilli()
		changed := sig != lastSig
		networkReturned := lastSig == "" && sig != ""
		if !changed && !resumed {
			continue
		}
		prevSig := lastSig
		lastSig = sig
		if sig == "" || (networkReturned && !resumed) {
			// Сеть пропала — дождёмся появления адресов.
			continue
		}
		reason := "network changed"
		if resumed && !changed {
			reason = "resume from sleep"
		} else if resumed && changed {
			reason = "network changed / resume"
		}
		if prevSig == sig && sig == "" {
			continue
		}
		if !currentSettings().AutoRestartNetwork {
			continue
		}
		if !isAdmin() {
			continue
		}
		go restartActiveForNetworkChange(reason)
	}
}

// ---------------------------------------------------------------------------
// main
// ---------------------------------------------------------------------------

// autoStartProfileOnStartup запускает обход при старте core.exe, если в
// настройках включён автозапуск обхода. Использует последний профиль.
func autoStartProfileOnStartup() {
	settings := currentSettings()
	if !settings.AutostartBypass || !isAdmin() || !engineFound() || autotestRunning() {
		return
	}
	if isEngineRunning() {
		return
	}
	names := listProfileNames()
	if len(names) == 0 {
		return
	}
	profile := strings.TrimSpace(settings.LastProfile)
	if profile == "" || !fileExists(filepath.Join(profilesDir, profile)) {
		profile = names[0]
	}
	if name, err := validateProfileName(profile); err == nil {
		profile = name
	} else {
		return
	}

	opMu.Lock()
	defer opMu.Unlock()
	if autotestRunning() || isEngineRunning() {
		return
	}
	logLine("startup autostart bypass: %s", profile)
	if _, err := startProfileLocked(profile); err != nil {
		logLine("startup autostart bypass failed: %v", err)
	}
}

func main() {
	listenAddress := strings.TrimSpace(os.Getenv("OBHODFOT_ADDR"))
	if listenAddress == "" {
		listenAddress = defaultListenAddress
	}

	engineRoot = resolveEngineRoot()
	binDir = filepath.Join(engineRoot, "bin")
	profilesDir = filepath.Join(engineRoot, "profiles")
	listsDir = filepath.Join(engineRoot, "lists")
	luaDir = filepath.Join(engineRoot, "lua")

	stateFile = filepath.Join(cacheDir(), "core_state.json")
	logFile = filepath.Join(cacheDir(), "core.log")
	engineLog = filepath.Join(cacheDir(), "engine.log")
	settingsFile = filepath.Join(engineRoot, "settings.json")
	dnsBackupFile = filepath.Join(cacheDir(), "dns_backup.json")
	rotateLog()

	appSettings = loadSettings()
	migrateAutostartDefaults()

	logLine("core starting, engine root: %s", engineRoot)
	logLine("admin: %v, engine found: %v", isAdmin(), engineFound())
	logLine("settings: %+v", currentSettings())

	// Восстанавливаем активный профиль, только если процесс действительно жив.
	activeProfile = loadState()
	if activeProfile != "" && !isEngineRunning() {
		activeProfile = ""
		clearState()
	}

	// Автозапуск с Windows: если включён, чиним/обновляем запись в реестре
	// и задачу планировщика для core.exe (запуск без UAC).
	if appSettings.AutostartWindows {
		target := detectAppExe()
		if strings.EqualFold(filepath.Base(target), "core.exe") {
			logLine("startup autostart repair skipped: obhodfot.exe not found, keeping registry value")
		} else if err := setAutostart(target); err != nil {
			logLine("startup autostart repair failed: %v", err)
		}
		if err := registerCoreAutostart(); err != nil {
			logLine("startup core autostart repair failed: %v", err)
		}
	}

	// Актуализируем списки доменов при старте (ИИ, YouTube, Discord, РФ).
	go func() {
		report, err := updateDomainLists()
		if err != nil {
			logLine("startup lists update failed: %v", err)
			return
		}
		logLine("startup lists: checked=%d added=%d total=%d exclude_added=%d",
			report.Checked, report.Added, report.Total, report.ExcludedAdded)
	}()

	mux := http.NewServeMux()
	mux.HandleFunc("/version", handleVersion)
	mux.HandleFunc("/status", handleStatus)
	mux.HandleFunc("/profiles", handleProfiles)
	mux.HandleFunc("/profiles/save", handleSaveProfile)
	mux.HandleFunc("/profiles/delete", handleDeleteProfile)
	mux.HandleFunc("/profiles/create-custom", handleCreateCustom)
	mux.HandleFunc("/profiles/toggle-pin", handleTogglePin)
	mux.HandleFunc("/check-services", handleCheckServices)
	mux.HandleFunc("/start", handleStart)
	mux.HandleFunc("/stop", handleStop)
	mux.HandleFunc("/shutdown", handleShutdown)
	mux.HandleFunc("/settings", handleSettings)
	mux.HandleFunc("/update-lists", handleUpdateLists)
	mux.HandleFunc("/optimize-presets", handleOptimizePresets)
	mux.HandleFunc("/autotest", handleAutotestStart)
	mux.HandleFunc("/autotest/status", handleAutotestStatus)
	mux.HandleFunc("/autotest/cancel", handleAutotestCancel)

	listener, err := net.Listen("tcp", listenAddress)
	if err != nil {
		logLine("listen failed: %v", err)
		os.Exit(1)
	}

	server := &http.Server{
		Handler:           localGuard(mux),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	// Если включён автозапуск обхода — поднимаем сохранённый профиль сразу,
	// не дожидаясь открытия окна приложения.
	go func() {
		time.Sleep(500 * time.Millisecond)
		autoStartProfileOnStartup()
	}()

	// Авто-перезапуск обхода после смены сети или выхода из сна.
	go watchNetworkChanges()

	signalChannel := make(chan os.Signal, 1)
	signal.Notify(signalChannel, os.Interrupt, syscall.SIGTERM)
	go func() {
		<-signalChannel
		logLine("termination signal received")
		killEngine()
		os.Exit(0)
	}()

	logLine("listening on http://%s", listenAddress)
	if err := server.Serve(listener); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logLine("server stopped: %v", err)
		killEngine()
		os.Exit(1)
	}
}
