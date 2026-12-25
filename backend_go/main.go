//go:build windows

// core.exe — фоновый сервис obhodfot.
//
// Только стандартная библиотека Go. Слушает 127.0.0.1:17890, управляет
// winws2.exe (WinDivert-фильтр), хранит настройки в settings.json и отдаёт
// Flutter-интерфейсу состояние, профили, списки и результаты автоподбора.
package main

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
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
	pathpkg "path"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"
	"unsafe"
)

const (
	defaultListenAddress = "127.0.0.1:17890"

	engineDirName = "troll_obhodfot"
	coreVersion   = "1.8.0"

	winwsImage    = "winws2.exe"
	legacyImage   = "winws.exe"
	systemProfile = "maintroll.bat"

	createNoWindow  = 0x08000000
	maxBodyBytes    = 4 << 20 // 4 MiB
	maxCheckTargets = 128

	runRegistryKey    = `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`
	runRegistryValue  = "obhodfot"
	coreAutostartTask = "obhodfot-core"

	apiTokenHeader = "X-Obhodfot-Token"
	apiTokenFile   = "core.token"

	backupFormatVersion = 1
	backupMaxBytes      = 32 << 20
	backupMaxEntries    = 1000
	backupMaxTotalBytes = 64 << 20
	backupMaxFileBytes  = 2 << 20

	dnsProviderCloudflare = "cloudflare"
	dnsProviderGoogle     = "google"
	dnsProviderQuad9      = "quad9"
	dnsProviderAdGuard    = "adguard"
	dnsProviderCustom     = "custom"

	// Telegrams Web/API в РФ блокируются по IP: DNS отдаёт недоступные
	// адреса 149.154.167.99/50/51. Этот адрес Telegram остаётся доступен
	// и обслуживает все веб-домены Telegram с корректными сертификатами.
	telegramHostsIP   = "149.154.167.220"
	hostsBlockBegin   = "# >>> obhodfot telegram >>>"
	hostsBlockEnd     = "# <<< obhodfot telegram <<<"
	hostsBlockComment = "# Managed by obhodfot 1.5. Do not edit this block manually."
)

var (
	engineRoot  string
	binDir      string
	profilesDir string
	listsDir    string
	luaDir      string

	stateFile         string
	logFile           string
	engineLog         string
	settingsFile      string
	autotestCacheFile string

	// dnsBackupFile хранит DNS, которые были до включения защиты.
	dnsBackupFile string

	// hostsFile — системный файл hosts, куда добавляется управляемый блок
	// для Telegram Web/API. В тестах подменяется на временный файл.
	hostsFile string

	hostsMu            sync.Mutex
	telegramHostsError string

	// opMu сериализует операции с процессами (start/stop/autotest/delete).
	opMu sync.Mutex

	// mu защищает активный профиль и ссылку на cmd.
	mu             sync.Mutex
	activeProfile  string
	desiredProfile string
	engineCmd      *exec.Cmd

	// watchdogMu защищает статистику автоматического перезапуска winws2.exe.
	watchdogMu          sync.Mutex
	watchdogNextTry     time.Time
	watchdogAttempts    int
	watchdogRestarts    int
	watchdogLastRestart time.Time
	watchdogLastReason  string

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
	autoSkip   chan struct{}

	// apiToken — случайный токен сессии, который core.exe пишет в
	// %LOCALAPPDATA%\obhodfot\core.token. Без него локальный API недоступен.
	apiToken atomic.Value

	dnsStateMu    sync.Mutex
	dnsStateAt    time.Time
	dnsStateCache dnsStateInfo
)

// ---------------------------------------------------------------------------
// Windows API
// ---------------------------------------------------------------------------

const (
	tokenQuery          = 0x0008
	tokenElevationClass = 20 // TokenElevation
)

type tokenElevationInfo struct {
	TokenIsElevated uint32
}

var (
	shell32                 = syscall.NewLazyDLL("shell32.dll")
	procIsUserAnAdmin       = shell32.NewProc("IsUserAnAdmin")
	advapi32                = syscall.NewLazyDLL("advapi32.dll")
	procOpenProcessToken    = advapi32.NewProc("OpenProcessToken")
	procGetTokenInformation = advapi32.NewProc("GetTokenInformation")
	kernel32                = syscall.NewLazyDLL("kernel32.dll")
	procGetCurrentProcess   = kernel32.NewProc("GetCurrentProcess")
	adminOnce               sync.Once
	adminCached             bool
)

// isAdmin — настоящая проверка прав администратора. Права процесса не
// меняются во время работы, поэтому результат кэшируется.
func isAdmin() bool {
	adminOnce.Do(func() { adminCached = detectAdmin() })
	return adminCached
}

// tokenIsElevated — самый надёжный способ узнать, что процесс реально
// запущен с повышенными правами (UAC elevated), а не просто принадлежит
// группе Administrators в отфильтрованном токене.
func tokenIsElevated() (elevated bool, ok bool) {
	current, _, _ := procGetCurrentProcess.Call()
	var token syscall.Handle
	r, _, _ := procOpenProcessToken.Call(
		current,
		uintptr(tokenQuery),
		uintptr(unsafe.Pointer(&token)),
	)
	if r == 0 {
		return false, false
	}
	defer func() { _ = syscall.CloseHandle(token) }()
	var info tokenElevationInfo
	var size uint32
	r, _, _ = procGetTokenInformation.Call(
		uintptr(token),
		uintptr(tokenElevationClass),
		uintptr(unsafe.Pointer(&info)),
		uintptr(unsafe.Sizeof(info)),
		uintptr(unsafe.Pointer(&size)),
	)
	if r == 0 {
		return false, false
	}
	return info.TokenIsElevated != 0, true
}

