// SPDX-License-Identifier: GPL-3.0-only
// Linux only. One permitted LAN client, SOCKS5 CONNECT, IPv4 over the router's VPN.
package main

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"net/netip"
	"os"
	"strconv"
	"strings"
	"syscall"
	"time"
)

const tunnel = "pzawg"
const lan = "br-lan"
const port = "17891"
const gw = "192.168.1.1"

var dns = "1.1.1.1"
var invalid = errors.New("invalid request")

func bind(dev string) func(string, string, syscall.RawConn) error {
	return func(_, _ string, conn syscall.RawConn) error {
		var inner error
		err := conn.Control(func(fd uintptr) {
			inner = syscall.SetsockoptString(int(fd), syscall.SOL_SOCKET, syscall.SO_BINDTODEVICE, dev)
		})
		if err != nil {
			return err
		}
		return inner
	}
}
func public(a netip.Addr) bool {
	if !a.Is4() || !a.IsGlobalUnicast() || a.IsPrivate() || a.IsLoopback() {
		return false
	}
	if netip.MustParsePrefix("192.0.2.0/24").Contains(a) || netip.MustParsePrefix("198.51.100.0/24").Contains(a) || netip.MustParsePrefix("203.0.113.0/24").Contains(a) {
		return false
	}
	b := a.As4()
	return b[0] != 0 && b[0] < 224 && !(b[0] == 100 && b[1] >= 64 && b[1] <= 127) && !(b[0] == 198 && (b[1] == 18 || b[1] == 19)) && !(b[0] == 192 && b[1] == 0 && b[2] == 0)
}
func fqdn(name string) bool {
	if len(name) > 253 || !strings.Contains(name, ".") {
		return false
	}
	for _, l := range strings.Split(name, ".") {
		if len(l) == 0 || len(l) > 63 || l[0] == '-' || l[len(l)-1] == '-' {
			return false
		}
		for _, ch := range l {
			if !(ch >= 'a' && ch <= 'z' || ch >= 'A' && ch <= 'Z' || ch >= '0' && ch <= '9' || ch == '-') {
				return false
			}
		}
	}
	return true
}

var dialer = net.Dialer{Timeout: 9 * time.Second, Control: bind(tunnel)}

