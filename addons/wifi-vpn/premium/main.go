// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"
)

const db = "/etc/gamehub-amz"
const run = "/var/run/gamehub-amz"
const store = db + "/account.json"
const health = run + "/health.json"
const normalizer = "/usr/libexec/gamehub-amz.uc"

type State struct {
	Acc                           Account
	List                          []Location
	SSID, Active, Backup, Network string
	Synced, Applied               int64
}
type Request struct{ Op, SSID, Country, Key string }
type Health struct {
	Detail               string
	Result               string
	Ping                 string
	Probed, Retry, Block int64
	Miss                 int
	RenewAfter           int64
}

func now() int64           { return time.Now().Unix() }
func file(p string) []byte { v, _ := os.ReadFile(p); return v }
func hashNetwork() string {
	data := file("/etc/config/network")
	if len(data) == 0 {
		return ""
	}
	return fmt.Sprintf("%x", sha256.Sum256(data))
}
func put(path string, b []byte) error {
	f, e := os.CreateTemp(filepath.Dir(path), ".tmp-*")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	_, e = f.Write(b)
	if e == nil {
		e = f.Sync()
	}
	ce := f.Close()
	if e != nil || ce != nil {
		return errors.New("write")
	}
	return os.Rename(f.Name(), path)
}
func readState() (s State, h Health) {
	if json.Unmarshal(file(store), &s) != nil {
		s = State{}
	}
	if json.Unmarshal(file(health), &h) != nil {
		h = Health{}
	}
	return
}
func command(d int, data string, path string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), time.Duration(d)*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, path, args...)
	cmd.Stdin = strings.NewReader(data)
	b, e := cmd.Output()
	return strings.TrimSpace(string(b)), e
}
func handshake() int64 {
	s, e := command(3, "", "awg", "show", "pzawg", "latest-handshakes")
	p := strings.Fields(s)
	if e != nil || len(p) != 2 {
		return 0
	}
	n, _ := strconv.ParseInt(p[1], 10, 64)
	return n
}
func connected(n int64) bool { return n > 0 && n <= now()+5 && now()-n < 195 }

var timePattern = regexp.MustCompile(`time[=<]([0-9]+([.][0-9]+)?)`)

