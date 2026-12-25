package main

import (
	"archive/zip"
	"bytes"
	"encoding/base64"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestNormalizeListenAddress(t *testing.T) {
	cases := []struct {
		name    string
		input   string
		want    string
		wantErr bool
	}{
		{"default", "", defaultListenAddress, false},
		{"loopback", "127.0.0.1:17890", "127.0.0.1:17890", false},
		{"localhost", "localhost:18000", "localhost:18000", false},
		{"ipv6", "[::1]:17890", "[::1]:17890", false},
		{"wildcard", ":17890", "", true},
		{"all interfaces", "0.0.0.0:17890", "", true},
		{"public ip", "192.168.1.10:17890", "", true},
		{"bad port", "127.0.0.1:99999", "", true},
		{"missing port", "127.0.0.1", "", true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, err := normalizeListenAddress(tc.input)
			if tc.wantErr {
				if err == nil {
					t.Fatalf("expected error, got %q", got)
				}
				return
			}
			if err != nil {
				t.Fatalf("unexpected error: %v", err)
			}
			if got != tc.want {
				t.Fatalf("got %q, want %q", got, tc.want)
			}
		})
	}
}

func TestTokenElevationProbe(t *testing.T) {
	if _, ok := tokenIsElevated(); !ok {
		t.Fatal("tokenIsElevated must succeed on Windows")
	}
	_ = isAdmin()
}

