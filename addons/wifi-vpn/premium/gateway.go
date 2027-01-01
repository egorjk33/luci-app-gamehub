// SPDX-License-Identifier: GPL-3.0-only
// Amnezia Gateway protocol. The subscription cannot supply a gateway or RSA key.
package main

import (
	"bytes"
	"compress/zlib"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/rsa"
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"sort"
	"strings"
)

//go:embed gateway.pem
var gatewayPEM []byte

type obj = map[string]any
type Account struct{ Token, UserCountry, Device, Private, Public string }
type Location struct {
	Code  string `json:"code"`
	Name  string `json:"name"`
	Proto string `json:"proto"`
}

var errData = errors.New("response")
var errKey = errors.New("key")
var errProfile = errors.New("profile")
var errServer = errors.New("gateway")
var b64 = base64.StdEncoding

func random(n int) []byte {
	buf := make([]byte, n)
	if _, e := rand.Read(buf); e != nil {
		panic("rng")
	}
	return buf
}
func uuid() string {
	b := random(16)
	b[6] = (b[6] & 15) | 64
	b[8] = (b[8] & 63) | 128
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[:4], b[4:6], b[6:8], b[8:10], b[10:])
}
func enc(x any) []byte { b, _ := json.Marshal(x); return b }
func field(o obj, keys ...string) string {
	for _, k := range keys {
		switch v := o[k].(type) {
		case string:
			if v != "" {
				return strings.TrimSpace(v)
			}
		case float64:
			return fmt.Sprint(v)
		case bool:
			if v {
				return "1"
			}
			return "0"
		}
	}
	return ""
}
func object(v any) obj {
	if o, ok := v.(obj); ok {
		return o
	}
	if s, ok := v.(string); ok {
		var o obj
		if json.Unmarshal([]byte(s), &o) == nil {
			return o
		}
	}
	return nil
}
func decode(s string) ([]byte, error) {
	s = strings.NewReplacer("-", "+", "_", "/").Replace(strings.TrimRight(strings.TrimSpace(s), "="))
	return base64.RawStdEncoding.DecodeString(s)
}
func unwrap(s string) (string, error) {
	for i := 0; i < 4; i++ {
		s = strings.TrimSpace(s)
		if !strings.HasPrefix(s, "vpn://") {
			return s, nil
		}
		tag, _, _ := strings.Cut(strings.TrimPrefix(s, "vpn://"), "#")
		raw, err := decode(tag)
		if err != nil || len(raw) < 6 || len(raw) > 1<<20 {
			return "", errData
		}
		if raw[0] == '{' || raw[0] == '[' {
			s = string(raw)
			continue
		}
		z, err := zlib.NewReader(bytes.NewReader(raw[4:]))
		if err != nil {
			z, err = zlib.NewReader(bytes.NewReader(raw))
		}
		if err != nil {
			return "", errData
		}
		b, err := io.ReadAll(io.LimitReader(z, (1<<20)+1))
		z.Close()
		if err != nil || len(b) > 1<<20 {
			return "", errData
		}
		s = string(b)
	}
	return "", errData
}
func parseKey(key string) (Account, error) {
	var a Account
	if !strings.HasPrefix(key, "vpn://") || len(key) > 16384 {
		return a, errKey
	}
	t, e := unwrap(key)
	if e != nil {
		return a, errKey
	}
	j := object(t)
	cfg := object(j["api_config"])
	if field(cfg, "service_type") != "amnezia-premium" {
		return a, errKey
	}
	a.Token = field(object(j["auth_data"]), "api_key")
	a.UserCountry = field(cfg, "user_country_code")
	if len(a.Token) < 6 || len(a.Token) > 4096 || len(a.UserCountry) > 12 {
		return Account{}, errKey
	}
	return a, nil
}

const apiVersion = "5.1.1.10"

func (a Account) payload() obj {
	p := obj{"auth_data": obj{"api_key": a.Token}, "service_type": "amnezia-premium",
		"installation_uuid": a.Device, "os_version": "linux", "app_language": "ru",
		"app_version": apiVersion, "cli_name": "amnezia"}
	if a.UserCountry != "" {
		p["user_country_code"] = a.UserCountry
	}
	return p
}

type session struct{ key, iv []byte }