func detectAdmin() (admin bool) {
	defer func() {
		if recover() != nil {
			admin = canOpenPhysicalDrive()
		}
	}()

	if elevated, ok := tokenIsElevated(); ok {
		return elevated
	}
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

const (
	portableMarker      = "portable.flag"
	portableDataDirName = "userdata"
)

// portableCacheDirFor проверяет маркер portable.flag рядом с exe и
// возвращает папку userdata для портативного режима.
func portableCacheDirFor(exePath string) (string, bool) {
	if strings.TrimSpace(exePath) == "" {
		return "", false
	}
	// Не раскрываем короткие имена/симлинки (EvalSymlinks): на CI путь
	// временной папки может быть коротким (RUNNER~1), и маркер должен
	// искаться в той же папке, что и переданный exe.
	base := filepath.Dir(filepath.Clean(exePath))
	info, err := os.Stat(filepath.Join(base, portableMarker))
	if err != nil || info.IsDir() {
		return "", false
	}
	return filepath.Join(base, portableDataDirName), true
}

func cacheDir() string {
	dir := ""
	if exe, err := os.Executable(); err == nil {
		if portable, ok := portableCacheDirFor(exe); ok {
			dir = portable
		}
	}
	if dir == "" {
		base, err := os.UserCacheDir()
		if err != nil || strings.TrimSpace(base) == "" {
			base = os.TempDir()
		}
		dir = filepath.Join(base, "obhodfot")
	}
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
	AutostartWindows   bool   `json:"autostart_windows"`
	AutostartBypass    bool   `json:"autostart_bypass"`
	MinimizeToTray     bool   `json:"minimize_to_tray"`
	DNSProtection      bool   `json:"dns_protection"`
	DNSProvider        string `json:"dns_provider"`
	DNSCustomPrimary   string `json:"dns_custom_primary"`
	DNSCustomSecondary string `json:"dns_custom_secondary"`
	DNSCustomDoH       string `json:"dns_custom_doh"`
	AutoRestartNetwork bool   `json:"auto_restart_network"`
	TelegramFix        bool   `json:"telegram_fix"`
	// AutoApplyAutotest по умолчанию выключен: автоподбор предлагает лучший
	// профиль, но не меняет активный молча.
	AutoApplyAutotest bool     `json:"auto_apply_autotest"`
	LastProfile       string   `json:"last_profile"`
	PinnedProfiles    []string `json:"pinned_profiles"`
}

func defaultSettings() Settings {
	return Settings{
		AutostartWindows:   true,
		AutostartBypass:    true,
		MinimizeToTray:     true,
		DNSProvider:        dnsProviderCloudflare,
		AutoRestartNetwork: true,
		TelegramFix:        true,
		AutoApplyAutotest:  false,
		PinnedProfiles:     []string{},
	}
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
	defaults := defaultSettings()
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
		if _, ok := raw["minimize_to_tray"]; !ok {
			parsed.MinimizeToTray = true
		}
		// Поле появилось в 1.5.0 (Telegram fix): для старых settings.json
		// считаем исправление включённым.
		if _, ok := raw["telegram_fix"]; !ok {
			parsed.TelegramFix = true
		}
		// Автоприменение лучшего профиля появилось в 1.8.0 и по умолчанию
		// выключено: старые и новые настройки без поля только предлагают профиль.
		if _, ok := raw["auto_apply_autotest"]; !ok {
			parsed.AutoApplyAutotest = false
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
	if !isKnownDNSProvider(parsed.DNSProvider) {
		parsed.DNSProvider = dnsProviderCloudflare
	}
	parsed.DNSCustomPrimary = strings.TrimSpace(parsed.DNSCustomPrimary)
	parsed.DNSCustomSecondary = strings.TrimSpace(parsed.DNSCustomSecondary)
	parsed.DNSCustomDoH = strings.TrimSpace(parsed.DNSCustomDoH)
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
// DNS (популярные провайдеры + свой сервер + DoH)
// ---------------------------------------------------------------------------

type netAdapter struct {
	Name  string `json:"Name"`
	Index int    `json:"InterfaceIndex"`
}

type dnsReport struct {
	Interfaces []string `json:"interfaces"`
	Method     string   `json:"method"`
	Servers    []string `json:"servers,omitempty"`
	DOH        bool     `json:"doh"`
	Warnings   []string `json:"warnings,omitempty"`
}

type dnsProviderSpec struct {
	ID   string
	Name string
	IPv4 []string
	IPv6 []string
	DoH  string
}

var dnsProviders = []dnsProviderSpec{
	{
		ID:   dnsProviderCloudflare,
		Name: "Cloudflare",
		IPv4: []string{"1.1.1.1", "1.0.0.1"},
		IPv6: []string{"2606:4700:4700::1111", "2606:4700:4700::1001"},
		DoH:  "https://cloudflare-dns.com/dns-query",
	},
	{
		ID:   dnsProviderGoogle,
		Name: "Google",
		IPv4: []string{"8.8.8.8", "8.8.4.4"},
		IPv6: []string{"2001:4860:4860::8888", "2001:4860:4860::8844"},
		DoH:  "https://dns.google/dns-query",
	},
	{
		ID:   dnsProviderQuad9,
		Name: "Quad9",
		IPv4: []string{"9.9.9.9", "149.112.112.112"},
		IPv6: []string{"2620:fe::fe", "2620:fe::9"},
		DoH:  "https://dns.quad9.net/dns-query",
	},
	{
		ID:   dnsProviderAdGuard,
		Name: "AdGuard",
		IPv4: []string{"94.140.14.14", "94.140.15.15"},
		IPv6: []string{"2a10:50c0::ad1:ff", "2a10:50c0::ad2:ff"},
		DoH:  "https://dns.adguard-dns.com/dns-query",
	},
	{
		ID:   dnsProviderCustom,
		Name: "Custom",
	},
}

func isKnownDNSProvider(id string) bool {
	id = strings.ToLower(strings.TrimSpace(id))
	if id == "" {
		return false
	}
	for _, provider := range dnsProviders {
		if provider.ID == id {
			return true
		}
	}
	return false
}

func dnsProviderByID(id string) dnsProviderSpec {
	id = strings.ToLower(strings.TrimSpace(id))
	for _, provider := range dnsProviders {
		if provider.ID == id {
			return provider
		}
	}
	return dnsProviders[0]
}

// dnsConfig — итоговый набор серверов для применения к адаптерам.
type dnsConfig struct {
	Provider string
	IPv4     []string
	IPv6     []string
	DoH      string
}

// resolveDNSConfig считает конфигурацию DNS из настроек. Для custom-режима
// проверяет корректность IP-адресов и DoH-шаблона.
func resolveDNSConfig(settings Settings) (dnsConfig, error) {
	provider := strings.ToLower(strings.TrimSpace(settings.DNSProvider))
	if provider == "" {
		provider = dnsProviderCloudflare
	}
	if !isKnownDNSProvider(provider) {
		return dnsConfig{}, fmt.Errorf("неизвестный DNS-провайдер: %s", settings.DNSProvider)
	}
	spec := dnsProviderByID(provider)
	if provider != dnsProviderCustom {
		cfg := dnsConfig{
			Provider: provider,
			IPv4:     append([]string{}, spec.IPv4...),
			IPv6:     append([]string{}, spec.IPv6...),
			DoH:      spec.DoH,
		}
		return cfg, nil
	}

	primary := strings.TrimSpace(settings.DNSCustomPrimary)
	secondary := strings.TrimSpace(settings.DNSCustomSecondary)
	doh := strings.TrimSpace(settings.DNSCustomDoH)
	if primary == "" {
		return dnsConfig{}, errors.New("укажите основной DNS-сервер")
	}
	cfg := dnsConfig{Provider: dnsProviderCustom, DoH: doh}
	for index, raw := range []string{primary, secondary} {
		if raw == "" {
			continue
		}
		ip := net.ParseIP(raw)
		if ip == nil {
			if index == 0 {
				return dnsConfig{}, fmt.Errorf("некорректный основной DNS-сервер: %s", raw)
			}
			return dnsConfig{}, fmt.Errorf("некорректный дополнительный DNS-сервер: %s", raw)
		}
		normalized := ip.String()
		if ip.To4() != nil {
			cfg.IPv4 = append(cfg.IPv4, normalized)
		} else {
			cfg.IPv6 = append(cfg.IPv6, normalized)
		}
	}
	if len(cfg.IPv4) == 0 && len(cfg.IPv6) == 0 {
		return dnsConfig{}, errors.New("не указан ни один DNS-сервер")
	}
	if doh != "" {
		parsed, err := url.Parse(doh)
		if err != nil || !strings.EqualFold(parsed.Scheme, "https") || parsed.Host == "" {
			return dnsConfig{}, errors.New("DoH-адрес должен начинаться с https://")
		}
	}
	return cfg, nil
}

// normalizeDNSSettings приводит поля DNS к каноническому виду.
// validateCustom=true — строгая проверка custom-серверов (при включении).
func normalizeDNSSettings(next *Settings, validateCustom bool) error {
	provider := strings.ToLower(strings.TrimSpace(next.DNSProvider))
	if provider == "" {
		provider = dnsProviderCloudflare
	}
	if !isKnownDNSProvider(provider) {
		return fmt.Errorf("неизвестный DNS-провайдер: %s", next.DNSProvider)
	}
	next.DNSProvider = provider
	next.DNSCustomPrimary = strings.TrimSpace(next.DNSCustomPrimary)
	next.DNSCustomSecondary = strings.TrimSpace(next.DNSCustomSecondary)
	next.DNSCustomDoH = strings.TrimSpace(next.DNSCustomDoH)
	if validateCustom && provider == dnsProviderCustom {
		if _, err := resolveDNSConfig(*next); err != nil {
			return err
		}
	}
	return nil
}

func dnsConfigKey(cfg dnsConfig) string {
	return strings.Join(append(append([]string{cfg.Provider, cfg.DoH}, cfg.IPv4...), cfg.IPv6...), "|")
}

func dnsConfigFromSettings(settings Settings) (dnsConfig, string) {
	cfg, err := resolveDNSConfig(settings)
	if err != nil {
		return dnsConfig{Provider: settings.DNSProvider}, ""
	}
	return cfg, dnsConfigKey(cfg)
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

// applyAdapterDNS применяет DNS-серверы к одному интерфейсу через netsh,
// а при неудаче — через PowerShell.
func applyAdapterDNS(adapter netAdapter, cfg dnsConfig) (string, error) {
	v4OK := len(cfg.IPv4) == 0
	v6OK := len(cfg.IPv6) == 0

	if len(cfg.IPv4) > 0 {
		if _, err := runNetsh(
			"interface", "ipv4", "set", "dnsservers",
			"name="+adapter.Name,
			"source=static",
			"address="+cfg.IPv4[0],
			"register=primary",
			"validate=no",
		); err == nil {
			v4OK = true
			for index, server := range cfg.IPv4[1:] {
				_, _ = runNetsh("interface", "ipv4", "add", "dnsservers",
					"name="+adapter.Name, "address="+server,
					"index="+strconv.Itoa(index+2), "validate=no")
			}
		}
	}
	if len(cfg.IPv6) > 0 {
		if _, err := runNetsh(
			"interface", "ipv6", "set", "dnsservers",
			"name="+adapter.Name,
			"source=static",
			"address="+cfg.IPv6[0],
			"register=primary",
			"validate=no",
		); err == nil {
			v6OK = true
			for index, server := range cfg.IPv6[1:] {
				_, _ = runNetsh("interface", "ipv6", "add", "dnsservers",
					"name="+adapter.Name, "address="+server,
					"index="+strconv.Itoa(index+2), "validate=no")
			}
		}
	}
	if v4OK && v6OK {
		return "netsh", nil
	}

	servers := append(append([]string{}, cfg.IPv4...), cfg.IPv6...)
	if len(servers) == 0 {
		return "", errors.New("не указаны DNS-серверы")
	}
	quoted := make([]string, 0, len(servers))
	for _, server := range servers {
		quoted = append(quoted, "'"+server+"'")
	}
	script := fmt.Sprintf(
		`Set-DnsClientServerAddress -InterfaceIndex %d -ServerAddresses @(%s)`,
		adapter.Index, strings.Join(quoted, ","),
	)
	if _, err := runPowerShell(script); err != nil {
		return "", err
	}
	return "powershell", nil
}

// enableDNSWithConfig применяет выбранного DNS-провайдера ко всем активным
// интерфейсам и, если задан DoH-шаблон и ОС умеет (Windows 11), включает DoH.
func enableDNSWithConfig(cfg dnsConfig) (dnsReport, error) {
	report := dnsReport{Interfaces: []string{}, Method: "netsh"}
	report.Servers = append(append([]string{}, cfg.IPv4...), cfg.IPv6...)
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
		method, applyErr := applyAdapterDNS(adapter, cfg)
		if applyErr != nil {
			failures = append(failures, fmt.Sprintf("%s: %v", adapter.Name, applyErr))
			continue
		}
		if method == "powershell" {
			report.Method = "powershell"
		}
		report.Interfaces = append(report.Interfaces, adapter.Name)
	}

	dohOK := 0
	if cfg.DoH != "" {
		for _, server := range report.Servers {
			if _, err := runNetsh(
				"dns", "add", "encryption",
				"server="+server,
				"dohtemplate="+cfg.DoH,
				"autoupgrade=yes",
				"udpfallback=no",
			); err == nil {
				dohOK++
			}
		}
		report.DOH = dohOK > 0
		if dohOK == 0 {
			report.Warnings = append(report.Warnings,
				"DoH-профиль недоступен (нужна Windows 11) — используется обычный DNS")
		}
	}
	if len(report.Interfaces) == 0 {
		return report, fmt.Errorf("не удалось применить DNS: %s", strings.Join(failures, "; "))
	}
	if len(failures) > 0 {
		report.Warnings = append(report.Warnings, failures...)
	}
	invalidateDNSStateCache()
	return report, nil
}

func enableDNS() (dnsReport, error) {
	cfg, err := resolveDNSConfig(currentSettings())
	if err != nil {
		return dnsReport{Interfaces: []string{}, Method: "netsh"}, err
	}
	return enableDNSWithConfig(cfg)
}

// removeDoHProfiles удаляет DoH-профили известных серверов и extra-адресов.
func removeDoHProfiles(extra ...string) {
	seen := map[string]bool{}
	servers := make([]string, 0, 16)
	add := func(value string) {
		value = strings.TrimSpace(value)
		if value == "" || seen[value] {
			return
		}
		seen[value] = true
		servers = append(servers, value)
	}
	for _, provider := range dnsProviders {
		for _, server := range provider.IPv4 {
			add(server)
		}
		for _, server := range provider.IPv6 {
			add(server)
		}
	}
	for _, server := range extra {
		add(server)
	}
	for _, server := range servers {
		_, _ = runNetsh("dns", "delete", "encryption", "server="+server)
	}
}

// disableDNS возвращает DNS, которые были до включения защиты: статические
// серверы провайдера или автоматические от DHCP.
func disableDNS() (dnsReport, error) {
	report := dnsReport{Interfaces: []string{}, Method: "netsh"}
	extraServers := []string{}
	if cfg, err := resolveDNSConfig(currentSettings()); err == nil {
		extraServers = append(extraServers, cfg.IPv4...)
		extraServers = append(extraServers, cfg.IPv6...)
	}

	// 1. Есть снимок исходного состояния — возвращаем его один в один.
	if restored := restoreDNSBackup(); len(restored) > 0 {
		removeDoHProfiles(extraServers...)
		_ = os.Remove(dnsBackupFile)
		report.Interfaces = append(report.Interfaces, restored...)
		report.Method = "restore"
		invalidateDNSStateCache()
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

	removeDoHProfiles(extraServers...)
	invalidateDNSStateCache()

	if len(report.Interfaces) == 0 {
		return report, fmt.Errorf("не удалось вернуть DNS на DHCP: %s", strings.Join(failures, "; "))
	}
	return report, nil
}

// ---------------------------------------------------------------------------
// Реальное состояние DNS (для индикатора в настройках)
// ---------------------------------------------------------------------------

type dnsStateInfo struct {
	State     string   `json:"state"` // active | partial | inactive | unknown
	Active    bool     `json:"active"`
	Provider  string   `json:"provider,omitempty"`
	Servers   []string `json:"servers,omitempty"`
	Expected  []string `json:"expected,omitempty"`
	Protected int      `json:"protected_adapters"`
	Total     int      `json:"total_adapters"`
	CheckedAt string   `json:"checked_at,omitempty"`
	Error     string   `json:"error,omitempty"`
}

type dnsAdapterState struct {
	Name string   `json:"name"`
	IPv4 []string `json:"ipv4"`
	IPv6 []string `json:"ipv6"`
}

func invalidateDNSStateCache() {
	dnsStateMu.Lock()
	dnsStateAt = time.Time{}
	dnsStateMu.Unlock()
}

// parseAdapterDNSPayload разбирает base64(JSON) со списком адаптеров и их DNS.
func parseAdapterDNSPayload(encoded string) ([]dnsAdapterState, error) {
	encoded = strings.TrimSpace(encoded)
	if encoded == "" {
		return nil, errors.New("пустой ответ PowerShell")
	}
	raw, err := base64.StdEncoding.DecodeString(encoded)
	if err != nil {
		return nil, fmt.Errorf("base64: %v", err)
	}
	text := strings.TrimSpace(strings.TrimPrefix(string(raw), "\ufeff"))
	if text == "" || text == "null" {
		return nil, nil
	}
	var parsed []dnsAdapterState
	if strings.HasPrefix(text, "[") {
		if err := json.Unmarshal(raw, &parsed); err != nil {
			return nil, err
		}
	} else {
		var single dnsAdapterState
		if err := json.Unmarshal(raw, &single); err != nil {
			return nil, err
		}
		parsed = append(parsed, single)
	}
	result := make([]dnsAdapterState, 0, len(parsed))
	for _, adapter := range parsed {
		name := strings.TrimSpace(adapter.Name)
		if name == "" {
			continue
		}
		clean := func(values []string) []string {
			out := make([]string, 0, len(values))
			seen := map[string]bool{}
			for _, value := range values {
				value = strings.TrimSpace(value)
				if value == "" || seen[strings.ToLower(value)] {
					continue
				}
				seen[strings.ToLower(value)] = true
				out = append(out, value)
			}
			return out
		}
		result = append(result, dnsAdapterState{
			Name: name,
			IPv4: clean(adapter.IPv4),
			IPv6: clean(adapter.IPv6),
		})
	}
	return result, nil
}

func queryAdapterDNS() ([]dnsAdapterState, error) {
	script := `$ErrorActionPreference='SilentlyContinue';` +
		`$items = foreach ($a in (Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' })) {` +
		`$v4 = @((Get-DnsClientServerAddress -InterfaceIndex $a.InterfaceIndex -AddressFamily IPv4).ServerAddresses | Where-Object { $_ });` +
		`$v6 = @((Get-DnsClientServerAddress -InterfaceIndex $a.InterfaceIndex -AddressFamily IPv6).ServerAddresses | Where-Object { $_ });` +
		`[pscustomobject]@{ name=$a.Name; ipv4=$v4; ipv6=$v6 } };` +
		`$json = ConvertTo-Json -InputObject @($items) -Compress;` +
		`[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))`
	out, err := runPowerShell(script)
	if err != nil {
		return nil, err
	}
	return parseAdapterDNSPayload(out)
}

func adapterDNSProtected(adapter dnsAdapterState, expected map[string]bool) bool {
	servers := append(append([]string{}, adapter.IPv4...), adapter.IPv6...)
	if len(servers) == 0 {
		return false
	}
	for _, server := range servers {
		if !expected[strings.ToLower(strings.TrimSpace(server))] {
			return false
		}
	}
	return true
}

func detectDNSState() dnsStateInfo {
	settings := currentSettings()
	info := dnsStateInfo{
		State:     "unknown",
		Provider:  settings.DNSProvider,
		Servers:   []string{},
		Expected:  []string{},
		CheckedAt: time.Now().Format(time.RFC3339),
	}
	cfg, err := resolveDNSConfig(settings)
	if err != nil {
		info.Error = err.Error()
		return info
	}
	info.Provider = cfg.Provider
	info.Expected = append(append([]string{}, cfg.IPv4...), cfg.IPv6...)
	expected := map[string]bool{}
	for _, server := range info.Expected {
		expected[strings.ToLower(strings.TrimSpace(server))] = true
	}

	adapters, err := queryAdapterDNS()
	if err != nil {
		info.Error = err.Error()
		return info
	}
	info.Total = len(adapters)
	if len(adapters) == 0 {
		info.Error = "нет активных сетевых интерфейсов"
		return info
	}

	observed := map[string]bool{}
	for _, adapter := range adapters {
		if adapterDNSProtected(adapter, expected) {
			info.Protected++
		}
		for _, server := range append(append([]string{}, adapter.IPv4...), adapter.IPv6...) {
			if !observed[server] {
				observed[server] = true
				info.Servers = append(info.Servers, server)
			}
		}
	}
	sort.Strings(info.Servers)
	switch {
	case info.Protected == info.Total:
		info.State = "active"
		info.Active = true
	case info.Protected > 0:
		info.State = "partial"
	default:
		info.State = "inactive"
	}
	return info
}

func detectDNSStateCached() dnsStateInfo {
	dnsStateMu.Lock()
	defer dnsStateMu.Unlock()
	if !dnsStateAt.IsZero() && time.Since(dnsStateAt) < 4*time.Second {
		return dnsStateCache
	}
	info := detectDNSState()
	// Ошибку не кэшируем надолго, чтобы индикатор быстро восстановился.
	if info.State != "unknown" {
		dnsStateCache = info
		dnsStateAt = time.Now()
		return info
	}
	return info
}

// dnsActiveNow — реальная проверка: все активные адаптеры используют
// DNS-серверы выбранного в настройках провайдера.
func dnsActiveNow() bool {
	return detectDNSStateCached().Active
}

// ---------------------------------------------------------------------------
// Исправление Telegram: управляемый блок в системном hosts
// ---------------------------------------------------------------------------

// telegramHostsDomains — веб-домены Telegram и WebSocket-эндпоинты
// Telegram Web. Все они обслуживаются адресом telegramHostsIP с валидными
// сертификатами (список свежий с проверкой через TLS).
var telegramHostsDomains = []string{
	"telegram.org",
	"www.telegram.org",
	"web.telegram.org",
	"api.telegram.org",
	"desktop.telegram.org",
	"macos.telegram.org",
	"my.telegram.org",
	"core.telegram.org",
	"oauth.telegram.org",
	"td.telegram.org",
	"t.me",
	"www.t.me",
	"telegram.me",
	"www.telegram.me",
	"telegram.dog",
	"www.telegram.dog",
	"telegram.space",
	"www.telegram.space",
	"telesco.pe",
	"www.telesco.pe",
	"cdn.telesco.pe",
	"cdn1.telesco.pe",
	"cdn2.telesco.pe",
	"cdn3.telesco.pe",
	"cdn4.telesco.pe",
	"cdn5.telesco.pe",
	"cdn6.telesco.pe",
	"tg.dev",
	"www.tg.dev",
	"oauth.tg.dev",
	"venus.web.telegram.org",
	"venus-1.web.telegram.org",
	"vesta.web.telegram.org",
	"vesta-1.web.telegram.org",
	"kws2.web.telegram.org",
	"kws2-1.web.telegram.org",
	"kws4.web.telegram.org",
	"kws4-1.web.telegram.org",
	"zws2.web.telegram.org",
	"zws2-1.web.telegram.org",
	"zws4.web.telegram.org",
	"zws4-1.web.telegram.org",
}

func defaultHostsPath() string {
	root := strings.TrimSpace(os.Getenv("SystemRoot"))
	if root == "" {
		root = `C:\Windows`
	}
	return filepath.Join(root, "System32", "drivers", "etc", "hosts")
}

func telegramHostsPath() string {
	if strings.TrimSpace(hostsFile) != "" {
		return hostsFile
	}
	return defaultHostsPath()
}

func hostsLineIsMarker(line, marker string) bool {
	return strings.TrimSpace(strings.TrimSuffix(line, "\r")) == marker
}

// stripTelegramHostsBlock удаляет только управляемый блок obhodfot,
// не затрагивая остальные записи и переводы строк файла hosts.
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

func buildTelegramHostsContent(existing []byte) []byte {
	baseBytes, _ := stripTelegramHostsBlock(existing)
	base := strings.TrimRight(string(baseBytes), "\r\n")
	var builder strings.Builder
	if base != "" {
		builder.WriteString(base)
		builder.WriteString("\r\n")
	}
	builder.WriteString(hostsBlockBegin)
	builder.WriteString("\r\n")
	builder.WriteString(hostsBlockComment)
	builder.WriteString("\r\n")
	for _, domain := range telegramHostsDomains {
		builder.WriteString(telegramHostsIP)
		builder.WriteByte(' ')
		builder.WriteString(domain)
		builder.WriteString("\r\n")
	}
	builder.WriteString(hostsBlockEnd)
	builder.WriteString("\r\n")
	return []byte(builder.String())
}

func telegramHostsActiveIn(data []byte) bool {
	text := string(data)
	begin := strings.Index(text, hostsBlockBegin)
	end := strings.Index(text, hostsBlockEnd)
	if begin < 0 || end < begin {
		return false
	}
	block := text[begin:end]
	return strings.Contains(block, telegramHostsIP+" web.telegram.org") &&
		strings.Contains(block, telegramHostsIP+" telegram.org")
}

func applyTelegramHostsFile(path string) (bool, error) {
	data, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		return false, err
	}
	next := buildTelegramHostsContent(data)
	if err == nil && bytes.Equal(data, next) {
		return false, nil
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return false, err
	}
	if err := os.WriteFile(path, next, 0o644); err != nil {
		return false, err
	}
	return true, nil
}

func removeTelegramHostsFile(path string) (bool, error) {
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

func flushDNSCache() {
	_, _ = hiddenCommand("ipconfig", "/flushdns").CombinedOutput()
}

func setTelegramHostsError(err error) {
	hostsMu.Lock()
	if err == nil {
		telegramHostsError = ""
	} else {
		telegramHostsError = err.Error()
	}
	hostsMu.Unlock()
}

func applyTelegramHosts() error {
	hostsMu.Lock()
	defer hostsMu.Unlock()
	if !isAdmin() {
		err := errors.New("нужны права администратора")
		telegramHostsError = err.Error()
		return err
	}
	changed, err := applyTelegramHostsFile(telegramHostsPath())
	if err != nil {
		telegramHostsError = err.Error()
		return err
	}
	telegramHostsError = ""
	if changed {
		logLine("telegram hosts applied: %s (%d domains)", telegramHostsIP, len(telegramHostsDomains))
		flushDNSCache()
	}
	return nil
}

func removeTelegramHosts() error {
	hostsMu.Lock()
	defer hostsMu.Unlock()
	if !isAdmin() {
		err := errors.New("нужны права администратора")
		telegramHostsError = err.Error()
		return err
	}
	changed, err := removeTelegramHostsFile(telegramHostsPath())
	if err != nil {
		telegramHostsError = err.Error()
		return err
	}
	telegramHostsError = ""
	if changed {
		logLine("telegram hosts removed")
		flushDNSCache()
	}
	return nil
}

type telegramHostsStateInfo struct {
	Enabled bool   `json:"enabled"`
	Active  bool   `json:"active"`
	Admin   bool   `json:"admin"`
	IP      string `json:"ip"`
	Path    string `json:"path"`
	Error   string `json:"error,omitempty"`
}

func detectTelegramHostsState() telegramHostsStateInfo {
	path := telegramHostsPath()
	state := telegramHostsStateInfo{
		Enabled: currentSettings().TelegramFix,
		Admin:   isAdmin(),
		IP:      telegramHostsIP,
		Path:    path,
	}
	if data, err := os.ReadFile(path); err == nil {
		state.Active = telegramHostsActiveIn(data)
	} else if !os.IsNotExist(err) {
		state.Error = err.Error()
	}
	hostsMu.Lock()
	lastError := telegramHostsError
	hostsMu.Unlock()
	if state.Error == "" && lastError != "" {
		state.Error = lastError
	}
	return state
}

func syncTelegramHostsOnStartup() {
	if currentSettings().TelegramFix {
		if err := applyTelegramHosts(); err != nil {
			logLine("startup telegram hosts apply failed: %v", err)
		}
		return
	}
	if err := removeTelegramHosts(); err != nil {
		logLine("startup telegram hosts cleanup failed: %v", err)
	}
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
var blockedGeneralDomains = append([]string{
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
	// заблокированные медиа/сервисы
	"rutracker.org", "nnmclub.to", "libgen.is", "z-lib.io",
}, telegramListDomains()...)

// telegramListDomains возвращает все веб-домены Telegram плюс tdesktop.com.
func telegramListDomains() []string {
	result := make([]string, 0, len(telegramHostsDomains)+1)
	result = append(result, telegramHostsDomains...)
	result = append(result, "tdesktop.com")
	return result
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

var telegramMTProtoRuleLines = []string{
	`--new ^`,
	`--name="Telegram MTProto" ^`,
	`--filter-tcp=443 ^`,
	`--filter-l7=mtproto ^`,
	`--payload=mtproto_initial ^`,
	`--lua-desync=fake:blob=0x00000000:repeats=3`,
}

// appendBatchContinuation добавляет символ продолжения команды "^" к
// последней строке фрагмента, чтобы следующее правило winws2 осталось
// частью того же вызова, а не отдельной командой cmd.exe.
func appendBatchContinuation(before, eol string) string {
	if before == "" {
		return before
	}
	lines := strings.Split(before, eol)
	last := len(lines) - 1
	for last >= 0 && strings.TrimSpace(lines[last]) == "" {
		last--
	}
	if last < 0 {
		return before
	}
	line := strings.TrimRight(lines[last], " \t")
	if !strings.HasSuffix(line, "^") {
		lines[last] = line + " ^"
	}
	return strings.Join(lines, eol)
}

// ensureTelegramMTProtoRule добавляет в профиль правило обхода DPI для
// MTProto (Telegram Desktop). Фильтр по l7 обязателен: в MTProto нет SNI,
// поэтому hostlist для него не работает. Правило безопасно для остальных
// профилей и не срабатывает на TLS/HTTP/QUIC.
func ensureTelegramMTProtoRule(content string) (string, bool) {
	lower := strings.ToLower(content)
	if strings.Contains(lower, "--filter-l7=mtproto") {
		return content, false
	}
	eol := "\n"
	if strings.Contains(content, "\r\n") {
		eol = "\r\n"
	}
	rule := strings.Join(telegramMTProtoRuleLines, eol)
	idx := strings.LastIndex(lower, "exit /b")
	if idx < 0 {
		before := strings.TrimRight(content, " \t\r\n")
		if before != "" {
			before = appendBatchContinuation(before, eol) + eol
		}
		return before + rule + eol, true
	}
	before := appendBatchContinuation(strings.TrimRight(content[:idx], " \t\r\n"), eol)
	after := content[idx:]
	if before != "" {
		before += eol
	}
	return before + rule + eol + eol + after, true
}

// patchProfilesTelegramMTProto добавляет правило MTProto во все профили,
// где его ещё нет. Вызывать без удержания opMu (или из optimizePresets,
// который уже держит opMu).
func patchProfilesTelegramMTProto() []string {
	patched := []string{}
	for _, name := range listProfileNames() {
		path := filepath.Join(profilesDir, name)
		content := readProfileContent(path)
		if strings.TrimSpace(content) == "" {
			continue
		}
		updated, changed := ensureTelegramMTProtoRule(content)
		if !changed {
			continue
		}
		backup := path + ".bak"
		if !fileExists(backup) {
			_ = os.WriteFile(backup, []byte(content), 0o644)
		}
		if err := writeFileAtomic(path, []byte(normalizeProfileContent(updated))); err != nil {
			logLine("telegram mtproto patch failed: %s: %v", name, err)
			continue
		}
		patched = append(patched, name)
	}
	if len(patched) > 0 {
		logLine("telegram mtproto rule added to: %s", strings.Join(patched, ", "))
	}
	return patched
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
		patched, mtprotoChanged := ensureTelegramMTProtoRule(patched)
		changed = changed || mtprotoChanged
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

// autotestTarget — один обязательный сервис для автоподбора.
// Профиль считается подходящим, только если доступны все три сервиса.
type autotestTarget struct {
	Service string `json:"service"`
	Name    string `json:"name"`
	URL     string `json:"url"`
}

var autotestTargets = []autotestTarget{
	{Service: "youtube", Name: "YouTube", URL: "https://www.youtube.com/generate_204"},
	{Service: "discord", Name: "Discord", URL: "https://discord.com/api/v9/gateway"},
	{Service: "telegram", Name: "Telegram", URL: "https://web.telegram.org/k/"},
}

type autotestCheck struct {
	Service   string `json:"service"`
	Name      string `json:"name,omitempty"`
	URL       string `json:"url"`
	OK        bool   `json:"ok"`
	LatencyMs int    `json:"latency_ms"`
	Error     string `json:"error,omitempty"`
}

type autotestResult struct {
	Profile   string          `json:"profile"`
	Passed    int             `json:"passed"`
	Total     int             `json:"total"`
	LatencyMs int             `json:"latency_ms"` // худшая задержка среди трёх сервисов
	Skipped   bool            `json:"skipped,omitempty"`
	Checks    []autotestCheck `json:"checks,omitempty"`
	Error     string          `json:"error,omitempty"`
}

type autotestState struct {
	Running       bool             `json:"running"`
	Current       string           `json:"current"`
	CurrentIndex  int              `json:"current_index"`
	TotalProfiles int              `json:"total_profiles"`
	Skipped       int              `json:"skipped"`
	Results       []autotestResult `json:"results"`
	Best          string           `json:"best"`
	BestLatency   int              `json:"best_latency"`
	Applied       bool             `json:"applied"`
	Cached        bool             `json:"cached,omitempty"`
	Message       string           `json:"message,omitempty"`
	Error         string           `json:"error,omitempty"`
	StartedAt     string           `json:"started_at,omitempty"`
	FinishedAt    string           `json:"finished_at,omitempty"`
}

type autotestCachePayload struct {
	autotestState
	NetworkSignature string `json:"network_signature,omitempty"`
}

func emptyAutotestState() autotestState {
	return autotestState{Results: []autotestResult{}}
}

// autotestAllServicesOK — профиль подходит только при работающих всех трёх сервисах.
func autotestAllServicesOK(result autotestResult) bool {
	return result.Total == len(autotestTargets) && result.Passed == result.Total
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

func saveAutotestCache(state autotestState) {
	if strings.TrimSpace(autotestCacheFile) == "" {
		return
	}
	state.Running = false
	state.Current = ""
	state.CurrentIndex = 0
	state.Cached = false
	payload, err := json.MarshalIndent(autotestCachePayload{
		autotestState:    state,
		NetworkSignature: networkSignature(),
	}, "", "  ")
	if err != nil {
		logLine("autotest cache marshal failed: %v", err)
		return
	}
	if err := writeFileAtomic(autotestCacheFile, payload); err != nil {
		logLine("autotest cache write failed: %v", err)
	}
}

// loadAutotestCache поднимает последний результат автоподбора с диска.
// Кэш не запускает повторный перебор и привязан к подписи текущей сети.
func loadAutotestCache() {
	if strings.TrimSpace(autotestCacheFile) == "" {
		return
	}
	data, err := os.ReadFile(autotestCacheFile)
	if err != nil {
		return
	}
	var cached autotestCachePayload
	if json.Unmarshal(data, &cached) != nil {
		return
	}
	if len(cached.Results) == 0 && strings.TrimSpace(cached.Best) == "" {
		return
	}
	if cached.NetworkSignature != "" && cached.NetworkSignature != networkSignature() {
		return
	}
	state := cached.autotestState
	state.Running = false
	state.Current = ""
	state.CurrentIndex = 0
	state.Applied = false
	state.Cached = true
	autoMu.Lock()
	autoState = state
	autoMu.Unlock()
}

func invalidateAutotestCache() {
	autoMu.Lock()
	if !autoState.Running {
		autoState = emptyAutotestState()
	}
	autoMu.Unlock()
	if strings.TrimSpace(autotestCacheFile) != "" {
		_ = os.Remove(autotestCacheFile)
	}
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
		Skipped:   0,
		StartedAt: time.Now().Format(time.RFC3339),
		Message:   "Автоподбор запущен",
	}
	cancel := make(chan struct{})
	autoCancel = cancel
	autoSkip = nil
	autoMu.Unlock()

	go runAutotest(cancel)
	return nil
}

func closeAutotestSkipLocked() {
	if autoSkip != nil {
		close(autoSkip)
		autoSkip = nil
	}
}

func finishAutotest(best string, latency int, applied bool, message string, failure error, persist bool) {
	autoMu.Lock()
	autoState.Running = false
	autoState.Current = ""
	autoState.CurrentIndex = 0
	autoState.Best = best
	autoState.BestLatency = latency
	autoState.Message = message
	autoState.Applied = applied
	autoState.Cached = false
	if failure != nil {
		autoState.Error = failure.Error()
	} else {
		autoState.Error = ""
	}
	autoState.FinishedAt = time.Now().Format(time.RFC3339)
	autoCancel = nil
	closeAutotestSkipLocked()
	snapshot := autoState
	snapshot.Results = append([]autotestResult{}, autoState.Results...)
	autoMu.Unlock()
	if persist && (len(snapshot.Results) > 0 || best != "") {
		saveAutotestCache(snapshot)
	}
	logLine("autotest finished: best=%q latency=%d applied=%v err=%v", best, latency, applied, failure)
}

// betterAutotestResult сравнивает профили по худшему из трёх сервисов.
// Профили, где работают не все сервисы, считаются неподходящими.
func betterAutotestResult(candidate, current autotestResult) bool {
	candidateOK := autotestAllServicesOK(candidate)
	currentOK := autotestAllServicesOK(current)
	if candidateOK != currentOK {
		return candidateOK
	}
	if !candidateOK && candidate.Passed != current.Passed {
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
			finishAutotest("", 0, false, "", fmt.Errorf("сбой автоподбора: %v", recovered), false)
		}
	}()

	names := listProfileNames()
	mutateAutotest(func(state *autotestState) {
		state.TotalProfiles = len(names)
	})
	if len(names) == 0 {
		finishAutotest("", 0, false, "", errors.New("в папке profiles нет .bat файлов"), false)
		return
	}

	mu.Lock()
	previous := activeProfile
	mu.Unlock()
	previousWasRunning := previous != "" && isEngineRunningNow()

	best := autotestResult{}
	hasBest := false
	cancelled := false
	// lastRunning — профиль, чей движок остался запущен после последней
	// проверки. Нужен, чтобы не перезапускать его, если он же лучший/прежний.
	lastRunning := ""

	for index, name := range names {
		select {
		case <-cancel:
			cancelled = true
		default:
		}
		if cancelled {
			break
		}

		skip := make(chan struct{})
		mutateAutotest(func(state *autotestState) {
			state.Current = name
			state.CurrentIndex = index
			state.Message = fmt.Sprintf("Тест: %s (%d/%d)", name, index+1, len(names))
			autoSkip = skip
		})
		logLine("autotest: testing %s", name)
		result := testProfileOnce(name, skip, cancel)
		select {
		case <-cancel:
			cancelled = true
		default:
		}
		mutateAutotest(func(state *autotestState) {
			state.Results = append(state.Results, result)
			if result.Skipped {
				state.Skipped++
			}
		})
		if cancelled {
			break
		}
		if !result.Skipped && result.Error == "" {
			lastRunning = name
		} else {
			lastRunning = ""
		}
		// Лучшим может стать только профиль, где работают все три сервиса.
		if !result.Skipped && autotestAllServicesOK(result) &&
			(!hasBest || betterAutotestResult(result, best)) {
			best = result
			hasBest = true
		}
	}

	// Автоподбор оставляет последний проверенный профиль запущенным. Если
	// вернуть прежний профиль не нужно, обязательно останавливаем движок,
	// чтобы не оставить чужой профиль активным молча.
	stopTestEngine := func() {
		if previousWasRunning {
			if previous == lastRunning && isEngineRunningNow() {
				adoptRunningProfile(previous)
				logLine("profile kept running: %s", previous)
			} else {
				restorePreviousProfile(previous)
			}
		} else if isEngineRunningNow() {
			killEngine()
		}
	}

	if cancelled {
		stopTestEngine()
		finishAutotest("", 0, false, "Автоподбор отменён", nil, false)
		return
	}
	if !hasBest {
		stopTestEngine()
		if snapshotAutotest().Skipped > 0 {
			finishAutotest("", 0, false, "Все профили пропущены", errors.New("все профили пропущены"), true)
			return
		}
		finishAutotest("", 0, false, "",
			errors.New("ни один профиль не открыл все проверяемые сервисы (YouTube, Discord, Telegram)"), true)
		return
	}

	message := fmt.Sprintf("Лучший: %s (худшая задержка %d мс)", best.Profile, best.LatencyMs)
	if currentSettings().AutoApplyAutotest {
		// Если лучшим оказался последний проверенный профиль, он уже запущен:
		// закрепляем его без перезапуска winws2.
		if best.Profile == lastRunning && isEngineRunningNow() {
			adoptRunningProfile(best.Profile)
			logLine("profile kept running: %s", best.Profile)
			message = fmt.Sprintf("Автоприменён лучший профиль: %s (худшая задержка %d мс)", best.Profile, best.LatencyMs)
			finishAutotest(best.Profile, best.LatencyMs, true, message, nil, true)
			return
		}
		applyErr := applyProfileNow(best.Profile)
		if applyErr != nil {
			message = fmt.Sprintf("Лучший: %s (худшая задержка %d мс), но применить не удалось: %v",
				best.Profile, best.LatencyMs, applyErr)
			stopTestEngine()
			finishAutotest(best.Profile, best.LatencyMs, false, message, applyErr, true)
			return
		}
		message = fmt.Sprintf("Автоприменён лучший профиль: %s (худшая задержка %d мс)", best.Profile, best.LatencyMs)
		finishAutotest(best.Profile, best.LatencyMs, true, message, nil, true)
		return
	}

	// Автоприменение выключено (по умолчанию): возвращаем прежний рабочий
	// профиль, а лучший показываем пользователю как предложение.
	stopTestEngine()
	message = fmt.Sprintf("Предлагаем профиль: %s (худшая задержка %d мс, не применён)",
		best.Profile, best.LatencyMs)
	finishAutotest(best.Profile, best.LatencyMs, false, message, nil, true)
}

// autotestInterrupted сообщает, был ли текущий тест пропущен или отменён.
func autotestInterrupted(skip, cancel <-chan struct{}) (skipped, cancelled bool) {
	select {
	case <-skip:
		return true, false
	case <-cancel:
		return false, true
	default:
	}
	select {
	case <-skip:
		return true, false
	case <-cancel:
		return false, true
	default:
		return false, false
	}
}

// waitAutotest ждёт паузу, но прерывается при пропуске или отмене.
func waitAutotest(d time.Duration, skip, cancel <-chan struct{}) (skipped, cancelled bool) {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-skip:
		return true, false
	case <-cancel:
		return false, true
	case <-timer.C:
		return false, false
	}
}

func testProfileOnce(name string, skip, cancel <-chan struct{}) autotestResult {
	result := autotestResult{Profile: name, Checks: []autotestCheck{}}
	batPath := filepath.Join(profilesDir, name)
	markSkipped := func() autotestResult {
		result.Skipped = true
		result.Error = "пропущен"
		result.Total = len(autotestTargets)
		opMu.Lock()
		killEngineLocked()
		opMu.Unlock()
		return result
	}

	if skipped, _ := autotestInterrupted(skip, cancel); skipped {
		result.Skipped = true
		result.Error = "пропущен"
		result.Total = len(autotestTargets)
		return result
	}

	opMu.Lock()
	if !killEngineLocked() {
		opMu.Unlock()
		result.Error = "не удалось остановить " + winwsImage
		result.Total = len(autotestTargets)
		return result
	}
	time.Sleep(120 * time.Millisecond)
	if skipped, _ := autotestInterrupted(skip, cancel); skipped {
		opMu.Unlock()
		return markSkipped()
	}
	_, startErr := launchProfile(batPath)
	opMu.Unlock()

	if startErr != nil {
		result.Error = "не удалось запустить: " + startErr.Error()
		result.Total = len(autotestTargets)
		return result
	}

	// Даём winws2.exe 500 мс, затем до 1 секунды ждём появления процесса.
	if skipped, _ := waitAutotest(500*time.Millisecond, skip, cancel); skipped {
		return markSkipped()
	}
	if !isEngineRunningNow() {
		for i := 0; i < 5; i++ {
			if skipped, _ := waitAutotest(200*time.Millisecond, skip, cancel); skipped {
				return markSkipped()
			}
			if isEngineRunningNow() {
				break
			}
		}
	}
	if !isEngineRunningNow() {
		if skipped, _ := autotestInterrupted(skip, cancel); skipped {
			return markSkipped()
		}
		opMu.Lock()
		killEngineLocked()
		opMu.Unlock()
		result.Error = strings.TrimSpace(logTail(400))
		if result.Error == "" {
			result.Error = winwsImage + " не запустился"
		}
		result.Total = len(autotestTargets)
		return result
	}

	result.Checks = runConnectivityChecks(skip, cancel)
	if skipped, _ := autotestInterrupted(skip, cancel); skipped {
		result.Checks = []autotestCheck{}
		result.Passed = 0
		result.LatencyMs = 0
		return markSkipped()
	}
	okCount := 0
	worstLatency := 0
	for _, check := range result.Checks {
		if check.OK {
			okCount++
		}
		if check.LatencyMs > worstLatency {
			worstLatency = check.LatencyMs
		}
	}
	result.Passed = okCount
	result.Total = len(result.Checks)
	// По худшему из трёх сервисов, а не по среднему: профиль не должен
	// выигрывать за счёт быстрого YouTube при медленном Telegram.
	if worstLatency < 1 {
		worstLatency = 1
	}
	result.LatencyMs = worstLatency

	// Профиль оставляем запущенным до конца автоподбора: следующий тест
	// остановит его сам, а если этот профиль окажется лучшим, не придётся
	// останавливать и запускать его повторно.
	return result
}

func runConnectivityChecks(skip, cancel <-chan struct{}) []autotestCheck {
	results := make([]autotestCheck, len(autotestTargets))
	ctx, cancelCtx := context.WithCancel(context.Background())
	defer cancelCtx()
	watchDone := make(chan struct{})
	defer close(watchDone)
	go func() {
		select {
		case <-skip:
			cancelCtx()
		case <-cancel:
			cancelCtx()
		case <-watchDone:
		}
	}()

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
	for index, target := range autotestTargets {
		wg.Add(1)
		go func(index int, target autotestTarget) {
			defer wg.Done()
			started := time.Now()
			req, err := http.NewRequestWithContext(ctx, http.MethodGet, target.URL, nil)
			var response *http.Response
			if err == nil {
				response, err = client.Do(req)
			}
			latency := int(time.Since(started).Milliseconds())
			if latency < 1 {
				latency = 1
			}
			if err == nil {
				code := response.StatusCode
				_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, 4096))
				_ = response.Body.Close()
				if code >= 200 && code < 400 {
					results[index] = autotestCheck{
						Service: target.Service, Name: target.Name, URL: target.URL,
						OK: true, LatencyMs: latency,
					}
				} else {
					results[index] = autotestCheck{
						Service: target.Service, Name: target.Name, URL: target.URL,
						OK: false, LatencyMs: latency, Error: fmt.Sprintf("HTTP %d", code),
					}
				}
				return
			}
			message := err.Error()
			if len(message) > 160 {
				message = message[:160]
			}
			results[index] = autotestCheck{
				Service: target.Service, Name: target.Name, URL: target.URL,
				OK: false, LatencyMs: latency, Error: message,
			}
		}(index, target)
	}

	wg.Wait()
	return results
}

// applyProfileNow применяет указанный профиль. Если он уже активен и движок
// работает, лишний перезапуск не делается. startProfileLocked сам корректно
// останавливает предыдущий движок, поэтому дублировать kill и паузу не нужно.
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
	mu.Lock()
	active := activeProfile
	mu.Unlock()
	if active == name && isEngineRunningNow() {
		logLine("profile already active: %s", name)
		return nil
	}
	pid, err := startProfileLocked(name)
	if err != nil {
		return err
	}
	logLine("profile applied: %s (cmd pid %d)", name, pid)
	return nil
}

// adoptRunningProfile закрепляет уже запущенный движок как активный профиль
// без перезапуска winws2 (например, когда автоподбор остановился на лучшем
// или прежнем профиле).
func adoptRunningProfile(name string) {
	if _, err := validateProfileName(name); err != nil {
		return
	}
	mu.Lock()
	activeProfile = name
	desiredProfile = name
	mu.Unlock()
	invalidateEngineCheck()
	saveState(name)
	setLastProfile(name)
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
	activeProfile = ""
	// Осознанная остановка: watchdog не должен поднимать профиль заново.
	desiredProfile = ""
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

	// Перед запуском обхода гарантируем hosts-исправление Telegram, если оно
	// включено в настройках. Ошибка записи не мешает запуску профиля.
	if currentSettings().TelegramFix {
		if err := applyTelegramHosts(); err != nil {
			logLine("telegram hosts apply before start failed: %v", err)
		}
	}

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
	desiredProfile = name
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
		Domains: telegramListDomains(),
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
	"https://www.youtube.com/generate_204",
	"https://www.youtube.com/",
	"https://discord.com/",
	"https://discord.com/api/v9/gateway",
	"https://telegram.org/",
	"https://web.telegram.org/k/",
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
	Running             bool   `json:"running"`
	ActiveProfile       string `json:"active_profile"`
	IsAdmin             bool   `json:"is_admin"`
	EngineFound         bool   `json:"engine_found"`
	Autotest            bool   `json:"autotest"`
	AutotestCached      bool   `json:"autotest_cached"`
	WatchdogRestarts    int    `json:"watchdog_restarts"`
	WatchdogLastRestart string `json:"watchdog_last_restart,omitempty"`
	WatchdogLastReason  string `json:"watchdog_last_reason,omitempty"`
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

	restarts, lastRestart, lastReason := watchdogStatus()
	writeJSON(w, http.StatusOK, statusResponse{
		Running:             running,
		ActiveProfile:       profile,
		IsAdmin:             isAdmin(),
		EngineFound:         engineFound(),
		Autotest:            auto.Running,
		AutotestCached:      auto.Cached,
		WatchdogRestarts:    restarts,
		WatchdogLastRestart: lastRestart,
		WatchdogLastReason:  lastReason,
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
		if err := removeTelegramHosts(); err != nil {
			logLine("shutdown telegram hosts cleanup failed: %v", err)
		}
		removeAPIToken()
		os.Exit(0)
	}()
}

// ---------------------------------------------------------------------------
// Настройки
// ---------------------------------------------------------------------------

type settingsRequest struct {
	Settings
	AppPath           string `json:"app_path"`
	TelegramFix       *bool  `json:"telegram_fix"`
	AutoApplyAutotest *bool  `json:"auto_apply_autotest"`
}

func handleSettings(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		settings := currentSettings()
		dnsState := detectDNSStateCached()
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":                   true,
			"settings":             settings,
			"autostart_registered": autostartRegistered(),
			"autostart_target":     detectAppExe(),
			"core_autostart":       coreAutostartRegistered(),
			"dns_active":           dnsState.Active,
			"dns_state":            dnsState,
			"telegram_hosts":       detectTelegramHostsState(),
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

	current := currentSettings()
	next := request.Settings
	// Старые версии UI могли не передавать telegram_fix — сохраняем текущее значение.
	if request.TelegramFix != nil {
		next.TelegramFix = *request.TelegramFix
	} else {
		next.TelegramFix = current.TelegramFix
	}
	// Старые версии UI могли не передавать auto_apply_autotest — сохраняем
	// текущее значение, чтобы настройка не сбрасывалась молча.
	if request.AutoApplyAutotest != nil {
		next.AutoApplyAutotest = *request.AutoApplyAutotest
	} else {
		next.AutoApplyAutotest = current.AutoApplyAutotest
	}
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
	if err := normalizeDNSSettings(&next, next.DNSProtection); err != nil {
		writeError(w, http.StatusBadRequest, "DNS: "+err.Error())
		return
	}

	// Проверяем автозапуск до любых изменений в системе.
	autostartTarget := ""
	if next.AutostartWindows {
		autostartTarget = strings.TrimSpace(request.AppPath)
		if autostartTarget == "" {
			autostartTarget = detectAppExe()
		}
		if strings.EqualFold(filepath.Base(autostartTarget), "core.exe") {
			writeError(w, http.StatusBadRequest, "для автозапуска нужен obhodfot.exe, а не core.exe")
			return
		}
		if !fileExists(autostartTarget) {
			writeError(w, http.StatusBadRequest, "не удалось определить путь к obhodfot.exe для автозапуска")
			return
		}
	}

	oldCfg, oldKey := dnsConfigFromSettings(current)
	newCfg, newKey := dnsConfigFromSettings(next)
	needDNSApply := false
	dnsAction := "none"
	if next.DNSProtection != current.DNSProtection {
		needDNSApply = true
		if next.DNSProtection {
			dnsAction = "enable"
		} else {
			dnsAction = "disable"
		}
	} else if next.DNSProtection && oldKey != newKey {
		needDNSApply = true
		dnsAction = "reapply"
	}

	warnings := []string{}
	autostartChanged := false
	applyAutostartChange := func() error {
		if next.AutostartWindows {
			if err := setAutostart(autostartTarget); err != nil {
				return err
			}
			autostartChanged = true
			if err := registerCoreAutostart(); err != nil {
				warnings = append(warnings, "фоновый автозапуск core.exe: "+err.Error())
			}
			return nil
		}
		if current.AutostartWindows || autostartRegistered() || coreAutostartRegistered() {
			if err := removeAutostart(); err != nil {
				return err
			}
			autostartChanged = true
			if err := removeCoreAutostart(); err != nil {
				warnings = append(warnings, "фоновый автозапуск core.exe: "+err.Error())
			}
		}
		return nil
	}
	restoreAutostart := func() {
		if !autostartChanged {
			return
		}
		if current.AutostartWindows {
			target := detectAppExe()
			if !strings.EqualFold(filepath.Base(target), "core.exe") {
				_ = setAutostart(target)
			}
			_ = registerCoreAutostart()
		} else {
			_ = removeAutostart()
			_ = removeCoreAutostart()
		}
	}

	dnsApplied := dnsReport{Interfaces: []string{}, Method: "unchanged"}
	restoreDNS := func() {
		if !needDNSApply {
			return
		}
		if current.DNSProtection {
			if _, err := enableDNSWithConfig(oldCfg); err != nil {
				logLine("settings rollback DNS failed: %v", err)
			}
		} else if _, err := disableDNS(); err != nil {
			logLine("settings rollback DNS failed: %v", err)
		}
		invalidateDNSStateCache()
	}

	if err := applyAutostartChange(); err != nil {
		writeError(w, http.StatusInternalServerError, "автозапуск: "+err.Error())
		return
	}

	if needDNSApply {
		if dnsAction == "disable" {
			report, err := disableDNS()
			if err != nil {
				restoreAutostart()
				writeError(w, http.StatusInternalServerError, "DNS: "+err.Error())
				return
			}
			dnsApplied = report
		} else {
			if dnsAction == "reapply" {
				// При смене провайдера убираем старые DoH-профили.
				removeDoHProfiles()
			}
			report, err := enableDNSWithConfig(newCfg)
			if err != nil {
				restoreAutostart()
				if current.DNSProtection {
					restoreDNS()
				} else {
					_, _ = disableDNS()
				}
				writeError(w, http.StatusInternalServerError, "DNS: "+err.Error())
				return
			}
			dnsApplied = report
			warnings = append(warnings, report.Warnings...)
		}
	}

	if err := storeSettings(next); err != nil {
		restoreDNS()
		restoreAutostart()
		writeError(w, http.StatusInternalServerError, "не удалось сохранить настройки: "+err.Error())
		return
	}
	invalidateDNSStateCache()

	// Применяем или снимаем hosts-исправление Telegram. Ошибка записи hosts
	// не отменяет сохранение остальных настроек — показываем предупреждение.
	if next.TelegramFix {
		if err := applyTelegramHosts(); err != nil {
			warnings = append(warnings, "Telegram hosts: "+err.Error())
		}
	} else if err := removeTelegramHosts(); err != nil {
		warnings = append(warnings, "Telegram hosts: "+err.Error())
	}

	logLine("settings saved: autostart=%v bypass=%v tray=%v dns=%v provider=%s telegram=%v net_restart=%v auto_apply_autotest=%v",
		next.AutostartWindows, next.AutostartBypass, next.MinimizeToTray, next.DNSProtection, next.DNSProvider, next.TelegramFix, next.AutoRestartNetwork, next.AutoApplyAutotest)

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":                        true,
		"settings":                  next,
		"warnings":                  warnings,
		"dns":                       dnsApplied,
		"dns_state":                 detectDNSStateCached(),
		"telegram_hosts":            detectTelegramHostsState(),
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
		"skipped":        state.Skipped,
		"results":        state.Results,
		"best":           state.Best,
		"best_latency":   state.BestLatency,
		"applied":        state.Applied,
		"cached":         state.Cached,
		"services":       autotestTargets,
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
		closeAutotestSkipLocked()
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

func handleAutotestSkip(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}

	autoMu.Lock()
	running := autoState.Running
	current := autoState.Current
	hasSkip := autoSkip != nil
	if running && hasSkip {
		closeAutotestSkipLocked()
		if current != "" {
			autoState.Message = "Пропуск: " + current
		}
	}
	autoMu.Unlock()

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"running": running,
		"skipped": running && hasSkip,
		"current": current,
	})
}

// ---------------------------------------------------------------------------
// Резервная копия: экспорт и импорт профилей + настроек в один .zip
// ---------------------------------------------------------------------------

type backupRequest struct {
	Path string `json:"path"`
}

type backupManifest struct {
	Format     string   `json:"format"`
	Version    int      `json:"version"`
	AppVersion string   `json:"app_version"`
	CreatedAt  string   `json:"created_at"`
	Profiles   []string `json:"profiles"`
}

func saveSettingsExact(next Settings) error {
	settingsMu.Lock()
	defer settingsMu.Unlock()
	return writeSettingsLocked(next)
}

func handleBackupExport(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	var request backupRequest
	if err := decodeJSON(r, &request); err != nil {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}
	rawPath := strings.TrimSpace(request.Path)
	if rawPath == "" {
		writeError(w, http.StatusBadRequest, "не указан путь для сохранения архива")
		return
	}
	target := filepath.Clean(rawPath)
	ext := strings.ToLower(filepath.Ext(target))
	if ext == "" {
		target += ".zip"
	} else if ext != ".zip" {
		writeError(w, http.StatusBadRequest, "архив резервной копии должен иметь расширение .zip")
		return
	}
	abs, err := filepath.Abs(target)
	if err != nil {
		writeError(w, http.StatusBadRequest, "некорректный путь: "+err.Error())
		return
	}
	target = abs
	if info, err := os.Stat(target); err == nil && info.IsDir() {
		writeError(w, http.StatusBadRequest, "указан каталог вместо файла архива")
		return
	}
	if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось создать каталог: "+err.Error())
		return
	}

	names := listProfileNames()
	manifest := backupManifest{
		Format:     "obhodfot-backup",
		Version:    backupFormatVersion,
		AppVersion: coreVersion,
		CreatedAt:  time.Now().Format(time.RFC3339),
		Profiles:   append([]string{}, names...),
	}
	manifestRaw, err := json.MarshalIndent(manifest, "", "  ")
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	settingsRaw, err := json.MarshalIndent(currentSettings(), "", "  ")
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}

	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	writeEntry := func(name string, data []byte) error {
		header := &zip.FileHeader{Name: name, Method: zip.Deflate}
		header.Modified = time.Now()
		writer, err := zw.CreateHeader(header)
		if err != nil {
			return err
		}
		_, err = writer.Write(data)
		return err
	}
	if err := writeEntry("manifest.json", manifestRaw); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось собрать архив: "+err.Error())
		return
	}
	if err := writeEntry("settings.json", settingsRaw); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось собрать архив: "+err.Error())
		return
	}
	for _, name := range names {
		content, err := os.ReadFile(filepath.Join(profilesDir, name))
		if err != nil {
			writeError(w, http.StatusInternalServerError,
				fmt.Sprintf("не удалось прочитать профиль %s: %v", name, err))
			return
		}
		if len(content) > backupMaxFileBytes {
			writeError(w, http.StatusBadRequest,
				fmt.Sprintf("профиль %s слишком большой для резервной копии", name))
			return
		}
		if err := writeEntry("profiles/"+name, content); err != nil {
			writeError(w, http.StatusInternalServerError, "не удалось собрать архив: "+err.Error())
			return
		}
	}
	if err := zw.Close(); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось собрать архив: "+err.Error())
		return
	}
	if buf.Len() > backupMaxBytes {
		writeError(w, http.StatusBadRequest, "архив резервной копии получился слишком большим")
		return
	}

	if err := writeFileAtomic(target, buf.Bytes()); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось сохранить архив: "+err.Error())
		return
	}
	logLine("backup exported: %s profiles=%d bytes=%d", target, len(names), buf.Len())
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":       true,
		"path":     target,
		"profiles": len(names),
		"bytes":    buf.Len(),
	})
}

