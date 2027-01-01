// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bytes"
	"compress/zlib"
	"crypto/rsa"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"encoding/pem"
	"strings"
	"testing"
)

func qtLink(v obj) string {
	data := enc(v)
	var buf bytes.Buffer
	_ = binary.Write(&buf, binary.BigEndian, uint32(len(data)))
	z := zlib.NewWriter(&buf)
	_, _ = z.Write(data)
	_ = z.Close()
	return "vpn://" + base64.RawURLEncoding.EncodeToString(buf.Bytes())
}
func TestKeyAndLocations(t *testing.T) {
	fake := obj{"api_config": obj{"service_type": "amnezia-premium", "service_protocol": "awg", "user_country_code": "DE"}, "auth_data": obj{"api_key": "example-key"}}
	a, e := parseKey(qtLink(fake))
	if e != nil || a.Token != "example-key" || a.UserCountry != "DE" {
		t.Fatal("key format")
	}
	for _, bad := range []string{"vpn://a", "", qtLink(obj{}), qtLink(obj{"auth_data": fake["auth_data"]})} {
		if _, e := parseKey(bad); e == nil {
			t.Fatal("invalid key accepted")
		}
	}
	list, e := a.locations(func(path string, p obj) (obj, error) {
		if path != "account_info" || p["app_language"] != "ru" || p["cli_version"] == nil || p["subscription_status"] == nil || field(object(p["auth_data"]), "api_key") != a.Token {
			t.Fatal("unexpected request")
		}
		return obj{"available_countries": []any{"nl", obj{"server_country_code": "DE", "available_protocols": []any{"xray", "awg"}}, obj{"code": "FR", "protocols": []any{"xray"}}, "NL", "abc", ";x"}}, nil
	})
	if e != nil || len(list) != 3 || list[0].Code != "DE" || list[0].Proto != "awg" || list[1].Proto != "" || list[2].Code != "NL" {
		t.Fatal("catalog")
	}
	if strings.Contains(string(enc(list)), a.Token) {
		t.Fatal("sensitive status")
	}
}
func TestGatewayEnvelope(t *testing.T) {
	b, _ := pem.Decode(gatewayPEM)
	if b == nil {
		t.Fatal("gateway key")
	}
	pub, e := x509.ParsePKIXPublicKey(b.Bytes)
	if e != nil || pub.(*rsa.PublicKey).N.BitLen() < 3072 {
		t.Fatal("gateway key")
	}
	p := obj{"test": "example-only-material"}
	s, body, e := wrap(pub.(*rsa.PublicKey), p)
	if e != nil || bytes.Contains(body, []byte("example-only-material")) || field(object(string(body)), "key_payload") == "" {
		t.Fatal("request format")
	}
	fake := s.encrypt(enc(p))
	for _, r := range [][]byte{fake, []byte(b64.EncodeToString(fake)), enc(obj{"api_payload": fake})} {
		v, e := s.response(r)
		if e != nil || v["test"] != p["test"] {
			t.Fatal("unexpected response")
		}
	}
	for _, bad := range [][]byte{nil, []byte("invalid"), enc(p)} {
		if _, e := s.response(bad); e == nil {
			t.Fatal("accepted invalid data")
		}
	}
}
func TestAwgConfig(t *testing.T) {
	key := func(i byte) string { return b64.EncodeToString(bytes.Repeat([]byte{i}, 32)) }
	a := Account{Private: key(1), Public: key(2)}
	ini := "[Interface]\nPrivateKey = $WIREGUARD_CLIENT_PRIVATE_KEY\nAddress = 10.77.0.2/32\n[Peer]\nPublicKey = " + key(3) + "\nEndpoint = $REMOTE_HOST:51820\nAllowedIPs = 0.0.0.0/0\nPersistentKeepalive = 25-35\n"
	makeProfile := func(host, config string) string {
		return qtLink(obj{"hostName": host, "containers": []any{obj{"container": "amnezia-awg", "awg": obj{"Jc": "5", "H1": "1-7", "last_config": string(enc(obj{"config": config}))}}}})
	}
	raw, e := a.getProfile(Location{Code: "DE", Proto: "awg"}, func(action string, p obj) (obj, error) {
		if action != "config" || p["public_key"] != a.Public || p["server_country_code"] != "DE" || bytes.Contains(enc(p), []byte(a.Private)) {
			t.Fatal("bad config request")
		}
		return obj{"config": makeProfile("203.0.113.1", ini)}, nil
	})
	if e != nil {
		t.Fatal(e)
	}
	for _, part := range []string{"Endpoint = 203.0.113.1:51820", key(1), "H1 = 1-7", "PersistentKeepalive = 25-35"} {
		if !strings.Contains(raw, part) {
			t.Fatal("missing field")
		}
	}
	for _, bad := range []string{makeProfile("127.0.0.1", ini), makeProfile("192.168.1.1", ini), makeProfile("203.0.113.1", ini+"PostUp = bad\n"), makeProfile("203.0.113.1", ini+"[Peer]\n"), "vpn://xx"} {
		if _, e := a.convert(bad); e == nil {
			t.Fatal("bad profile accepted")
		}
	}
}