func resolve(ctx context.Context, name string) ([]netip.Addr, error) {
	if ip, err := netip.ParseAddr(name); err == nil {
		if !public(ip) {
			return nil, invalid
		}
		return []netip.Addr{ip}, nil
	}
	name = strings.TrimSuffix(name, ".")
	if !fqdn(name) {
		return nil, invalid
	}
	resolver := net.Resolver{PreferGo: true, Dial: func(c context.Context, network, _ string) (net.Conn, error) {
		n := "udp4"
		if strings.HasPrefix(network, "tcp") {
			n = "tcp4"
		}
		return dialer.DialContext(c, n, net.JoinHostPort(dns, "53"))
	}}
	ips, err := resolver.LookupNetIP(ctx, "ip4", name+".")
	if err != nil || len(ips) == 0 {
		return nil, invalid
	}
	for _, ip := range ips {
		if !public(ip) {
			return nil, invalid
		}
	}
	return ips, nil
}
func connect(ctx context.Context, name string, p int) (net.Conn, error) {
	if !ready() {
		return nil, invalid
	}
	ips, err := resolve(ctx, name)
	if err != nil {
		return nil, err
	}
	for _, ip := range ips {
		c, e := dialer.DialContext(ctx, "tcp4", net.JoinHostPort(ip.String(), strconv.Itoa(p)))
		if e == nil {
			return c, nil
		}
		err = e
	}
	return nil, err
}
func read(c net.Conn, n int) ([]byte, error) {
	p := make([]byte, n)
	_, err := io.ReadFull(c, p)
	return p, err
}
func reply(c net.Conn, code byte) error {
	_, err := c.Write([]byte{5, code, 0, 1, 0, 0, 0, 0, 0, 0})
	return err
}
func request(c net.Conn) (string, int, error) {
	b, e := read(c, 2)
	if e != nil || b[0] != 5 {
		return "", 0, invalid
	}
	methods, e := read(c, int(b[1]))
	if e != nil {
		return "", 0, invalid
	}
	ok := false
	for _, m := range methods {
		if m == 0 {
			ok = true
		}
	}
	if !ok {
		c.Write([]byte{5, 255})
		return "", 0, invalid
	}
	if _, e = c.Write([]byte{5, 0}); e != nil {
		return "", 0, e
	}
	b, e = read(c, 4)
	if e != nil || b[0] != 5 || b[1] != 1 || b[2] != 0 {
		reply(c, 7)
		return "", 0, invalid
	}
	var host string
	switch b[3] {
	case 1:
		addr, er := read(c, 4)
		if er != nil {
			return "", 0, er
		}
		host = net.IP(addr).String()
	case 3:
		n, er := read(c, 1)
		if er != nil {
			return "", 0, er
		}
		raw, er := read(c, int(n[0]))
		if er != nil {
			return "", 0, er
		}
		host = string(raw)
	default:
		reply(c, 8)
		return "", 0, invalid
	}
	b, e = read(c, 2)
	if e != nil {
		return "", 0, e
	}
	p := int(binary.BigEndian.Uint16(b))
	if p == 0 {
		reply(c, 2)
		return "", 0, invalid
	}
	return host, p, nil
}
func handle(in *net.TCPConn) {
	defer in.Close()
	in.SetDeadline(time.Now().Add(22 * time.Second))
	host, p, err := request(in)
	if err != nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 16*time.Second)
	out, err := connect(ctx, host, p)
	cancel()
	if err != nil {
		reply(in, 4)
		return
	}
	defer out.Close()
	if reply(in, 0) != nil {
		return
	}
	in.SetDeadline(time.Time{})
	done := make(chan struct{})
	go func() {
		io.Copy(out, in)
		out.(*net.TCPConn).CloseWrite()
		out.SetReadDeadline(time.Now().Add(60 * time.Second))
		close(done)
	}()
	io.Copy(in, out)
	in.CloseWrite()
	in.SetReadDeadline(time.Now().Add(5 * time.Second))
	<-done
}
func main() {
	if len(os.Args) == 2 && os.Args[1] == "version" {
		fmt.Println("gamehub-chrome-1")
		return
	}
	if len(os.Args) < 3 {
		os.Exit(2)
	}
	r, err := netip.ParseAddr(os.Args[2])
	if err != nil || !r.Is4() || r.IsUnspecified() || r.IsLoopback() || r.IsMulticast() {
		os.Exit(2)
	}
	dns = r.String()
	if os.Args[1] == "test" {
		ctx, cancel := context.WithTimeout(context.Background(), 13*time.Second)
		defer cancel()
		for _, target := range []string{"example.com", "www.gstatic.com"} {
			c, e := connect(ctx, target, 443)
			if e == nil {
				c.Close()
				fmt.Println("VPN-DNS-TCP-OK")
				return
			}
		}
		os.Exit(1)
	}
	if os.Args[1] != "serve" || len(os.Args) != 4 {
		os.Exit(2)
	}
	client, err := netip.ParseAddr(os.Args[3])
	if err != nil || !netip.MustParsePrefix("192.168.1.0/24").Contains(client) || client.As4()[3] < 2 || client.As4()[3] == 255 {
		os.Exit(2)
	}
	cfg := net.ListenConfig{Control: bind(lan)}
	l, err := cfg.Listen(context.Background(), "tcp4", net.JoinHostPort(gw, port))
	if err != nil {
		os.Exit(1)
	}
	defer l.Close()
	max := make(chan struct{}, 224)
	for {
		c, e := l.Accept()
		if e != nil {
			time.Sleep(time.Second)
			continue
		}
		if c.RemoteAddr().(*net.TCPAddr).AddrPort().Addr().Unmap() != client {
			c.Close()
			continue
		}
		select {
		case max <- struct{}{}:
			go func(s net.Conn) { defer func() { <-max }(); handle(s.(*net.TCPConn)) }(c)
		default:
			c.Close()
		}
	}
}