func handleBackupImport(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	var request backupRequest
	if err := decodeJSON(r, &request); err != nil {
		writeError(w, http.StatusBadRequest, "некорректный JSON: "+err.Error())
		return
	}
	path := strings.TrimSpace(request.Path)
	if path == "" {
		writeError(w, http.StatusBadRequest, "не указан путь к архиву резервной копии")
		return
	}
	path = filepath.Clean(path)
	info, err := os.Stat(path)
	if err != nil || info.IsDir() {
		writeError(w, http.StatusBadRequest, "файл резервной копии не найден")
		return
	}
	if info.Size() > backupMaxBytes {
		writeError(w, http.StatusBadRequest, "архив резервной копии слишком большой")
		return
	}

	zr, err := zip.OpenReader(path)
	if err != nil {
		writeError(w, http.StatusBadRequest, "не удалось открыть архив: "+err.Error())
		return
	}
	defer zr.Close()
	if len(zr.File) > backupMaxEntries {
		writeError(w, http.StatusBadRequest, "в архиве слишком много файлов")
		return
	}

	var manifestRaw, settingsRaw []byte
	hasManifest := false
	hasSettings := false
	profileContents := map[string][]byte{}
	var totalBytes int64

	for _, file := range zr.File {
		name := strings.ReplaceAll(file.Name, "\\", "/")
		name = strings.TrimPrefix(name, "./")
		if name == "" {
			continue
		}
		if strings.HasPrefix(name, "/") || strings.Contains(name, ":") {
			writeError(w, http.StatusBadRequest, "недопустимый путь в архиве: "+file.Name)
			return
		}
		clean := pathpkg.Clean(name)
		if clean == "." || clean == ".." || strings.HasPrefix(clean, "../") {
			writeError(w, http.StatusBadRequest, "недопустимый путь в архиве: "+file.Name)
			return
		}
		if file.FileInfo().IsDir() {
			continue
		}
		if file.UncompressedSize64 > uint64(backupMaxFileBytes) {
			writeError(w, http.StatusBadRequest, "файл в архиве слишком большой: "+clean)
			return
		}
		rc, err := file.Open()
		if err != nil {
			writeError(w, http.StatusBadRequest, "не удалось прочитать архив: "+err.Error())
			return
		}
		data, readErr := io.ReadAll(io.LimitReader(rc, backupMaxFileBytes+1))
		_ = rc.Close()
		if readErr != nil {
			writeError(w, http.StatusBadRequest, "не удалось прочитать архив: "+readErr.Error())
			return
		}
		if len(data) > backupMaxFileBytes {
			writeError(w, http.StatusBadRequest, "файл в архиве слишком большой: "+clean)
			return
		}
		totalBytes += int64(len(data))
		if totalBytes > backupMaxTotalBytes {
			writeError(w, http.StatusBadRequest, "распакованный архив слишком большой")
			return
		}

		switch {
		case clean == "manifest.json":
			manifestRaw = data
			hasManifest = true
		case clean == "settings.json":
			settingsRaw = data
			hasSettings = true
		case strings.HasPrefix(clean, "profiles/"):
			base := strings.TrimPrefix(clean, "profiles/")
			if base == "" || strings.Contains(base, "/") {
				writeError(w, http.StatusBadRequest, "недопустимый профиль в архиве: "+base)
				return
			}
			profileName, err := validateProfileName(base)
			if err != nil {
				writeError(w, http.StatusBadRequest, "некорректное имя профиля в архиве: "+base)
				return
			}
			profileContents[profileName] = data
		}
	}
	if !hasManifest {
		writeError(w, http.StatusBadRequest, "в архиве нет manifest.json — это не резервная копия obhodfot")
		return
	}
	var manifest backupManifest
	if err := json.Unmarshal(manifestRaw, &manifest); err != nil || manifest.Format != "obhodfot-backup" {
		writeError(w, http.StatusBadRequest, "некорректный manifest.json в архиве")
		return
	}
	if manifest.Version <= 0 || manifest.Version > backupFormatVersion {
		writeError(w, http.StatusBadRequest,
			fmt.Sprintf("неподдерживаемая версия резервной копии: %d", manifest.Version))
		return
	}
	if len(profileContents) == 0 {
		writeError(w, http.StatusBadRequest, "в архиве нет профилей")
		return
	}

	current := currentSettings()
	next := current
	if hasSettings {
		var rawSettings map[string]json.RawMessage
		_ = json.Unmarshal(settingsRaw, &rawSettings)
		if err := json.Unmarshal(settingsRaw, &next); err != nil {
			writeError(w, http.StatusBadRequest, "некорректный settings.json в архиве: "+err.Error())
			return
		}
		if _, ok := rawSettings["telegram_fix"]; !ok {
			next.TelegramFix = defaultSettings().TelegramFix
		}
	}
	next.LastProfile = strings.TrimSpace(next.LastProfile)
	if next.LastProfile != "" {
		if name, err := validateProfileName(next.LastProfile); err == nil {
			next.LastProfile = name
		} else {
			next.LastProfile = ""
		}
	}
	next.PinnedProfiles = normalizePinnedProfiles(next.PinnedProfiles)
	keptPinned := make([]string, 0, len(next.PinnedProfiles))
	for _, name := range next.PinnedProfiles {
		if _, ok := profileContents[name]; ok {
			keptPinned = append(keptPinned, name)
		} else if fileExists(filepath.Join(profilesDir, name)) {
			keptPinned = append(keptPinned, name)
		}
	}
	next.PinnedProfiles = keptPinned
	next.DNSProvider = strings.ToLower(strings.TrimSpace(next.DNSProvider))
	if next.DNSProvider == "" {
		next.DNSProvider = dnsProviderCloudflare
	}
	if err := normalizeDNSSettings(&next, next.DNSProtection); err != nil {
		writeError(w, http.StatusBadRequest, "ошибка DNS в настройках архива: "+err.Error())
		return
	}

	// Запоминаем текущие профили, чтобы откатить частичную запись.
	oldProfiles := map[string][]byte{}
	oldExisted := map[string]bool{}
	for name := range profileContents {
		target := filepath.Join(profilesDir, name)
		if data, err := os.ReadFile(target); err == nil {
			oldProfiles[name] = data
			oldExisted[name] = true
		}
	}
	rollbackProfiles := func() {
		for name := range profileContents {
			target := filepath.Join(profilesDir, name)
			if oldExisted[name] {
				_ = writeFileAtomic(target, oldProfiles[name])
			} else {
				_ = os.Remove(target)
			}
		}
	}
	if err := os.MkdirAll(profilesDir, 0o755); err != nil {
		writeError(w, http.StatusInternalServerError, "не удалось создать папку профилей: "+err.Error())
		return
	}
	imported := make([]string, 0, len(profileContents))
	for name, content := range profileContents {
		if err := writeFileAtomic(filepath.Join(profilesDir, name), content); err != nil {
			rollbackProfiles()
			writeError(w, http.StatusInternalServerError,
				fmt.Sprintf("не удалось записать профиль %s: %v", name, err))
			return
		}
		imported = append(imported, name)
	}
	sort.Strings(imported)
	if err := saveSettingsExact(next); err != nil {
		rollbackProfiles()
		writeError(w, http.StatusInternalServerError, "не удалось сохранить настройки: "+err.Error())
		return
	}

	warnings := []string{}
	// Применяем автозапуск к импортированным настройкам.
	if next.AutostartWindows {
		target := detectAppExe()
		if strings.EqualFold(filepath.Base(target), "core.exe") {
			warnings = append(warnings, "obhodfot.exe не найден — автозапуск не обновлён")
		} else if err := setAutostart(target); err != nil {
			warnings = append(warnings, "автозапуск: "+err.Error())
		} else if err := registerCoreAutostart(); err != nil {
			warnings = append(warnings, "фоновый автозапуск core.exe: "+err.Error())
		}
	} else {
		if err := removeAutostart(); err != nil {
			warnings = append(warnings, "автозапуск: "+err.Error())
		}
		if err := removeCoreAutostart(); err != nil {
			warnings = append(warnings, "фоновый автозапуск core.exe: "+err.Error())
		}
	}

	// Применяем DNS, если он включён в импортированных настройках или изменился.
	_, oldKey := dnsConfigFromSettings(current)
	newCfg, newKey := dnsConfigFromSettings(next)
	if next.DNSProtection {
		if !current.DNSProtection || oldKey != newKey {
			if current.DNSProtection && oldKey != newKey {
				removeDoHProfiles()
			}
			report, err := enableDNSWithConfig(newCfg)
			if err != nil {
				warnings = append(warnings, "DNS: "+err.Error())
			} else {
				warnings = append(warnings, report.Warnings...)
			}
		}
	} else if current.DNSProtection {
		if _, err := disableDNS(); err != nil {
			warnings = append(warnings, "DNS: "+err.Error())
		}
	}
	invalidateDNSStateCache()

	if next.TelegramFix {
		if err := applyTelegramHosts(); err != nil {
			warnings = append(warnings, "Telegram hosts: "+err.Error())
		}
	} else if err := removeTelegramHosts(); err != nil {
		warnings = append(warnings, "Telegram hosts: "+err.Error())
	}

	logLine("backup imported: %s profiles=%d warnings=%d", path, len(imported), len(warnings))
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":                true,
		"path":              path,
		"profiles":          imported,
		"profiles_imported": len(imported),
		"settings":          next,
		"warnings":          warnings,
	})
}