func TestAPITokenNotOverwrittenWhenPortBusy(t *testing.T) {
	t.Setenv("LOCALAPPDATA", t.TempDir())
	setAPIToken("")

	occupied, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer occupied.Close()

	first, err := bindAPIListener(occupied.Addr().String())
	_ = first
	if err == nil {
		t.Fatal("bindAPIListener must fail on an occupied port")
	}
	if got := currentAPIToken(); got != "" {
		t.Fatalf("token must not be generated on bind failure, got %q", got)
	}

	// Первый экземпляр уже пишет токен — второй запуск не должен его менять.
	tokenA, err := initAPIToken()
	if err != nil {
		t.Fatal(err)
	}
	tokenPath := filepath.Join(cacheDir(), apiTokenFile)
	before, err := os.ReadFile(tokenPath)
	if err != nil {
		t.Fatal(err)
	}

	_, err = bindAPIListener(occupied.Addr().String())
	if err == nil {
		t.Fatal("second bindAPIListener must fail while the port is busy")
	}
	after, err := os.ReadFile(tokenPath)
	if err != nil {
		t.Fatal(err)
	}
	if string(after) != string(before) || currentAPIToken() != tokenA {
		t.Fatalf("busy port overwrote active core token: before=%q after=%q current=%q",
			strings.TrimSpace(string(before)), strings.TrimSpace(string(after)), currentAPIToken())
	}

	// removeAPIToken удаляет только свой токен.
	if err := os.WriteFile(tokenPath, []byte("another-instance-token\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	removeAPIToken()
	if _, err := os.Stat(tokenPath); err != nil {
		t.Fatal("foreign token file must not be removed by old instance")
	}
	if _, err := initAPIToken(); err != nil {
		t.Fatal(err)
	}
	removeAPIToken()
	if _, err := os.Stat(tokenPath); !os.IsNotExist(err) {
		t.Fatalf("own token file must be removed, stat err=%v", err)
	}
}

func TestPortableCacheDirFor(t *testing.T) {
	dir := t.TempDir()
	exe := filepath.Join(dir, "core.exe")
	if err := os.WriteFile(exe, []byte("x"), 0o755); err != nil {
		t.Fatal(err)
	}
	if _, ok := portableCacheDirFor(exe); ok {
		t.Fatal("portable cache dir must be off without portable.flag")
	}
	marker := filepath.Join(dir, portableMarker)
	if err := os.WriteFile(marker, []byte("portable\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	got, ok := portableCacheDirFor(exe)
	if !ok {
		t.Fatal("portable cache dir must be on with portable.flag")
	}
	want := filepath.Join(dir, portableDataDirName)
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
	if _, ok := portableCacheDirFor(""); ok {
		t.Fatal("empty exe path must not be portable")
	}
}

func TestIsLoopbackHost(t *testing.T) {
	for _, host := range []string{"127.0.0.1", "127.0.0.2", "::1", "[::1]", "localhost", "LOCALHOST"} {
		if !isLoopbackHost(host) {
			t.Errorf("expected %q to be loopback", host)
		}
	}
	for _, host := range []string{"", "0.0.0.0", "192.168.1.1", "example.com", "localhost.evil"} {
		if isLoopbackHost(host) {
			t.Errorf("expected %q to be rejected", host)
		}
	}
}

func TestResolveDNSConfigProviders(t *testing.T) {
	tests := []struct {
		provider string
		ipv4     string
		ipv6     string
		doh      string
	}{
		{dnsProviderCloudflare, "1.1.1.1", "2606:4700:4700::1111", "https://cloudflare-dns.com/dns-query"},
		{dnsProviderGoogle, "8.8.8.8", "2001:4860:4860::8888", "https://dns.google/dns-query"},
		{dnsProviderQuad9, "9.9.9.9", "2620:fe::fe", "https://dns.quad9.net/dns-query"},
		{dnsProviderAdGuard, "94.140.14.14", "2a10:50c0::ad1:ff", "https://dns.adguard-dns.com/dns-query"},
	}
	for _, tc := range tests {
		t.Run(tc.provider, func(t *testing.T) {
			cfg, err := resolveDNSConfig(Settings{DNSProvider: tc.provider})
			if err != nil {
				t.Fatalf("unexpected error: %v", err)
			}
			if cfg.Provider != tc.provider {
				t.Fatalf("provider = %q, want %q", cfg.Provider, tc.provider)
			}
			if len(cfg.IPv4) == 0 || cfg.IPv4[0] != tc.ipv4 {
				t.Fatalf("ipv4 = %v, want first %s", cfg.IPv4, tc.ipv4)
			}
			if len(cfg.IPv6) == 0 || cfg.IPv6[0] != tc.ipv6 {
				t.Fatalf("ipv6 = %v, want first %s", cfg.IPv6, tc.ipv6)
			}
			if cfg.DoH != tc.doh {
				t.Fatalf("doh = %q, want %q", cfg.DoH, tc.doh)
			}
		})
	}

	// Пустой провайдер считается Cloudflare.
	cfg, err := resolveDNSConfig(Settings{})
	if err != nil || cfg.Provider != dnsProviderCloudflare {
		t.Fatalf("empty provider: cfg=%+v err=%v", cfg, err)
	}
}

func TestResolveDNSConfigCustom(t *testing.T) {
	valid := Settings{
		DNSProvider:        dnsProviderCustom,
		DNSCustomPrimary:   "10.0.0.1",
		DNSCustomSecondary: "10.0.0.2",
		DNSCustomDoH:       "https://dns.example.com/dns-query",
	}
	cfg, err := resolveDNSConfig(valid)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if len(cfg.IPv4) != 2 || cfg.IPv4[0] != "10.0.0.1" || cfg.IPv4[1] != "10.0.0.2" {
		t.Fatalf("unexpected ipv4: %v", cfg.IPv4)
	}
	if cfg.DoH != valid.DNSCustomDoH {
		t.Fatalf("unexpected doh: %q", cfg.DoH)
	}

	ipv6Only := Settings{DNSProvider: dnsProviderCustom, DNSCustomPrimary: "2001:db8::1"}
	cfg, err = resolveDNSConfig(ipv6Only)
	if err != nil {
		t.Fatalf("ipv6 custom failed: %v", err)
	}
	if len(cfg.IPv6) != 1 || len(cfg.IPv4) != 0 {
		t.Fatalf("unexpected custom v6 config: %+v", cfg)
	}

	invalid := []Settings{
		{DNSProvider: dnsProviderCustom},
		{DNSProvider: dnsProviderCustom, DNSCustomPrimary: "not-an-ip"},
		{DNSProvider: dnsProviderCustom, DNSCustomPrimary: "1.1.1.1", DNSCustomSecondary: "300.1.1.1"},
		{DNSProvider: dnsProviderCustom, DNSCustomPrimary: "1.1.1.1", DNSCustomDoH: "http://example.com/dns-query"},
		{DNSProvider: "unknown", DNSCustomPrimary: "1.1.1.1"},
	}
	for _, settings := range invalid {
		if _, err := resolveDNSConfig(settings); err == nil {
			t.Errorf("expected error for %+v", settings)
		}
	}
}

func TestNormalizeDNSSettings(t *testing.T) {
	next := Settings{}
	if err := normalizeDNSSettings(&next, false); err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if next.DNSProvider != dnsProviderCloudflare {
		t.Fatalf("default provider = %q", next.DNSProvider)
	}

	next = Settings{DNSProvider: " GOOGLE "}
	if err := normalizeDNSSettings(&next, true); err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if next.DNSProvider != dnsProviderGoogle {
		t.Fatalf("normalized provider = %q", next.DNSProvider)
	}

	// Невалидный custom не мешает сохранить настройки, пока защита выключена.
	next = Settings{DNSProvider: dnsProviderCustom, DNSCustomPrimary: "bad"}
	if err := normalizeDNSSettings(&next, false); err != nil {
		t.Fatalf("custom should not be validated when disabled: %v", err)
	}
	if err := normalizeDNSSettings(&next, true); err == nil {
		t.Fatal("expected validation error for enabled custom DNS")
	}

	next = Settings{DNSProvider: "bogus"}
	if err := normalizeDNSSettings(&next, false); err == nil {
		t.Fatal("expected error for unknown provider")
	}
}

func TestParseAdapterDNSPayload(t *testing.T) {
	payload := []map[string]any{
		{"name": "Ethernet", "ipv4": []string{"1.1.1.1", " 1.1.1.1 ", "1.0.0.1"}, "ipv6": []string{"2606:4700:4700::1111"}},
		{"name": "  ", "ipv4": []string{"8.8.8.8"}},
	}
	raw, _ := json.Marshal(payload)
	adapters, err := parseAdapterDNSPayload(base64.StdEncoding.EncodeToString(raw))
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if len(adapters) != 1 {
		t.Fatalf("expected 1 adapter, got %d", len(adapters))
	}
	if adapters[0].Name != "Ethernet" || len(adapters[0].IPv4) != 2 || adapters[0].IPv4[0] != "1.1.1.1" {
		t.Fatalf("unexpected adapter: %+v", adapters[0])
	}

	// Одиночный объект вместо массива.
	single, _ := json.Marshal(map[string]any{"name": "Wi-Fi", "ipv4": []string{"9.9.9.9"}})
	adapters, err = parseAdapterDNSPayload(base64.StdEncoding.EncodeToString(single))
	if err != nil || len(adapters) != 1 || adapters[0].Name != "Wi-Fi" {
		t.Fatalf("single object parse failed: adapters=%+v err=%v", adapters, err)
	}

	if adapters, err = parseAdapterDNSPayload(""); err == nil {
		t.Fatalf("expected error for empty payload, got %+v", adapters)
	}
	if adapters, err = parseAdapterDNSPayload("!!!not-base64"); err == nil {
		t.Fatalf("expected error for bad base64, got %+v", adapters)
	}
	if adapters, err = parseAdapterDNSPayload(base64.StdEncoding.EncodeToString([]byte("null"))); err != nil || len(adapters) != 0 {
		t.Fatalf("null payload: adapters=%+v err=%v", adapters, err)
	}
}

func TestAdapterDNSProtected(t *testing.T) {
	expected := map[string]bool{"1.1.1.1": true, "1.0.0.1": true}
	if !adapterDNSProtected(dnsAdapterState{IPv4: []string{"1.1.1.1", "1.0.0.1"}}, expected) {
		t.Fatal("expected adapter to be protected")
	}
	if adapterDNSProtected(dnsAdapterState{IPv4: []string{"1.1.1.1", "8.8.8.8"}}, expected) {
		t.Fatal("mixed servers must not be protected")
	}
	if adapterDNSProtected(dnsAdapterState{}, expected) {
		t.Fatal("empty servers must not be protected")
	}
}

func TestAutotestInterruptedAndWait(t *testing.T) {
	skip := make(chan struct{})
	cancel := make(chan struct{})
	if skipped, cancelled := autotestInterrupted(skip, cancel); skipped || cancelled {
		t.Fatal("open channels must not report interruption")
	}
	close(skip)
	if skipped, cancelled := autotestInterrupted(skip, cancel); !skipped || cancelled {
		t.Fatalf("expected skip, got skipped=%v cancelled=%v", skipped, cancelled)
	}

	cancel2 := make(chan struct{})
	cancelledDone := make(chan bool, 1)
	go func() {
		_, c := waitAutotest(2*time.Second, make(chan struct{}), cancel2)
		cancelledDone <- c
	}()
	close(cancel2)
	select {
	case cancelled := <-cancelledDone:
		if !cancelled {
			t.Fatal("expected waitAutotest to report cancel")
		}
	case <-time.After(500 * time.Millisecond):
		t.Fatal("waitAutotest did not react to cancel")
	}
}

func setupTempEngine(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	engineRoot = filepath.Join(root, engineDirName)
	binDir = filepath.Join(engineRoot, "bin")
	profilesDir = filepath.Join(engineRoot, "profiles")
	listsDir = filepath.Join(engineRoot, "lists")
	luaDir = filepath.Join(engineRoot, "lua")
	settingsFile = filepath.Join(engineRoot, "settings.json")
	hostsFile = filepath.Join(root, "hosts")
	cacheRoot := filepath.Join(root, "cache")
	autotestCacheFile = filepath.Join(cacheRoot, "autotest_cache.json")
	autoMu.Lock()
	autoState = emptyAutotestState()
	autoMu.Unlock()
	for _, dir := range []string{binDir, profilesDir, listsDir, luaDir} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	settingsMu.Lock()
	appSettings = defaultSettings()
	settingsMu.Unlock()
	return root
}

func TestBackupExport(t *testing.T) {
	root := setupTempEngine(t)
	profileContent := "@echo off\r\necho test\r\n"
	if err := os.WriteFile(filepath.Join(profilesDir, "test.bat"), []byte(profileContent), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(profilesDir, systemProfile), []byte("@echo off\r\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	// Не .zip должен отклоняться.
	body, _ := json.Marshal(backupRequest{Path: filepath.Join(root, "backup.txt")})
	req := httptest.NewRequest(http.MethodPost, "/backup/export", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	handleBackupExport(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for .txt, got %d: %s", rec.Code, rec.Body.String())
	}

	target := filepath.Join(root, "backup.zip")
	body, _ = json.Marshal(backupRequest{Path: target})
	req = httptest.NewRequest(http.MethodPost, "/backup/export", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	rec = httptest.NewRecorder()
	handleBackupExport(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("export failed: %d %s", rec.Code, rec.Body.String())
	}

	zr, err := zip.OpenReader(target)
	if err != nil {
		t.Fatal(err)
	}
	defer zr.Close()
	entries := map[string]string{}
	for _, f := range zr.File {
		rc, err := f.Open()
		if err != nil {
			t.Fatal(err)
		}
		var buf bytes.Buffer
		if _, err := buf.ReadFrom(rc); err != nil {
			t.Fatal(err)
		}
		_ = rc.Close()
		entries[f.Name] = buf.String()
	}
	if _, ok := entries["manifest.json"]; !ok {
		t.Fatal("manifest.json missing")
	}
	if _, ok := entries["settings.json"]; !ok {
		t.Fatal("settings.json missing")
	}
	if entries["profiles/test.bat"] != profileContent {
		t.Fatalf("profile content mismatch: %q", entries["profiles/test.bat"])
	}
	var manifest backupManifest
	if err := json.Unmarshal([]byte(entries["manifest.json"]), &manifest); err != nil {
		t.Fatal(err)
	}
	if manifest.Format != "obhodfot-backup" || manifest.Version != backupFormatVersion || manifest.AppVersion != coreVersion {
		t.Fatalf("unexpected manifest: %+v", manifest)
	}
}

func writeTestZip(t *testing.T, path string, files map[string]string) {
	t.Helper()
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	for name, content := range files {
		w, err := zw.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := w.Write([]byte(content)); err != nil {
			t.Fatal(err)
		}
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, buf.Bytes(), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestBackupImportRejectsBadArchives(t *testing.T) {
	root := setupTempEngine(t)
	if err := os.WriteFile(filepath.Join(profilesDir, "keep.bat"), []byte("@echo off\r\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	validManifest := `{"format":"obhodfot-backup","version":1,"profiles":["a.bat"]}`
	cases := []struct {
		name  string
		files map[string]string
	}{
		{
			name:  "path traversal",
			files: map[string]string{"manifest.json": validManifest, "profiles/../evil.bat": "@echo off"},
		},
		{
			name:  "absolute path",
			files: map[string]string{"manifest.json": validManifest, "/evil.bat": "@echo off"},
		},
		{
			name:  "missing manifest",
			files: map[string]string{"profiles/a.bat": "@echo off"},
		},
		{
			name:  "wrong format",
			files: map[string]string{"manifest.json": `{"format":"other","version":1}`, "profiles/a.bat": "@echo off"},
		},
		{
			name:  "future version",
			files: map[string]string{"manifest.json": `{"format":"obhodfot-backup","version":999}`, "profiles/a.bat": "@echo off"},
		},
		{
			name:  "no profiles",
			files: map[string]string{"manifest.json": validManifest},
		},
		{
			name:  "bad profile name",
			files: map[string]string{"manifest.json": validManifest, "profiles/bad.exe": "x"},
		},
		{
			name:  "nested profile path",
			files: map[string]string{"manifest.json": validManifest, "profiles/sub/a.bat": "@echo off"},
		},
		{
			name:  "invalid settings",
			files: map[string]string{"manifest.json": validManifest, "profiles/a.bat": "@echo off", "settings.json": "{not json"},
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			archive := filepath.Join(root, "bad.zip")
			writeTestZip(t, archive, tc.files)
			body, _ := json.Marshal(backupRequest{Path: archive})
			req := httptest.NewRequest(http.MethodPost, "/backup/import", bytes.NewReader(body))
			req.Header.Set("Content-Type", "application/json")
			rec := httptest.NewRecorder()
			handleBackupImport(rec, req)
			if rec.Code != http.StatusBadRequest {
				t.Fatalf("expected 400, got %d: %s", rec.Code, rec.Body.String())
			}
		})
	}

	// Профили в папке не должны были измениться.
	if _, err := os.Stat(filepath.Join(profilesDir, "keep.bat")); err != nil {
		t.Fatalf("existing profile disappeared: %v", err)
	}
	if _, err := os.Stat(filepath.Join(profilesDir, "a.bat")); err == nil {
		t.Fatal("bad archive must not create profiles")
	}
}

func TestTelegramHostsFileApplyRemove(t *testing.T) {
	setupTempEngine(t)
	path := hostsFile
	original := "# user comment\r\n127.0.0.1 localhost\r\n10.0.0.5 myhost\r\n"
	if err := os.WriteFile(path, []byte(original), 0o644); err != nil {
		t.Fatal(err)
	}

	changed, err := applyTelegramHostsFile(path)
	if err != nil {
		t.Fatalf("applyTelegramHostsFile: %v", err)
	}
	if !changed {
		t.Fatal("expected hosts file to change")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	text := string(data)
	if !strings.HasPrefix(text, original) {
		t.Fatalf("existing hosts content changed:\n%s", text)
	}
	if !strings.Contains(text, hostsBlockBegin) || !strings.Contains(text, hostsBlockEnd) {
		t.Fatalf("managed markers missing:\n%s", text)
	}
	if !strings.Contains(text, telegramHostsIP+" web.telegram.org") ||
		!strings.Contains(text, telegramHostsIP+" kws2.web.telegram.org") {
		t.Fatalf("telegram mappings missing:\n%s", text)
	}
	if count := strings.Count(text, telegramHostsIP+" "); count != len(telegramHostsDomains) {
		t.Fatalf("mapping count = %d, want %d", count, len(telegramHostsDomains))
	}
	if !telegramHostsActiveIn(data) {
		t.Fatal("hosts block must be detected as active")
	}

	changed, err = applyTelegramHostsFile(path)
	if err != nil || changed {
		t.Fatalf("second apply must be a no-op: changed=%v err=%v", changed, err)
	}

	changed, err = removeTelegramHostsFile(path)
	if err != nil {
		t.Fatalf("removeTelegramHostsFile: %v", err)
	}
	if !changed {
		t.Fatal("expected hosts file to change on remove")
	}
	data, err = os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if string(data) != original {
		t.Fatalf("hosts content after remove:\n%q\nwant:\n%q", string(data), original)
	}
	if telegramHostsActiveIn(data) {
		t.Fatal("hosts block must not be active after remove")
	}
	changed, err = removeTelegramHostsFile(path)
	if err != nil || changed {
		t.Fatalf("second remove must be a no-op: changed=%v err=%v", changed, err)
	}
}

func TestTelegramHostsFileMissing(t *testing.T) {
	setupTempEngine(t)
	path := hostsFile
	changed, err := removeTelegramHostsFile(path)
	if err != nil || changed {
		t.Fatalf("remove missing hosts: changed=%v err=%v", changed, err)
	}
	changed, err = applyTelegramHostsFile(path)
	if err != nil || !changed {
		t.Fatalf("apply to missing hosts: changed=%v err=%v", changed, err)
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if !telegramHostsActiveIn(data) {
		t.Fatal("hosts block must be active in new file")
	}
}

func TestEnsureTelegramMTProtoRule(t *testing.T) {
	content := "@echo off\r\nrem test\r\n--name=IP ^\r\n--lua-desync=fake\r\n\r\nexit /b %errorlevel%\r\n"
	updated, changed := ensureTelegramMTProtoRule(content)
	if !changed {
		t.Fatal("expected rule to be added")
	}
	if !strings.Contains(updated, "--filter-l7=mtproto") ||
		!strings.Contains(updated, "--payload=mtproto_initial") ||
		!strings.Contains(updated, `--name="Telegram MTProto"`) {
		t.Fatalf("rule missing:\n%s", updated)
	}
	if strings.Index(updated, "--filter-l7=mtproto") > strings.Index(updated, "exit /b") {
		t.Fatalf("rule must be before exit:\n%s", updated)
	}
	if !strings.Contains(updated, "--lua-desync=fake ^\r\n--new ^\r\n") {
		t.Fatalf("previous winws2 line must end with continuation caret:\n%s", updated)
	}
	if !strings.Contains(updated, "\r\n--new ^\r\n") {
		t.Fatalf("CRLF line endings must be preserved:\n%s", updated)
	}
	again, changed := ensureTelegramMTProtoRule(updated)
	if changed || again != updated {
		t.Fatal("second patch must be a no-op")
	}
}

func TestTelegramHostsBlockWithoutEndMarker(t *testing.T) {
	original := "127.0.0.1 localhost\n"
	truncated := original + hostsBlockBegin + "\n149.154.167.220 telegram.org\n"
	stripped, changed := stripTelegramHostsBlock([]byte(truncated))
	if !changed {
		t.Fatal("expected truncated block to be stripped")
	}
	if string(stripped) != original {
		t.Fatalf("stripped = %q, want %q", string(stripped), original)
	}
}

func TestMaintrollTemplateAndListsCoverTelegram(t *testing.T) {
	if !strings.Contains(maintrollProfileTemplate, "--filter-l7=mtproto") ||
		!strings.Contains(maintrollProfileTemplate, "--payload=mtproto_initial") {
		t.Fatal("maintroll template must include Telegram MTProto rule")
	}
	if !strings.Contains(maintrollProfileTemplate, "tls_4pda ^\n--new ^\n--name=\"Telegram MTProto\"") {
		t.Fatal("MTProto rule must continue the winws2 command via caret")
	}
	for _, domain := range []string{"web.telegram.org", "kws2.web.telegram.org", "api.telegram.org", "tdesktop.com"} {
		if !strings.Contains(strings.Join(blockedGeneralDomains, "\n"), domain) {
			t.Fatalf("blockedGeneralDomains missing %s", domain)
		}
	}
}

func TestTelegramFixSettingDefault(t *testing.T) {
	setupTempEngine(t)
	if !defaultSettings().TelegramFix {
		t.Fatal("telegram_fix must be enabled by default")
	}
	if err := os.WriteFile(settingsFile, []byte(`{"dns_provider":"cloudflare"}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if !loadSettings().TelegramFix {
		t.Fatal("old settings.json without telegram_fix must enable it")
	}
	if err := os.WriteFile(settingsFile, []byte(`{"telegram_fix":false}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if loadSettings().TelegramFix {
		t.Fatal("explicit telegram_fix=false must be respected")
	}
}

func TestSettingsRequestTelegramFixField(t *testing.T) {
	var req settingsRequest
	if err := json.Unmarshal([]byte(`{"autostart_windows":true}`), &req); err != nil {
		t.Fatal(err)
	}
	if req.TelegramFix != nil {
		t.Fatalf("missing field must decode as nil, got %v", *req.TelegramFix)
	}
	req = settingsRequest{}
	if err := json.Unmarshal([]byte(`{"telegram_fix":false}`), &req); err != nil {
		t.Fatal(err)
	}
	if req.TelegramFix == nil || *req.TelegramFix {
		t.Fatalf("telegram_fix=false not decoded: %+v", req.TelegramFix)
	}
}

func TestIntegrityReport(t *testing.T) {
	root := setupTempEngine(t)
	_ = root
	// Ничего не создаём, кроме каталогов: обязательные файлы отсутствуют.
	report := buildIntegrityReport()
	if report.Healthy {
		t.Fatal("expected unhealthy report on empty engine")
	}
	byID := map[string]integrityItem{}
	for _, item := range report.Items {
		byID[item.ID] = item
	}
	if byID["winws2"].OK {
		t.Fatal("winws2 should be missing")
	}
	if !byID["settings"].Fixable {
		t.Fatal("settings should be fixable")
	}

	// Создаём минимальный комплект файлов.
	for _, name := range []string{"winws2.exe", "WinDivert.dll", "WinDivert64.sys", "cygwin1.dll"} {
		if err := os.WriteFile(filepath.Join(binDir, name), []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for _, name := range []string{
		"obhodfot-lib.lua", "obhodfot-blobs.lua", "obhodfot-antidpi.lua",
		"obhodfot-wssize-compensate.lua", "obhodfot-wssize-retry.lua",
	} {
		if err := os.WriteFile(filepath.Join(luaDir, name), []byte("--"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for _, name := range []string{
		"list-general.txt", "list-google.txt", "list-ai.txt",
		"list-exclude.txt", "ipset-all.txt", "ipset-exclude.txt",
	} {
		if err := os.WriteFile(filepath.Join(listsDir, name), []byte("example.com\n"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if err := writeFileAtomic(filepath.Join(profilesDir, systemProfile), []byte("@echo off\r\n")); err != nil {
		t.Fatal(err)
	}
	if err := writeFileAtomic(settingsFile, []byte(`{"dns_provider":"cloudflare"}`)); err != nil {
		t.Fatal(err)
	}
	report = buildIntegrityReport()
	byID = map[string]integrityItem{}
	for _, item := range report.Items {
		byID[item.ID] = item
	}
	for _, id := range []string{"engine", "winws2", "windivert_dll", "windivert_sys", "cygwin1", "lua", "lists", "profiles_dir", "maintroll", "settings"} {
		if !byID[id].OK {
			t.Errorf("expected %s to be OK, got %+v", id, byID[id])
		}
	}
	if strings.TrimSpace(coreVersion) != "1.8.0" {
		t.Fatalf("coreVersion = %q, want 1.8.0", coreVersion)
	}
}

func TestAutotestTargetsYouTubeDiscordTelegram(t *testing.T) {
	if len(autotestTargets) != 3 {
		t.Fatalf("autotestTargets = %d, want 3", len(autotestTargets))
	}
	want := []string{"youtube", "discord", "telegram"}
	seen := map[string]bool{}
	for index, target := range autotestTargets {
		if target.Service != want[index] {
			t.Fatalf("target[%d].Service = %q, want %q", index, target.Service, want[index])
		}
		if target.URL == "" || target.Name == "" {
			t.Fatalf("target[%d] incomplete: %+v", index, target)
		}
		seen[target.Service] = true
	}
	for _, service := range want {
		if !seen[service] {
			t.Fatalf("missing autotest service %q", service)
		}
	}
}

func TestDefaultCheckURLsUseOnlyCoreServiceEndpoints(t *testing.T) {
	counts := map[string]int{}
	for _, raw := range defaultCheckURLs {
		switch {
		case strings.Contains(raw, "youtube.com"):
			counts["youtube"]++
		case strings.Contains(raw, "discord.com"):
			counts["discord"]++
		case strings.Contains(raw, "telegram.org"):
			counts["telegram"]++
		default:
			t.Fatalf("unexpected default service check URL: %s", raw)
		}
	}
	for _, service := range []string{"youtube", "discord", "telegram"} {
		if counts[service] < 1 || counts[service] > 2 {
			t.Fatalf("service %s has %d check URLs, want 1-2", service, counts[service])
		}
	}
}

func TestBetterAutotestResultRequiresAllServicesAndWorstLatency(t *testing.T) {
	full := func(profile string, latency int) autotestResult {
		return autotestResult{Profile: profile, Passed: 3, Total: 3, LatencyMs: latency}
	}
	partial := autotestResult{Profile: "partial.bat", Passed: 2, Total: 3, LatencyMs: 10}
	if !autotestAllServicesOK(full("a.bat", 100)) {
		t.Fatal("3/3 profile must be suitable")
	}
	if autotestAllServicesOK(partial) {
		t.Fatal("2/3 profile must not be suitable")
	}
	if betterAutotestResult(partial, full("a.bat", 900)) {
		t.Fatal("profile with a broken service must not beat a working profile")
	}
	if !betterAutotestResult(full("a.bat", 200), full("b.bat", 300)) {
		t.Fatal("lower worst latency must win")
	}
	if betterAutotestResult(full("b.bat", 300), full("a.bat", 200)) {
		t.Fatal("higher worst latency must lose")
	}
}

func TestAutotestCacheRoundTrip(t *testing.T) {
	setupTempEngine(t)
	state := autotestState{
		TotalProfiles: 2,
		Best:          "good.bat",
		BestLatency:   120,
		Message:       "Лучший: good.bat",
		FinishedAt:    "2026-12-24T12:00:00Z",
		Results: []autotestResult{
			{Profile: "good.bat", Passed: 3, Total: 3, LatencyMs: 120},
			{Profile: "bad.bat", Passed: 1, Total: 3, LatencyMs: 400},
		},
	}
	saveAutotestCache(state)
	autoMu.Lock()
	autoState = emptyAutotestState()
	autoMu.Unlock()
	loadAutotestCache()
	loaded := snapshotAutotest()
	if !loaded.Cached {
		t.Fatal("loaded cache must be marked cached")
	}
	if loaded.Running {
		t.Fatal("loaded cache must not be running")
	}
	if loaded.Best != "good.bat" || loaded.BestLatency != 120 || len(loaded.Results) != 2 {
		t.Fatalf("unexpected loaded cache: %+v", loaded)
	}
	if loaded.Applied {
		t.Fatal("cached result must not claim to be applied")
	}
}

func TestAutotestCacheIgnoredForDifferentNetwork(t *testing.T) {
	setupTempEngine(t)
	payload := autotestCachePayload{
		autotestState: autotestState{
			Best:        "good.bat",
			BestLatency: 120,
			Results:     []autotestResult{{Profile: "good.bat", Passed: 3, Total: 3, LatencyMs: 120}},
		},
		NetworkSignature: "another-network",
	}
	raw, err := json.Marshal(payload)
	if err != nil {
		t.Fatal(err)
	}
	if err := writeFileAtomic(autotestCacheFile, raw); err != nil {
		t.Fatal(err)
	}
	loadAutotestCache()
	if got := snapshotAutotest(); got.Best != "" || len(got.Results) != 0 {
		t.Fatalf("stale network cache must be ignored, got %+v", got)
	}
}

func TestAutoApplyAutotestDefaultDisabled(t *testing.T) {
	setupTempEngine(t)
	if defaultSettings().AutoApplyAutotest {
		t.Fatal("auto_apply_autotest must be disabled by default")
	}
	if err := os.WriteFile(settingsFile, []byte(`{"dns_provider":"cloudflare"}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if loadSettings().AutoApplyAutotest {
		t.Fatal("old settings without auto_apply_autotest must keep it disabled")
	}
	if err := os.WriteFile(settingsFile, []byte(`{"auto_apply_autotest":true}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if !loadSettings().AutoApplyAutotest {
		t.Fatal("explicit auto_apply_autotest=true must be respected")
	}
	var req settingsRequest
	if err := json.Unmarshal([]byte(`{"auto_apply_autotest":true}`), &req); err != nil {
		t.Fatal(err)
	}
	if req.AutoApplyAutotest == nil || !*req.AutoApplyAutotest {
		t.Fatalf("auto_apply_autotest=true not decoded: %+v", req.AutoApplyAutotest)
	}
}
