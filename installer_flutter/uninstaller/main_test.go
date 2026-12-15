//go:build windows

package main

import (
	"os"
	"path/filepath"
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