// ---------------------------------------------------------------------------
// Проверка целостности установки и починка
// ---------------------------------------------------------------------------

const maintrollProfileTemplate = `@echo off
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
--lua-init=@"%LUA%obhodfot-blobs.lua" ^
--lua-init=@"%LUA%obhodfot-lib.lua" ^
--lua-init=@"%LUA%obhodfot-antidpi.lua" ^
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
--lua-desync=fake:blob=quic_google:repeats=6 ^
--new ^
--name="Discord Voice" ^
--filter-udp=19294-19344,50000-50100 ^
--filter-l7=discord,stun ^
--payload=discord_ip_discovery,stun ^
--lua-desync=fake:blob=ACTIVE_DISCORD:repeats=6 ^
--new ^
--name="Discord Media" ^
--filter-tcp=2053,2083,2087,2096,8443 ^
--hostlist-domains=discord.media ^
--payload=tls_client_hello ^
--lua-desync=multisplit:pos=1:seqovl=681:seqovl_pattern=tls_google ^
--new ^
--name="Youtube" ^
--filter-tcp=443 ^
--hostlist="%LISTS%list-google.txt" ^
--payload=tls_client_hello ^
--lua-desync=multisplit:pos=1:seqovl=681:seqovl_pattern=tls_google:ip_id=zero ^
--new ^
--name="AI TLS" ^
--filter-tcp=443 ^
--hostlist="%LISTS%list-ai.txt" ^
--import=h ^
--payload=tls_client_hello ^
--lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=tls_4pda ^
--new ^
--name="Domain TLS" ^
--filter-tcp=80,443 ^
--hostlist="%LISTS%list-general.txt" ^
--import=h ^
--payload=tls_client_hello,http_req ^
--lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=tls_4pda ^
--new ^
--name="IP Quic" ^
--filter-udp=443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google:repeats=6 ^
--new ^
--name="IP TLS" ^
--filter-tcp=80,443,8443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=tls_client_hello,http_req ^
--lua-desync=multisplit:pos=1:seqovl=568:seqovl_pattern=tls_4pda ^
--new ^
--name="Telegram MTProto" ^
--filter-tcp=443 ^
--filter-l7=mtproto ^
--payload=mtproto_initial ^
--lua-desync=fake:blob=0x00000000:repeats=3

exit /b %errorlevel%
`

