//go:build windows

package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestParseArgs(t *testing.T) {
	opts := parseArgs([]string{
		"--from-temp",
		"--silent",
		"--no-system",
		"--dir",
		`C:\Program Files\obhodfot`,
	})
	if !opts.fromTemp || !opts.silent || !opts.noSystem {
		t.Fatalf("flags not parsed: %+v", opts)
	}
	if opts.dir != `C:\Program Files\obhodfot` {
		t.Fatalf("dir = %q", opts.dir)
	}

	opts = parseArgs([]string{`--dir=D:\Apps\obhodfot`})
	if opts.dir != `D:\Apps\obhodfot` {
		t.Fatalf("dir with equals = %q", opts.dir)
	}
}

func TestValidateInstallDir(t *testing.T) {
	dir := t.TempDir()
	if err := validateInstallDir(dir); err == nil {
		t.Fatal("empty dir must not be a valid install dir")
	}

	if err := os.WriteFile(filepath.Join(dir, "obhodfot.exe"), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := validateInstallDir(dir); err != nil {
		t.Fatalf("valid dir rejected: %v", err)
	}

	markerDir := t.TempDir()
	if err := os.WriteFile(filepath.Join(markerDir, installMarker), []byte("obhodfot\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := validateInstallDir(markerDir); err != nil {
		t.Fatalf("dir with marker rejected: %v", err)
	}
}

func TestValidateInstallDirRejectsRoot(t *testing.T) {
	root := filepath.VolumeName(os.Getenv("SystemRoot")) + `\`
	if err := validateInstallDir(root); err == nil {
		t.Fatal("drive root must be rejected")
	}
}

func TestParseDNSBackup(t *testing.T) {
	raw := `[
		{"name":" Ethernet ","static":false,"ipv4":["10.0.0.1"],"ipv6":[]},
		{"name":"Wi-Fi","static":true,"ipv4":["192.168.1.1","not-an-ip","192.168.1.1"],"ipv6":["fe80::1"]},
		{"name":"","static":true,"ipv4":["1.1.1.1"]},
		{"name":"Bad","static":true,"ipv4":["bad"]}
	]`
	entries, err := parseDNSBackup([]byte(raw))
	if err != nil {
		t.Fatalf("parseDNSBackup: %v", err)
	}
	if len(entries) != 2 {
		t.Fatalf("expected 2 valid entries, got %d: %+v", len(entries), entries)
	}
	if entries[0].Name != "Ethernet" || entries[1].Name != "Wi-Fi" {
		t.Fatalf("names not trimmed/validated: %+v", entries)
	}
	if len(entries[1].IPv4) != 1 || entries[1].IPv4[0] != "192.168.1.1" {
		t.Fatalf("ipv4 not cleaned: %+v", entries[1].IPv4)
	}

	if _, err := parseDNSBackup([]byte("not json")); err == nil {
		t.Fatal("expected error for invalid json")
	}
}

func TestApplyDNSBackup(t *testing.T) {
	var calls [][]string
	run := func(args ...string) (string, error) {
		calls = append(calls, append([]string{}, args...))
		return "", nil
	}
	entries := []dnsBackupEntry{
		{Name: "Ethernet", Static: false},
		{Name: "Wi-Fi", Static: true, IPv4: []string{"192.168.1.1", "8.8.8.8"}, IPv6: []string{"2001:4860:4860::8888"}},
	}
	restored := applyDNSBackup(entries, run)
	if len(restored) != 2 || restored[0] != "Ethernet" || restored[1] != "Wi-Fi" {
		t.Fatalf("restored = %v", restored)
	}
	foundDHCP := false
	foundStatic := false
	foundAdd := false
	for _, call := range calls {
		joined := strings.Join(call, " ")
		if strings.Contains(joined, "name=Ethernet source=dhcp") {
			foundDHCP = true
		}
		if strings.Contains(joined, "set dnsservers name=Wi-Fi source=static address=192.168.1.1") {
			foundStatic = true
		}
		if strings.Contains(joined, "add dnsservers name=Wi-Fi address=8.8.8.8 index=2") {
			foundAdd = true
		}
	}
	if !foundDHCP || !foundStatic || !foundAdd {
		t.Fatalf("missing netsh calls: %v", calls)
	}
}

func TestApplyDNSBackupSkipsFailed(t *testing.T) {
	run := func(args ...string) (string, error) {
		return "", os.ErrPermission
	}
	restored := applyDNSBackup([]dnsBackupEntry{{Name: "Ethernet"}}, run)
	if len(restored) != 0 {
		t.Fatalf("expected no restored interfaces, got %v", restored)
	}
}

func TestCustomDNSServersFromSettings(t *testing.T) {
	path := filepath.Join(t.TempDir(), "settings.json")
	raw := `{"dns_custom_primary":"10.0.0.2","dns_custom_secondary":"bad"}`
	if err := os.WriteFile(path, []byte(raw), 0o644); err != nil {
		t.Fatal(err)
	}
	servers := customDNSServersFromSettings(path)
	if len(servers) != 1 || servers[0] != "10.0.0.2" {
		t.Fatalf("servers = %v", servers)
	}
	if got := customDNSServersFromSettings(filepath.Join(t.TempDir(), "missing.json")); len(got) != 0 {
		t.Fatalf("missing settings should yield nothing, got %v", got)
	}
}

func TestRestoreDNS(t *testing.T) {
	cache := t.TempDir()
	t.Setenv("LOCALAPPDATA", cache)
	dir := filepath.Join(cache, appName)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	backup := filepath.Join(dir, dnsBackupName)
	raw := `[{"name":"Ethernet","static":false,"ipv4":["10.0.0.1"]}]`
	if err := os.WriteFile(backup, []byte(raw), 0o644); err != nil {
		t.Fatal(err)
	}
	settingsPath := filepath.Join(t.TempDir(), "settings.json")
	if err := os.WriteFile(settingsPath, []byte(`{"dns_custom_primary":"203.0.113.5"}`), 0o644); err != nil {
		t.Fatal(err)
	}

	oldRunner := netshRunner
	defer func() { netshRunner = oldRunner }()
	var calls []string
	netshRunner = func(args ...string) (string, error) {
		calls = append(calls, strings.Join(args, " "))
		return "", nil
	}

	restored := restoreDNS(settingsPath)
	if len(restored) != 1 || restored[0] != "Ethernet" {
		t.Fatalf("restored = %v", restored)
	}
	if _, err := os.Stat(backup); !os.IsNotExist(err) {
		t.Fatalf("backup file must be removed, stat err = %v", err)
	}
	customRemoved := false
	cloudflareRemoved := false
	for _, call := range calls {
		if strings.Contains(call, "dns delete encryption server=203.0.113.5") {
			customRemoved = true
		}
		if strings.Contains(call, "dns delete encryption server=1.1.1.1") {
			cloudflareRemoved = true
		}
	}
	if !customRemoved || !cloudflareRemoved {
		t.Fatalf("DoH profiles not removed: %v", calls)
	}
}

func TestRemoveTelegramHostsBlock(t *testing.T) {
	path := filepath.Join(t.TempDir(), "hosts")
	original := "# user comment\r\n127.0.0.1 localhost\r\n10.0.0.5 myhost\r\n"
	block := hostsBlockBegin + "\r\n" +
		"# Managed by obhodfot 1.5. Do not edit this block manually.\r\n" +
		"149.154.167.220 telegram.org\r\n" +
		"149.154.167.220 web.telegram.org\r\n" +
		hostsBlockEnd + "\r\n"
	if err := os.WriteFile(path, []byte(original+block), 0o644); err != nil {
		t.Fatal(err)
	}

	changed, err := removeTelegramHostsBlock(path)
	if err != nil {
		t.Fatalf("removeTelegramHostsBlock: %v", err)
	}
	if !changed {
		t.Fatal("expected hosts file to change")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if string(data) != original {
		t.Fatalf("hosts after cleanup:\n%q\nwant:\n%q", string(data), original)
	}
	if strings.Contains(string(data), hostsBlockBegin) || strings.Contains(string(data), "149.154.167.220") {
		t.Fatalf("managed block still present:\n%s", string(data))
	}

	changed, err = removeTelegramHostsBlock(path)
	if err != nil || changed {
		t.Fatalf("second cleanup must be a no-op: changed=%v err=%v", changed, err)
	}
}

func TestRemoveTelegramHostsBlockMissingOrClean(t *testing.T) {
	path := filepath.Join(t.TempDir(), "hosts")
	changed, err := removeTelegramHostsBlock(path)
	if err != nil || changed {
		t.Fatalf("missing hosts: changed=%v err=%v", changed, err)
	}
	clean := "127.0.0.1 localhost\r\n"
	if err := os.WriteFile(path, []byte(clean), 0o644); err != nil {
		t.Fatal(err)
	}
	changed, err = removeTelegramHostsBlock(path)
	if err != nil || changed {
		t.Fatalf("clean hosts: changed=%v err=%v", changed, err)
	}
	data, _ := os.ReadFile(path)
	if string(data) != clean {
		t.Fatalf("clean hosts modified: %q", string(data))
	}
}

func TestRemoveTelegramHostsBlockWithoutEndMarker(t *testing.T) {
	path := filepath.Join(t.TempDir(), "hosts")
	original := "127.0.0.1 localhost\n"
	truncated := original + hostsBlockBegin + "\n149.154.167.220 telegram.org\n"
	if err := os.WriteFile(path, []byte(truncated), 0o644); err != nil {
		t.Fatal(err)
	}
	changed, err := removeTelegramHostsBlock(path)
	if err != nil || !changed {
		t.Fatalf("truncated block: changed=%v err=%v", changed, err)
	}
	data, _ := os.ReadFile(path)
	if string(data) != original {
		t.Fatalf("truncated block removal: %q, want %q", string(data), original)
	}
}

func TestDefaultHostsPath(t *testing.T) {
	t.Setenv("SystemRoot", `D:\Win`)
	want := filepath.Join(`D:\Win`, "System32", "drivers", "etc", "hosts")
	if got := defaultHostsPath(); got != want {
		t.Fatalf("defaultHostsPath = %q, want %q", got, want)
	}
}

func TestRemoveDirWithRetries(t *testing.T) {
	dir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dir, "data", "nested"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "obhodfot.exe"), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "data", "nested", "file.bin"), []byte("y"), 0o644); err != nil {
		t.Fatal(err)
	}

	if err := removeDirWithRetries(dir); err != nil {
		t.Fatalf("removeDirWithRetries: %v", err)
	}
	if _, err := os.Stat(dir); !os.IsNotExist(err) {
		t.Fatalf("dir still exists: %v", err)
	}
}
