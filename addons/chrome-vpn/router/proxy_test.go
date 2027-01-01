// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"context"
	"io"
	"net"
	"net/netip"
	"testing"
	"time"
)

func TestTargets(t *testing.T) {
	for _, name := range []string{"127.0.0.1", "0.0.0.0", "10.0.0.4", "192.168.1.1", "192.168.53.1", "100.64.0.1", "172.16.0.99", "169.254.169.254", "::1", "fc00::1", "::ffff:8.8.8.8", "198.18.1.2", "203.0.113.1", "255.255.255.255", "224.0.0.1", "localhost", "malformed..name", "invalid.txt:22", "foo.-bad.net"} {
		if _, err := resolve(context.Background(), name); err == nil {
			t.Errorf("accepted %q", name)
		}
	}
	if !public(netip.MustParseAddr("1.1.1.1")) || !fqdn("www.example.com") {
		t.Fatal("valid target refused")
	}
}
func TestSocks(t *testing.T) {
	for _, tc := range []struct{ command, atyp, code byte }{{1, 3, 0}, {2, 3, 7}, {3, 3, 7}, {1, 4, 8}} {
		client, server := net.Pipe()
		client.SetDeadline(time.Now().Add(2 * time.Second))
		server.SetDeadline(time.Now().Add(2 * time.Second))
		result := make(chan bool, 1)
		go func() {
			defer server.Close()
			dest, p, err := request(server)
			if tc.code == 0 {
				result <- err == nil && dest == "example.com" && p == 443
			} else {
				result <- err != nil
			}
		}()
		client.Write([]byte{5, 1, 0})
		var b [10]byte
		if _, err := io.ReadFull(client, b[:2]); err != nil || b[0] != 5 || b[1] != 0 {
			t.Fatal("invalid handshake")
		}
		client.Write([]byte{5, tc.command, 0, tc.atyp})
		if tc.code == 0 {
			client.Write(append(append([]byte{11}, []byte("example.com")...), 1, 187))
		} else if _, err := io.ReadFull(client, b[:]); err != nil || b[1] != tc.code {
			t.Fatal("unexpected SOCKS reply")
		}
		if !<-result {
			t.Fatal("SOCKS validation", tc)
		}
		client.Close()
	}
}