type integrityItem struct {
	ID       string `json:"id"`
	Title    string `json:"title"`
	Path     string `json:"path,omitempty"`
	Required bool   `json:"required"`
	OK       bool   `json:"ok"`
	Fixable  bool   `json:"fixable"`
	Detail   string `json:"detail,omitempty"`
}

type integrityReport struct {
	Healthy   bool            `json:"healthy"`
	CheckedAt string          `json:"checked_at"`
	Issues    int             `json:"issues"`
	Items     []integrityItem `json:"items"`
}

func dirHasFiles(dir string, exts ...string) int {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return 0
	}
	count := 0
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		if len(exts) == 0 {
			count++
			continue
		}
		ext := strings.ToLower(filepath.Ext(entry.Name()))
		for _, allowed := range exts {
			if ext == allowed {
				count++
				break
			}
		}
	}
	return count
}

func buildIntegrityReport() integrityReport {
	report := integrityReport{
		Healthy:   true,
		CheckedAt: time.Now().Format(time.RFC3339),
		Issues:    0,
		Items:     []integrityItem{},
	}
	add := func(item integrityItem) {
		if !item.OK {
			report.Issues++
			if item.Required {
				report.Healthy = false
			}
		}
		report.Items = append(report.Items, item)
	}

	exe, err := os.Executable()
	if err != nil {
		exe = ""
	} else {
		exe = filepath.Clean(exe)
	}
	add(integrityItem{
		ID: "core_exe", Title: "core.exe", Path: exe,
		Required: true, OK: exe != "" && fileExists(exe), Fixable: false,
	})

	appExe := detectAppExe()
	appOK := fileExists(appExe) && strings.EqualFold(filepath.Base(appExe), "obhodfot.exe")
	add(integrityItem{
		ID: "app_exe", Title: "obhodfot.exe", Path: appExe,
		Required: true, OK: appOK, Fixable: false,
	})

	engineOK := engineFound()
	add(integrityItem{
		ID: "engine", Title: "Движок troll_obhodfot", Path: engineRoot,
		Required: true, OK: engineOK, Fixable: false,
	})

	binFiles := []struct{ id, title, name string }{
		{"winws2", winwsImage, winwsImage},
		{"windivert_dll", "WinDivert.dll", "WinDivert.dll"},
		{"windivert_sys", "WinDivert64.sys", "WinDivert64.sys"},
		{"cygwin1", "cygwin1.dll", "cygwin1.dll"},
	}
	for _, bin := range binFiles {
		p := filepath.Join(binDir, bin.name)
		add(integrityItem{
			ID: bin.id, Title: bin.title, Path: p,
			Required: true, OK: fileExists(p), Fixable: false,
		})
	}

	luaRequired := []string{
		"obhodfot-lib.lua",
		"obhodfot-blobs.lua",
		"obhodfot-antidpi.lua",
		"obhodfot-wssize-compensate.lua",
		"obhodfot-wssize-retry.lua",
	}
	missingLua := []string{}
	for _, name := range luaRequired {
		if !fileExists(filepath.Join(luaDir, name)) {
			missingLua = append(missingLua, name)
		}
	}
	luaDetail := "все файлы на месте"
	if len(missingLua) > 0 {
		luaDetail = "не хватает: " + strings.Join(missingLua, ", ")
	}
	add(integrityItem{
		ID: "lua", Title: "Lua-скрипты", Path: luaDir,
		Required: true, OK: len(missingLua) == 0, Fixable: false, Detail: luaDetail,
	})

	listRequired := []string{
		"list-general.txt",
		"list-google.txt",
		"list-ai.txt",
		"list-exclude.txt",
		"ipset-all.txt",
		"ipset-exclude.txt",
	}
	missingLists := []string{}
	for _, name := range listRequired {
		if !fileExists(filepath.Join(listsDir, name)) {
			missingLists = append(missingLists, name)
		}
	}
	listDetail := "все списки на месте"
	if len(missingLists) > 0 {
		listDetail = "не хватает: " + strings.Join(missingLists, ", ")
	}
	add(integrityItem{
		ID: "lists", Title: "Списки доменов и IP", Path: listsDir,
		Required: true, OK: len(missingLists) == 0, Fixable: false, Detail: listDetail,
	})

	profilesCount := dirHasFiles(profilesDir, ".bat")
	add(integrityItem{
		ID: "profiles_dir", Title: "Папка профилей", Path: profilesDir,
		Required: true, OK: profilesCount > 0, Fixable: true,
		Detail: fmt.Sprintf("профилей: %d", profilesCount),
	})

	maintrollPath := filepath.Join(profilesDir, systemProfile)
	add(integrityItem{
		ID: "maintroll", Title: systemProfile, Path: maintrollPath,
		Required: true, OK: fileExists(maintrollPath), Fixable: true,
	})

	settingsOK := false
	settingsDetail := "файл не найден"
	if data, err := os.ReadFile(settingsFile); err == nil {
		var parsed Settings
		if json.Unmarshal(data, &parsed) == nil {
			settingsOK = true
			settingsDetail = "файл корректен"
		} else {
			settingsDetail = "файл повреждён: " + err.Error()
		}
	}
	add(integrityItem{
		ID: "settings", Title: "settings.json", Path: settingsFile,
		Required: true, OK: settingsOK, Fixable: true, Detail: settingsDetail,
	})

	return report
}