func (s session) encrypt(data []byte) []byte {
	block, _ := aes.NewCipher(s.key)
	pad := aes.BlockSize - len(data)%aes.BlockSize
	b := append(bytes.Clone(data), bytes.Repeat([]byte{byte(pad)}, pad)...)
	cipher.NewCBCEncrypter(block, s.iv[:16]).CryptBlocks(b, b)
	return b
}
func wrap(pub *rsa.PublicKey, payload obj) (session, []byte, error) {
	s := session{random(32), random(32)}
	kb, err := rsa.EncryptPKCS1v15(rand.Reader, pub, enc(obj{"aes_key": s.key, "aes_iv": s.iv, "aes_salt": random(8)}))
	if err != nil {
		return s, nil, errServer
	}
	return s, enc(obj{"key_payload": kb, "api_payload": s.encrypt(enc(payload))}), nil
}
func (s session) response(body []byte) (obj, error) {
	// Only accept an encrypted response. No plain JSON downgrade.
	text := strings.TrimSpace(string(body))
	if outer := object(text); outer != nil {
		text = field(outer, "api_payload")
		if text == "" {
			return nil, errData
		}
	}
	raw, e := decode(strings.Trim(text, "\""))
	if e != nil || len(raw) == 0 {
		raw = bytes.Clone(body)
	}
	v := object(string(s.open(raw)))
	if v == nil {
		return nil, errData
	}
	return v, nil
}
func (s session) open(raw []byte) []byte {
	if len(raw) == 0 || len(raw)%16 != 0 {
		return nil
	}
	block, _ := aes.NewCipher(s.key)
	cipher.NewCBCDecrypter(block, s.iv[:16]).CryptBlocks(raw, raw)
	n := int(raw[len(raw)-1])
	if n < 1 || n > 16 || !bytes.Equal(raw[len(raw)-n:], bytes.Repeat([]byte{byte(n)}, n)) {
		return nil
	}
	return raw[:len(raw)-n]
}

type exchange func(string, obj) (obj, error)

func codeOK(s string) bool {
	return len(s) == 2 && s[0] >= 'A' && s[0] <= 'Z' && s[1] >= 'A' && s[1] <= 'Z'
}
func protocol(o obj) string {
	for _, k := range []string{"available_protocols", "availableProtocols", "protocols"} {
		a, _ := o[k].([]any)
		if len(a) == 0 {
			continue
		}
		for _, want := range []string{"awg", "awg3", "awg2", "amnezia-awg", "amnezia-awg2", "amnezia-awg3"} {
			for _, v := range a {
				if p, ok := v.(string); ok && strings.EqualFold(p, want) {
					return p
				}
			}
		}
		return ""
	}
	return "awg"
}

// The app populates ApiAccountInfoModel.availableCountries from account_info.
// On first import it has no cached expiry date and uses the renewal UI default.
// Entitlement is determined only by the server.
func (a Account) locations(send exchange) ([]Location, error) {
	p := a.payload()
	p["cli_version"] = apiVersion
	p["subscription_status"] = "active"
	info, e := send("account_info", p)
	if e != nil {
		return nil, e
	}
	if info["subscription_expired_by_server"] == true {
		return nil, errors.New("expired")
	}
	return countries(info)
}
func countries(info obj) ([]Location, error) {
	var list []Location
	seen := map[string]bool{}
	for _, o := range []obj{info, object(info["data"]), object(info["service_info"]), object(info["api_config"])} {
		for _, k := range []string{"available_countries", "availableCountries", "countries"} {
			arr, _ := o[k].([]any)
			for _, item := range arr {
				l := object(item)
				code := field(l, "server_country_code", "country_code", "countryCode", "code", "id")
				if s, ok := item.(string); ok {
					code = s
				}
				code = strings.ToUpper(code)
				if !codeOK(code) || seen[code] {
					continue
				}
				name := field(l, "server_country_name", "country_name", "countryName", "name", "title")
				if len(name) > 96 {
					name = ""
				}
				list = append(list, Location{code, name, protocol(l)})
				seen[code] = true
			}
		}
	}
	if len(list) == 0 || len(list) > 256 {
		return nil, errors.New("countries")
	}
	sort.Slice(list, func(i, j int) bool { return list[i].Code < list[j].Code })
	return list, nil
}
