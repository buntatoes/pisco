// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Filesystem, advisory file locking, wildcard matching, and Linux ext4/f2fs
// casefold utilities for the Pisco launcher and companion tools.

package fsutil

import (
	"errors"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"unsafe"
)

// FileLock wraps a POSIX advisory flock lockfile.
type FileLock struct {
	Path string
	file *os.File
}

// NewFileLock creates a FileLock handle for lockPath.
func NewFileLock(lockPath string) *FileLock {
	return &FileLock{Path: lockPath}
}

// Acquire opens (creating parent directories if needed) and exclusively locks the lockfile.
func (l *FileLock) Acquire() error {
	if err := os.MkdirAll(filepath.Dir(l.Path), 0o755); err != nil {
		return err
	}
	f, err := os.OpenFile(l.Path, os.O_CREATE|os.O_RDWR, 0o666)
	if err != nil {
		return err
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		_ = f.Close()
		return err
	}
	l.file = f
	return nil
}

// Release unlocks and closes the lockfile.
func (l *FileLock) Release() {
	if l.file == nil {
		return
	}
	_ = syscall.Flock(int(l.file.Fd()), syscall.LOCK_UN)
	_ = l.file.Close()
	l.file = nil
}

// FileExists reports whether path exists. When followSymlinks is false, Lstat is used.
func FileExists(path string, followSymlinks bool) bool {
	if followSymlinks {
		_, err := os.Stat(path)
		return err == nil
	}
	_, err := os.Lstat(path)
	return err == nil
}

// IsDir reports whether path exists and resolves to a directory.
func IsDir(path string) bool {
	st, err := os.Stat(path)
	return err == nil && st.IsDir()
}

// IsRegularFile reports whether path exists and resolves to a regular file.
func IsRegularFile(path string) bool {
	st, err := os.Stat(path)
	return err == nil && st.Mode().IsRegular()
}

// IsSymlink reports whether path is a symbolic link.
func IsSymlink(path string) bool {
	st, err := os.Lstat(path)
	return err == nil && (st.Mode()&os.ModeSymlink) != 0
}

// IsWritable reports whether the current process has write access to path.
func IsWritable(path string) bool {
	return syscall.Access(path, 0x2) == nil // W_OK
}

// SameFile reports whether two paths resolve to the same underlying inode.
func SameFile(a, b string) bool {
	sa, err := os.Stat(a)
	if err != nil {
		return false
	}
	sb, err := os.Stat(b)
	if err != nil {
		return false
	}
	return os.SameFile(sa, sb)
}

// CopyFile copies a regular file from src to dst, creating parent directories.
func CopyFile(src, dst string) error {
	if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
		return err
	}
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()

	st, err := in.Stat()
	if err != nil {
		return err
	}
	mode := st.Mode().Perm()
	if mode == 0 {
		mode = 0o644
	}
	out, err := os.OpenFile(dst, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, mode)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		_ = out.Close()
		return err
	}
	return out.Close()
}

// AppendFile appends data to path, creating parent directories if necessary.
func AppendFile(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return err
	}
	_, err = f.Write(data)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	return closeErr
}

// GetMtimeSec returns the file modification time in whole seconds (0 if absent).
func GetMtimeSec(path string) int64 {
	st, err := os.Stat(path)
	if err != nil {
		return 0
	}
	return st.ModTime().Unix()
}

// GetMtimeStr returns the modification time formatted as a decimal string ("0" if absent).
func GetMtimeStr(path string) string {
	return strconv.FormatInt(GetMtimeSec(path), 10)
}

// SyncFS flushes pending filesystem buffers to disk.
func SyncFS() {
	syscall.Sync()
}

// SetDirCasefoldBit attempts to enable FS_CASEFOLD_FL on an empty ext4/f2fs directory.
// Failures (e.g. unsupported filesystems or non-empty directories) are silently ignored.
func SetDirCasefoldBit(dirPath string) {
	const (
		fsIOCGetFlags = 0x80086601
		fsIOCSetFlags = 0x40086602
		fsCasefoldFL  = 0x40000000
	)
	f, err := os.Open(dirPath)
	if err != nil {
		return
	}
	defer f.Close()

	var flags uint64
	_, _, errno := syscall.Syscall(syscall.SYS_IOCTL, f.Fd(), fsIOCGetFlags, uintptr(unsafe.Pointer(&flags)))
	if errno != 0 {
		return
	}
	flags |= fsCasefoldFL
	_, _, _ = syscall.Syscall(syscall.SYS_IOCTL, f.Fd(), fsIOCSetFlags, uintptr(unsafe.Pointer(&flags)))
}

// DirSync recursively mirrors regular files from src into dst, removing stale
// files in dst that no longer exist in src.
func DirSync(dst, src string) error {
	if !IsDir(src) {
		return nil
	}
	if err := os.MkdirAll(dst, 0o755); err != nil {
		return err
	}

	srcEntries, err := os.ReadDir(src)
	if err != nil {
		return err
	}
	srcSet := make(map[string]struct{}, len(srcEntries))
	for _, ent := range srcEntries {
		name := ent.Name()
		srcSet[name] = struct{}{}
		s := filepath.Join(src, name)
		d := filepath.Join(dst, name)
		if ent.IsDir() {
			_ = DirSync(d, s)
			continue
		}
		needCopy := true
		if stSrc, err1 := os.Stat(s); err1 == nil {
			if stDst, err2 := os.Stat(d); err2 == nil {
				if stSrc.Size() == stDst.Size() && stSrc.ModTime().Equal(stDst.ModTime()) {
					needCopy = false
				}
			}
		}
		if needCopy {
			_ = CopyFile(s, d)
		}
	}

	if dstEntries, err := os.ReadDir(dst); err == nil {
		for _, ent := range dstEntries {
			if _, ok := srcSet[ent.Name()]; !ok {
				_ = os.RemoveAll(filepath.Join(dst, ent.Name()))
			}
		}
	}
	return nil
}

// Fnmatch performs case-insensitive POSIX glob matching supporting '*' and '?'.
func Fnmatch(name, pattern string) bool {
	return fnmatchRec(strings.ToLower(name), strings.ToLower(pattern))
}

func fnmatchRec(s, p string) bool {
	si, pi := 0, 0
	starIdx, matchIdx := -1, 0
	for si < len(s) {
		if pi < len(p) && (p[pi] == '?' || p[pi] == s[si]) {
			si++
			pi++
		} else if pi < len(p) && p[pi] == '*' {
			starIdx = pi
			matchIdx = si
			pi++
		} else if starIdx != -1 {
			pi = starIdx + 1
			matchIdx++
			si = matchIdx
		} else {
			return false
		}
	}
	for pi < len(p) && p[pi] == '*' {
		pi++
	}
	return pi == len(p)
}

// ReadFilePrefix reads at most len(buf) bytes from the beginning of path.
func ReadFilePrefix(path string, buf []byte) (int, error) {
	f, err := os.Open(path)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	n, err := io.ReadFull(f, buf)
	if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
		return n, nil
	}
	return n, err
}

// RelativePath returns path relative to base, normalized with forward slashes.
func RelativePath(path, base string) (string, error) {
	rel, err := filepath.Rel(base, path)
	if err != nil {
		return "", err
	}
	return filepath.ToSlash(rel), nil
}
