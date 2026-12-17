//go:build windows

package main

import (
	"archive/zip"
	"bytes"
	_ "embed"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

// payload.zip собирается скриптом build_installer.bat из релизной сборки
// Flutter-установщика. Внутри — obhodfot_setup.exe, flutter_windows.dll и data/.
//
//go:embed payload.zip
var payload []byte

const (
	appExeName = "obhodfot_setup.exe"
	tempPrefix = "obhodfot_setup_"
)

var (
	user32                       = syscall.NewLazyDLL("user32.dll")
	procMessageBoxW              = user32.NewProc("MessageBoxW")
	kernel32                     = syscall.NewLazyDLL("kernel32.dll")
	procGetUserDefaultUILanguage = kernel32.NewProc("GetUserDefaultUILanguage")
)

// isRussianUI определяет язык интерфейса Windows. Установщик сам по себе
// всегда стартует на английском, но системные ошибки лаунчера показываем
// на языке системы.
func isRussianUI() bool {
	lang, _, _ := procGetUserDefaultUILanguage.Call()
	// LANG_RUSSIAN = 0x19; младшие 10 бит — primary language id.
	return uint32(lang)&0x3ff == 0x19
}

func msg(ru, en string) string {
	if isRussianUI() {
		return ru
	}
	return en
}

func messageBox(text, title string, flags uintptr) {
	t, _ := syscall.UTF16PtrFromString(text)
	c, _ := syscall.UTF16PtrFromString(title)
	procMessageBoxW.Call(0,
		uintptr(unsafe.Pointer(t)),
		uintptr(unsafe.Pointer(c)),
		flags,
	)
}

func main() {
	keepTemp := false
	for _, arg := range os.Args[1:] {
		if arg == "--keep-temp" {
			keepTemp = true
		}
	}

	dest, err := os.MkdirTemp("", tempPrefix)
	if err != nil {
		messageBox(
			msg("Не удалось создать временную папку: ", "Could not create a temporary folder: ")+err.Error(),
			"obhodfot setup",
			0x10,
		)
		return
	}

	if err := extractZip(payload, dest); err != nil {
		messageBox(
			msg("Не удалось распаковать установщик: ", "Could not extract the installer: ")+err.Error(),
			"obhodfot setup",
			0x10,
		)
		if !keepTemp {
			_ = os.RemoveAll(dest)
		}
		return
	}

	exe := filepath.Join(dest, appExeName)
	if _, err := os.Stat(exe); err != nil {
		messageBox(
			msg("В пакете установщика нет ", "The installer package does not contain ")+appExeName,
			"obhodfot setup",
			0x10,
		)
		if !keepTemp {
			_ = os.RemoveAll(dest)
		}
		return
	}

	cmd := exec.Command(exe, os.Args[1:]...)
	cmd.Dir = dest
	if err := cmd.Start(); err != nil {
		messageBox(
			msg("Не удалось запустить установщик: ", "Could not start the installer: ")+err.Error(),
			"obhodfot setup",
			0x10,
		)
		if !keepTemp {
			_ = os.RemoveAll(dest)
		}
		return
	}

	_ = cmd.Wait()

	if !keepTemp {
		removeWithRetries(dest)
	}
}

func extractZip(data []byte, dest string) error {
	reader, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		return err
	}

	for _, file := range reader.File {
		name := filepath.Clean(file.Name)
		if name == "." || filepath.IsAbs(name) || strings.HasPrefix(name, ".."+string(os.PathSeparator)) || name == ".." {
			continue
		}
		target := filepath.Join(dest, name)
		rel, err := filepath.Rel(dest, target)
		if err != nil || rel == ".." || strings.HasPrefix(rel, ".."+string(os.PathSeparator)) {
			continue
		}

		if file.FileInfo().IsDir() {
			if err := os.MkdirAll(target, 0o755); err != nil {
				return err
			}
			continue
		}

		if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
			return err
		}
		src, err := file.Open()
		if err != nil {
			return err
		}
		dst, err := os.OpenFile(target, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o755)
		if err != nil {
			_ = src.Close()
			return err
		}
		_, copyErr := io.Copy(dst, src)
		closeErr := dst.Close()
		_ = src.Close()
		if copyErr != nil {
			return copyErr
		}
		if closeErr != nil {
			return closeErr
		}
	}
	return nil
}

func removeWithRetries(dest string) {
	// Файлы Flutter-приложения могут освобождаться не мгновенно после выхода.
	for i := 0; i < 16; i++ {
		if err := os.RemoveAll(dest); err == nil {
			if _, statErr := os.Stat(dest); os.IsNotExist(statErr) {
				return
			}
		}
		time.Sleep(250 * time.Millisecond)
	}
}