func probe(h *Health) bool {
	h.Ping = ""
	h.Probed = now()
	p, _ := command(5, "", "ping", "-I", "pzawg", "-c", "2", "-W", "1", "1.1.1.1")
	m := timePattern.FindStringSubmatch(p)
	if len(m) > 1 {
		h.Ping = m[1]
	}
	return h.Ping != "" || connected(handshake())
}
func attach(prev State, r Request, send exchange) (State, error) {
	a, e := parseKey(r.Key)
	if e != nil {
		return prev, e
	}
	if a.Token == prev.Acc.Token && prev.Acc.Private != "" {
		a.Device = prev.Acc.Device
		a.Private = prev.Acc.Private
		a.Public = prev.Acc.Public
	} else {
		a.Device = uuid()
		a.Private, e = command(4, "", "awg", "genkey")
		if e != nil {
			return prev, errors.New("driver")
		}
		a.Public, e = command(4, a.Private+"\n", "awg", "pubkey")
		if e != nil {
			return prev, errors.New("driver")
		}
	}
	for _, key := range []string{a.Private, a.Public} {
		b, e := base64.StdEncoding.DecodeString(key)
		if e != nil || len(b) != 32 {
			return prev, errors.New("driver")
		}
	}
	list, e := a.locations(send)
	if e != nil {
		return prev, e
	}
	if a.Token != prev.Acc.Token || prev.SSID != r.SSID {
		prev = State{}
	}
	prev.Acc = a
	prev.List = list
	prev.SSID = r.SSID
	prev.Synced = now()
	return prev, nil
}
func (s State) find(code string) Location {
	for _, l := range s.List {
		if l.Code == code {
			return l
		}
	}
	return Location{}
}
func (s State) managed() bool { return s.Active != "" && s.Network != "" && s.Network == hashNetwork() }
func (s *State) apply(code string, send exchange, renew bool) error {
	before := hashNetwork()
	if before == "" {
		return errors.New("write")
	}
	loc := s.find(code)
	if loc.Proto == "" {
		return errors.New("country")
	}
	raw, e := s.Acc.getProfile(loc, send)
	if e != nil {
		return e
	}
	normalized, e := command(6, string(enc(obj{"ssid": s.SSID, "config": raw})), "ucode", normalizer)
	if e != nil || len(normalized) == 0 {
		return errProfile
	}
	// The shell helper takes a lock and rechecks the exact network revision.
	// Its EXIT handler restores the prior file if the trial doesn't authenticate.
	mode := "trial"
	if renew && connected(handshake()) {
		mode = "renew"
	}
	cmd := exec.Command("/usr/libexec/gamehub-wifi", mode, before)
	cmd.Stdin = strings.NewReader(normalized + "\n")
	out, e := cmd.Output()
	if e != nil {
		if bytes.Contains(out, []byte("RESTORE-ERROR")) {
			return errors.New("restore")
		}
		if bytes.Contains(out, []byte("TRIAL-RESTORED")) {
			return errors.New("reverted")
		}
		return errors.New("activate")
	}
	if !bytes.Contains(out, []byte("TRIAL-OK")) {
		return errors.New("activate")
	}
	if s.Backup == code {
		s.Backup = s.Active
	}
	s.Active = code
	s.Network = hashNetwork()
	s.Applied = now()
	return nil
}
func (s *State) tick(h *Health, send exchange) error {
	if s.Acc.Token == "" || now() < h.Block {
		return nil
	}
	if s.managed() && s.Backup != "" {
		if probe(h) {
			h.Miss = 0
		} else {
			h.Miss++
		}
		if h.Miss > 0 {
			if h.Miss < 2 || now() < h.Retry {
				return nil
			}
			h.Retry = now() + 1800
			if e := s.apply(s.Backup, send, false); e != nil {
				return e
			}
			h.Result = "failover"
			h.Miss = 0
			probe(h)
			return nil
		}
	}
	if now()-s.Synced >= 7*86400 {
		list, e := s.Acc.locations(send)
		if e != nil {
			return e
		}
		s.List = list
		s.Synced = now()
		h.Result = "synced"
	}
	if s.managed() && now()-s.Applied >= 7*86400 && now() >= h.RenewAfter {
		h.RenewAfter = now() + 21600
		if e := s.apply(s.Active, send, true); e != nil {
			return e
		}
		h.Result = "renewed"
		probe(h)
	}
	return nil
}
func perform(s *State, h *Health, r Request, send exchange) error {
	if r.Op == "tick" && s.Acc.Token == "" {
		return nil
	}
	if r.Op == "forget" {
		if e := os.Remove(store); e != nil && !os.IsNotExist(e) {
			return errors.New("write")
		}
		*s = State{}
		*h = Health{Result: "forgotten"}
		return nil
	}
	if r.Op == "tick" {
		r.SSID = s.SSID
	}
	if r.SSID == "" || len(r.SSID) > 32 {
		return errors.New("scope")
	}
	scope, e := command(5, "", "ucode", normalizer, "scope")
	if e != nil || object(scope)["ssid"] != r.SSID {
		return errors.New("scope")
	}
	if r.Op == "link" {
		*s, e = attach(*s, r, send)
		if e != nil {
			return e
		}
		*h = Health{Result: "linked"}
		return nil
	}
	if r.Op == "ping" {
		if probe(h) {
			h.Result = "probe"
		} else {
			h.Result = "offline"
		}
		return nil
	}
	if s.Acc.Token == "" || r.SSID != s.SSID {
		return errKey
	}
	switch r.Op {
	case "tick":
		return s.tick(h, send)
	case "sync":
		list, e := s.Acc.locations(send)
		if e != nil {
			return e
		}
		s.List = list
		s.Synced = now()
		h.Result = "synced"
	case "select":
		if e := s.apply(r.Country, send, false); e != nil {
			return e
		}
		*h = Health{Result: "selected"}
		probe(h)
	case "backup":
		if r.Country != "" && (!s.managed() || r.Country == s.Active || s.find(r.Country).Proto == "") {
			return errors.New("country")
		}
		s.Backup = r.Country
		h.Result = "settings"
		h.Miss = 0
		h.Retry = 0
	default:
		return errors.New("invalid")
	}
	return nil
}
func busy() bool {
	f, err := os.OpenFile(run+"/lock", os.O_RDWR|os.O_CREATE, 0600)
	if err != nil {
		return true
	}
	defer f.Close()
	return syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB) != nil
}
func status() {
	s, h := readState()
	hs := handshake()
	auto := s.Backup
	active := s.Active
	if !s.managed() {
		auto = ""
		active = ""
	}
	result := obj{"linked": s.Acc.Token != "", "list": s.List, "active": active, "backup": auto,
		"synced": s.Synced, "busy": busy(), "result": h.Result, "ping": h.Ping, "probed": h.Probed,
		"detail": h.Detail, "connected": connected(hs), "handshake": hs}
	fmt.Println(string(enc(result)))
}
func work(r Request) int {
	s, h := readState()
	old := enc(s)
	before := enc(h)
	e := perform(&s, &h, r, post)
	if r.Op != "tick" || len(gateway.steps) > 0 || e != nil {
		h.Detail = gateway.detail()
	}
	if e != nil {
		h.Result = e.Error()
		if r.Op == "tick" && h.RenewAfter <= now() {
			h.Block = now() + 1800
		}
		if h.Result == "limited" {
			h.Block = now() + 21600
		}
	}
	if r.Op != "forget" && !bytes.Equal(old, enc(s)) {
		if put(store, enc(s)) != nil {
			h.Result = "write"
			e = errors.New("write")
		}
	}
	if !bytes.Equal(before, enc(h)) {
		if put(health, enc(h)) != nil {
			return 1
		}
	}
	if e != nil {
		return 1
	}
	return 0
}
func main() { os.Exit(entry()) }
func entry() int {
	syscall.Umask(0077)
	os.Setenv("PATH", "/usr/sbin:/usr/bin:/sbin:/bin")
	os.Setenv("LC_ALL", "C")
	if len(os.Args) != 2 {
		return 1
	}
	if os.Args[1] == "check" {
		return gateway.check()
	}
	if os.Args[1] == "version" {
		fmt.Println("gh-amz-1")
		return 0
	}
	if os.Args[1] == "tick" {
		if _, e := os.Stat("/var/run/gamehub-install.lock"); e == nil {
			return 0
		}
		if _, e := os.Stat(store); e != nil {
			return 0
		}
	}
	for _, d := range []string{db, run} {
		if os.MkdirAll(d, 0700) != nil {
			return 1
		}
		if st, e := os.Lstat(d); e != nil || !st.IsDir() || st.Mode().Perm()&0077 != 0 {
			return 1
		}
	}
	op := os.Args[1]
	if op == "status" {
		status()
		return 0
	}
	var r Request
	if op == "tick" {
		r.Op = op
	} else if op == "submit" || op == "worker" {
		input, e := io.ReadAll(io.LimitReader(os.Stdin, 18000))
		if e != nil || len(input) >= 18000 || json.Unmarshal(input, &r) != nil {
			return 1
		}
	} else if op == "link" {
		k, e := io.ReadAll(io.LimitReader(os.Stdin, 16385))
		if e != nil || len(k) > 16384 {
			return 1
		}
		scope, _ := command(5, "", "ucode", normalizer, "scope")
		r = Request{Op: "link", SSID: field(object(scope), "ssid"), Key: strings.TrimSpace(string(k))}
	} else {
		return 1
	}
	if op == "worker" {
		return work(r)
	}
	f, e := os.OpenFile(run+"/lock", os.O_CREATE|os.O_RDWR, 0600)
	if e != nil {
		return 1
	}
	defer f.Close()
	if syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB) != nil {
		return 2
	}
	if op == "submit" {
		exe, e := os.Executable()
		if e != nil {
			return 1
		}
		// Pass data on a private anonymous pipe. Only a fixed verb appears in argv.
		cmd := exec.Command(exe, "worker")
		cmd.ExtraFiles = []*os.File{f}
		cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
		in, e := cmd.StdinPipe()
		if e != nil {
			return 1
		}
		if cmd.Start() != nil {
			return 1
		}
		_, e = in.Write(enc(r))
		in.Close()
		cmd.Process.Release()
		if e != nil {
			return 1
		}
		return 0
	}
	code := work(r)
	if op == "link" {
		_, h := readState()
		if h.Detail != "" {
			fmt.Println("Gateway:", h.Detail)
		}
		fmt.Println("Premium:", h.Result)
	}
	return code
}