func handleIntegrity(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		writeError(w, http.StatusMethodNotAllowed, "требуется GET")
		return
	}
	report := buildIntegrityReport()
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"healthy": report.Healthy,
		"report":  report,
	})
}

func handleInstallRepair(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	repaired := []string{}
	warnings := []string{}

	for _, dir := range []string{engineRoot, binDir, profilesDir, listsDir, luaDir, cacheDir()} {
		if strings.TrimSpace(dir) == "" {
			continue
		}
		info, err := os.Stat(dir)
		if err == nil && info.IsDir() {
			continue
		}
		if err := os.MkdirAll(dir, 0o755); err != nil {
			warnings = append(warnings, fmt.Sprintf("не удалось создать каталог %s: %v", dir, err))
			continue
		}
		repaired = append(repaired, "создан каталог "+dir)
	}

	settingsOK := false
	if data, err := os.ReadFile(settingsFile); err == nil {
		var parsed Settings
		if json.Unmarshal(data, &parsed) == nil {
			settingsOK = true
		}
	}
	if !settingsOK {
		settingsMu.Lock()
		err := writeSettingsLocked(defaultSettings())
		settingsMu.Unlock()
		if err != nil {
			warnings = append(warnings, "не удалось восстановить settings.json: "+err.Error())
		} else {
			repaired = append(repaired, "восстановлен settings.json по умолчанию")
		}
	}

	maintrollPath := filepath.Join(profilesDir, systemProfile)
	if !fileExists(maintrollPath) {
		content := strings.ReplaceAll(maintrollProfileTemplate, "\n", "\r\n")
		if err := writeFileAtomic(maintrollPath, []byte(content)); err != nil {
			warnings = append(warnings, "не удалось восстановить "+systemProfile+": "+err.Error())
		} else {
			repaired = append(repaired, "восстановлен профиль "+systemProfile)
		}
	}

	settings := currentSettings()
	if settings.AutostartWindows {
		target := detectAppExe()
		if strings.EqualFold(filepath.Base(target), "core.exe") {
			warnings = append(warnings, "obhodfot.exe не найден — автозапуск не восстановлен")
		} else {
			if !autostartRegistered() {
				if err := setAutostart(target); err != nil {
					warnings = append(warnings, "автозапуск: "+err.Error())
				} else {
					repaired = append(repaired, "восстановлен автозапуск obhodfot.exe")
				}
			}
			if !coreAutostartRegistered() {
				if err := registerCoreAutostart(); err != nil {
					warnings = append(warnings, "задача core.exe: "+err.Error())
				} else {
					repaired = append(repaired, "восстановлена фоновая задача core.exe")
				}
			}
		}
	} else {
		if autostartRegistered() {
			if err := removeAutostart(); err == nil {
				repaired = append(repaired, "удалён лишний автозапуск obhodfot.exe")
			}
		}
		if coreAutostartRegistered() {
			if err := removeCoreAutostart(); err == nil {
				repaired = append(repaired, "удалена лишняя фоновая задача core.exe")
			}
		}
	}

	if settings.DNSProtection {
		state := detectDNSState()
		if !state.Active {
			if !isAdmin() {
				warnings = append(warnings, "для восстановления DNS нужны права администратора")
			} else if report, err := enableDNS(); err != nil {
				warnings = append(warnings, "DNS: "+err.Error())
			} else {
				repaired = append(repaired, "DNS применён заново")
				warnings = append(warnings, report.Warnings...)
			}
		}
	} else if fileExists(dnsBackupFile) || dnsActiveNow() {
		if !isAdmin() {
			warnings = append(warnings, "для возврата DNS нужны права администратора")
		} else if _, err := disableDNS(); err != nil {
			warnings = append(warnings, "DNS: "+err.Error())
		} else {
			repaired = append(repaired, "DNS возвращён на исходный")
		}
	}
	invalidateDNSStateCache()

	// Синхронизируем hosts-исправление Telegram с настройкой.
	if settings.TelegramFix {
		if state := detectTelegramHostsState(); !state.Active {
			if !isAdmin() {
				warnings = append(warnings, "для hosts-исправления Telegram нужны права администратора")
			} else if err := applyTelegramHosts(); err != nil {
				warnings = append(warnings, "Telegram hosts: "+err.Error())
			} else {
				repaired = append(repaired, "Telegram hosts применён")
			}
		}
	} else if detectTelegramHostsState().Active {
		if !isAdmin() {
			warnings = append(warnings, "для очистки hosts Telegram нужны права администратора")
		} else if err := removeTelegramHosts(); err != nil {
			warnings = append(warnings, "Telegram hosts: "+err.Error())
		} else {
			repaired = append(repaired, "Telegram hosts очищен")
		}
	}

	// Добавляем правило MTProto во все профили, если его ещё нет.
	opMu.Lock()
	patched := patchProfilesTelegramMTProto()
	opMu.Unlock()
	if len(patched) > 0 {
		repaired = append(repaired, "правило Telegram MTProto добавлено: "+strings.Join(patched, ", "))
	}

	report := buildIntegrityReport()
	remaining := []string{}
	for _, item := range report.Items {
		if !item.OK && item.Required {
			remaining = append(remaining, item.Title)
		}
	}
	logLine("install repair: repaired=%d warnings=%d remaining=%d",
		len(repaired), len(warnings), len(remaining))
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":        true,
		"repaired":  repaired,
		"warnings":  warnings,
		"remaining": remaining,
		"healthy":   report.Healthy,
		"integrity": report,
	})
}

// ---------------------------------------------------------------------------
// Защита локального API и авто-перезапуск при смене сети
// ---------------------------------------------------------------------------

func currentAPIToken() string {
	value, _ := apiToken.Load().(string)
	return value
}

func setAPIToken(token string) {
	apiToken.Store(token)
}

func isLoopbackHost(host string) bool {
	host = strings.Trim(strings.ToLower(strings.TrimSpace(host)), "[]")
	if host == "localhost" {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}

// initAPIToken генерирует случайный токен сессии и пишет его в файл
// %LOCALAPPDATA%\obhodfot\core.token. UI читает файл и передаёт токен в
// заголовке X-Obhodfot-Token.
func initAPIToken() (string, error) {
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return "", err
	}
	token := hex.EncodeToString(raw)
	path := filepath.Join(cacheDir(), apiTokenFile)
	if err := writeFileAtomic(path, []byte(token+"\n")); err != nil {
		return "", err
	}
	setAPIToken(token)
	return token, nil
}

// bindAPIListener занимает адрес API и только после успешного bind создаёт
// новый токен сессии. Если порт уже занят другим core.exe, файл core.token
// не трогается — работающий экземпляр продолжает обслуживать UI.
func bindAPIListener(address string) (net.Listener, error) {
	listener, err := net.Listen("tcp", address)
	if err != nil {
		return nil, fmt.Errorf("не удалось занять %s (возможно, core.exe уже запущен): %w", address, err)
	}
	if _, err := initAPIToken(); err != nil {
		_ = listener.Close()
		return nil, fmt.Errorf("не удалось создать токен доступа: %w", err)
	}
	return listener, nil
}

// removeAPIToken удаляет файл токена только если он всё ещё принадлежит
// этому экземпляру core.exe — чтобы не стереть токен нового процесса.
func removeAPIToken() {
	token := currentAPIToken()
	if token == "" {
		return
	}
	path := filepath.Join(cacheDir(), apiTokenFile)
	data, err := os.ReadFile(path)
	if err != nil {
		return
	}
	if strings.TrimSpace(string(data)) == token {
		_ = os.Remove(path)
	}
}

// localGuard не пускает в loopback-API браузерные страницы (CSRF/DNS
// rebinding), проверяет loopback-адрес клиента, токен сессии и требует
// JSON для POST-запросов.
func localGuard(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'")
		w.Header().Set("Cache-Control", "no-store")

		remoteHost := r.RemoteAddr
		if parsedHost, _, err := net.SplitHostPort(remoteHost); err == nil {
			remoteHost = parsedHost
		}
		if !isLoopbackHost(remoteHost) {
			writeError(w, http.StatusForbidden, "forbidden remote address")
			return
		}
		if strings.EqualFold(strings.TrimSpace(r.Header.Get("Sec-Fetch-Site")), "cross-site") {
			writeError(w, http.StatusForbidden, "forbidden fetch site")
			return
		}
		host := r.Host
		if parsedHost, _, err := net.SplitHostPort(host); err == nil {
			host = parsedHost
		}
		if !isLoopbackHost(host) {
			writeError(w, http.StatusForbidden, "forbidden host")
			return
		}
		if origin := strings.TrimSpace(r.Header.Get("Origin")); origin != "" {
			parsed, err := url.Parse(origin)
			originHost := ""
			if err == nil {
				originHost = parsed.Hostname()
			}
			if !isLoopbackHost(originHost) {
				writeError(w, http.StatusForbidden, "forbidden origin")
				return
			}
		}
		expected := currentAPIToken()
		provided := strings.TrimSpace(r.Header.Get(apiTokenHeader))
		if expected == "" || len(provided) != len(expected) ||
			subtle.ConstantTimeCompare([]byte(provided), []byte(expected)) != 1 {
			writeError(w, http.StatusUnauthorized, "некорректный или отсутствующий токен доступа")
			return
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
		"ok":            true,
		"version":       coreVersion,
		"engine_found":  engineFound(),
		"is_admin":      isAdmin(),
		"api_protected": true,
	})
}

// ---------------------------------------------------------------------------
// Реальное состояние системы для индикаторов в настройках
// ---------------------------------------------------------------------------

type autostartStateInfo struct {
	Enabled        bool   `json:"enabled"`
	Registered     bool   `json:"registered"`
	Target         string `json:"target"`
	CoreRegistered bool   `json:"core_registered"`
}

type serviceStateInfo struct {
	APIRunning     bool   `json:"api_running"`
	Version        string `json:"version"`
	IsAdmin        bool   `json:"is_admin"`
	EngineFound    bool   `json:"engine_found"`
	EngineRunning  bool   `json:"engine_running"`
	TaskRegistered bool   `json:"task_registered"`
}

type systemStatus struct {
	DNS       dnsStateInfo           `json:"dns"`
	Autostart autostartStateInfo     `json:"autostart"`
	Service   serviceStateInfo       `json:"service"`
	Telegram  telegramHostsStateInfo `json:"telegram"`
}

func buildSystemStatus() systemStatus {
	settings := currentSettings()
	coreTask := coreAutostartRegistered()
	return systemStatus{
		DNS: detectDNSStateCached(),
		Autostart: autostartStateInfo{
			Enabled:        settings.AutostartWindows,
			Registered:     autostartRegistered(),
			Target:         detectAppExe(),
			CoreRegistered: coreTask,
		},
		Service: serviceStateInfo{
			APIRunning:     true,
			Version:        coreVersion,
			IsAdmin:        isAdmin(),
			EngineFound:    engineFound(),
			EngineRunning:  isEngineRunning(),
			TaskRegistered: coreTask,
		},
		Telegram: detectTelegramHostsState(),
	}
}

func handleSystemStatus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		writeError(w, http.StatusMethodNotAllowed, "требуется GET")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":     true,
		"status": buildSystemStatus(),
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

// handleNetworkChange вызывается после смены сети/выхода из сна. Кэш
// автоподбора устарел; если обход был активен, запускаем автоподбор заново
// (а при невозможности — перезапускаем текущий профиль как раньше).
func handleNetworkChange(reason string) {
	if autotestRunning() {
		return
	}
	invalidateAutotestCache()
	if !isAdmin() || !engineFound() {
		return
	}
	if !isEngineRunning() {
		return
	}
	logLine("network change (%s): starting profile autotest", reason)
	if err := beginAutotest(); err != nil {
		logLine("network change autotest failed: %v", err)
		restartActiveForNetworkChange(reason)
	}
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
		// Сеть изменилась — прошлый результат автоподбора больше не актуален.
		invalidateAutotestCache()
		if !currentSettings().AutoRestartNetwork {
			continue
		}
		if !isAdmin() {
			continue
		}
		go handleNetworkChange(reason)
	}
}

func watchdogStatus() (int, string, string) {
	watchdogMu.Lock()
	defer watchdogMu.Unlock()
	last := ""
	if !watchdogLastRestart.IsZero() {
		last = watchdogLastRestart.Format(time.RFC3339)
	}
	return watchdogRestarts, last, watchdogLastReason
}

// watchdogTick проверяет, что winws2.exe всё ещё жив и обслуживает активный
// профиль. Если процесс упал (или родительский cmd завершился, а winws2
// остался висеть), профиль автоматически перезапускается.
func watchdogTick() {
	if autotestRunning() || !isAdmin() || !engineFound() {
		return
	}
	if !opMu.TryLock() {
		return
	}
	defer opMu.Unlock()
	if autotestRunning() {
		return
	}

	mu.Lock()
	desired := desiredProfile
	active := activeProfile
	mu.Unlock()
	if desired == "" {
		return
	}

	running := isEngineRunningNow()
	// Если winws2.exe жив и числится за нужным профилем — всё в порядке.
	// После перезапуска core.exe engineCmd может быть nil, хотя движок,
	// запущенный прошлым экземпляром, продолжает работать: не трогаем его.
	if running && active == desired {
		watchdogMu.Lock()
		if !watchdogNextTry.IsZero() {
			watchdogAttempts = 0
			watchdogNextTry = time.Time{}
		}
		watchdogMu.Unlock()
		return
	}

	watchdogMu.Lock()
	waitUntil := watchdogNextTry
	watchdogMu.Unlock()
	if !waitUntil.IsZero() && time.Now().Before(waitUntil) {
		return
	}

	name, err := validateProfileName(desired)
	if err != nil || !fileExists(filepath.Join(profilesDir, name)) {
		logLine("watchdog: profile %q is no longer available", desired)
		mu.Lock()
		if desiredProfile == desired {
			desiredProfile = ""
		}
		mu.Unlock()
		return
	}

	reason := "engine process exited"
	if running && active == "" {
		reason = "engine hangs / parent process exited"
	}
	logLine("watchdog: %s (%s), restarting %s", winwsImage, reason, name)
	if _, err := startProfileLocked(name); err != nil {
		logLine("watchdog: restart failed: %v", err)
		// startProfileLocked при ошибке мог очистить desiredProfile —
		// сохраняем намерение и повторим с нарастающей паузой.
		mu.Lock()
		desiredProfile = name
		mu.Unlock()
		watchdogMu.Lock()
		watchdogAttempts++
		delay := time.Duration(watchdogAttempts) * 10 * time.Second
		if delay > time.Minute {
			delay = time.Minute
		}
		watchdogNextTry = time.Now().Add(delay)
		watchdogMu.Unlock()
		return
	}

	watchdogMu.Lock()
	watchdogRestarts++
	watchdogLastRestart = time.Now()
	watchdogLastReason = reason
	watchdogAttempts = 0
	watchdogNextTry = time.Time{}
	watchdogMu.Unlock()
	logLine("watchdog: %s (%s) restarted", name, reason)
}

// watchEngine — фоновая проверка живости winws2.exe.
func watchEngine() {
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	for range ticker.C {
		watchdogTick()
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

// normalizeListenAddress пропускает только loopback-адреса. Явный
// не-loopback адрес в OBHODFOT_ADDR отклоняется, чтобы API нельзя было
// случайно выставить в сеть.
func normalizeListenAddress(raw string) (string, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return defaultListenAddress, nil
	}
	host, port, err := net.SplitHostPort(raw)
	if err != nil {
		return "", fmt.Errorf("некорректный OBHODFOT_ADDR %q: %v", raw, err)
	}
	if !isLoopbackHost(host) {
		return "", fmt.Errorf("OBHODFOT_ADDR должен быть loopback-адресом (127.0.0.1), получено %q", host)
	}
	portNumber, err := strconv.Atoi(port)
	if err != nil || portNumber <= 0 || portNumber > 65535 {
		return "", fmt.Errorf("некорректный порт в OBHODFOT_ADDR: %q", port)
	}
	return net.JoinHostPort(host, port), nil
}

func main() {
	listenAddress, err := normalizeListenAddress(os.Getenv("OBHODFOT_ADDR"))
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}

	engineRoot = resolveEngineRoot()
	binDir = filepath.Join(engineRoot, "bin")
	profilesDir = filepath.Join(engineRoot, "profiles")
	listsDir = filepath.Join(engineRoot, "lists")
	luaDir = filepath.Join(engineRoot, "lua")

	stateFile = filepath.Join(cacheDir(), "core_state.json")
	logFile = filepath.Join(cacheDir(), "core.log")
	engineLog = filepath.Join(cacheDir(), "engine.log")
	autotestCacheFile = filepath.Join(cacheDir(), "autotest_cache.json")
	settingsFile = filepath.Join(engineRoot, "settings.json")
	dnsBackupFile = filepath.Join(cacheDir(), "dns_backup.json")
	hostsFile = defaultHostsPath()

	// Занимаем порт ДО любых побочных эффектов и ДО записи токена.
	// Второй экземпляр core.exe (например, повторный запуск из планировщика
	// или UAC-запуск, пока первый уже работает) не должен перезаписывать
	// core.token: иначе живой core.exe перестаёт принимать запросы UI
	// (401 на все запросы) и выглядит как «core.exe не отвечает».
	listener, err := bindAPIListener(listenAddress)
	if err != nil {
		logLine("core start failed: %v", err)
		fmt.Fprintln(os.Stderr, err.Error())
		os.Exit(1)
	}

	rotateLog()
	appSettings = loadSettings()
	migrateAutostartDefaults()
	// Показываем последний результат автоподбора из кэша, но не запускаем
	// перебор при каждом старте приложения.
	loadAutotestCache()

	logLine("core starting, engine root: %s", engineRoot)
	logLine("admin: %v, engine found: %v", isAdmin(), engineFound())
	logLine("settings: %+v", currentSettings())

	// Синхронизируем hosts-исправление Telegram с настройкой при старте:
	// включено — гарантируем управляемый блок, выключено — убираем хвосты.
	syncTelegramHostsOnStartup()

	// Добавляем правило MTProto во все профили (включая профили, созданные
	// в предыдущих версиях), чтобы Telegram Desktop не резался DPI.
	opMu.Lock()
	patchProfilesTelegramMTProto()
	opMu.Unlock()

	// Восстанавливаем активный профиль, только если процесс действительно жив.
	activeProfile = loadState()
	if activeProfile != "" && !isEngineRunning() {
		activeProfile = ""
		clearState()
	} else if activeProfile != "" {
		mu.Lock()
		desiredProfile = activeProfile
		mu.Unlock()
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
	mux.HandleFunc("/autotest/skip", handleAutotestSkip)
	mux.HandleFunc("/system/status", handleSystemStatus)
	mux.HandleFunc("/backup/export", handleBackupExport)
	mux.HandleFunc("/backup/import", handleBackupImport)
	mux.HandleFunc("/integrity", handleIntegrity)
	mux.HandleFunc("/install/repair", handleInstallRepair)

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

	// Watchdog: перезапуск упавшего/зависшего winws2.exe.
	go watchEngine()

	signalChannel := make(chan os.Signal, 1)
	signal.Notify(signalChannel, os.Interrupt, syscall.SIGTERM)
	go func() {
		<-signalChannel
		logLine("termination signal received")
		killEngine()
		if err := removeTelegramHosts(); err != nil {
			logLine("termination telegram hosts cleanup failed: %v", err)
		}
		removeAPIToken()
		os.Exit(0)
	}()

	logLine("listening on http://%s", listenAddress)
	if err := server.Serve(listener); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logLine("server stopped: %v", err)
		killEngine()
		if cleanupErr := removeTelegramHosts(); cleanupErr != nil {
			logLine("server stop telegram hosts cleanup failed: %v", cleanupErr)
		}
		removeAPIToken()
		os.Exit(1)
	}
}
