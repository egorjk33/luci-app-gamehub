// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"encoding/base64"
	"fmt"
	"net/netip"
	"slices"
	"strconv"
	"strings"
)

var tunFields = strings.Fields("Jc Jmin Jmax S1 S2 S3 S4 H1 H2 H3 H4 I1 I2 I3 I4 I5 HeaderProtectionKey RekeyAfterTime RekeyTimeout RejectAfterTime KeepaliveTimeout MaxHandshakeAttempts ContentPaddingAddition RandomTrailers DisableCookies")

func norm(s string) string { return strings.ReplaceAll(strings.ToLower(s), "_", "") }
func publicHost(h string) bool {
	a, e := netip.ParseAddr(h)
	if e != nil || !a.Is4() || !a.IsGlobalUnicast() || a.IsPrivate() || a.IsLinkLocalUnicast() || a.IsLoopback() {
		return false
	}
	for _, prefix := range []string{"0.0.0.0/8", "100.64.0.0/10", "198.18.0.0/15", "240.0.0.0/4"} {
		if netip.MustParsePrefix(prefix).Contains(a) {
			return false
		}
	}
	return true
}
func (a Account) getProfile(l Location, send exchange) (string, error) {
	if !codeOK(l.Code) || l.Proto == "" {
		return "", errProfile
	}
	p := a.payload()
	p["server_country_code"] = l.Code
	p["service_protocol"] = l.Proto
	p["public_key"] = a.Public
	response, e := send("config", p)
	if e != nil {
		return "", e
	}
	raw := field(response, "config", "vpn_uri", "data")
	if v, ok := response["config"].(obj); ok {
		raw = string(enc(v))
	}
	if raw == "" {
		raw = field(object(response["data"]), "config", "vpn_uri")
	}
	if raw == "" {
		return "", errProfile
	}
	return a.convert(raw)
}
func (a Account) convert(raw string) (string, error) {
	t, err := unwrap(raw)
	if err != nil {
		return "", errProfile
	}
	meta := map[string]string{}
	add := func(o obj) {
		for k := range o {
			if norm(k) == "lastconfig" {
				if inner, ok := o[k].(obj); ok {
					meta["lastconfig"] = string(enc(inner))
					continue
				}
			}
			v := field(o, k)
			if v != "" {
				meta[norm(k)] = v
			}
		}
	}
	val := func(keys ...string) string {
		for _, k := range keys {
			if v := meta[norm(k)]; v != "" {
				return v
			}
		}
		return ""
	}
	if root := object(t); root != nil {
		add(root)
		containers, _ := root["containers"].([]any)
		if len(containers) > 0 {
			found := false
			for _, v := range containers {
				c := object(v)
				kind := strings.ToLower(field(c, "container"))
				if !strings.Contains(kind, "awg") && c["awg"] == nil && c["amnezia-awg"] == nil {
					continue
				}
				add(c)
				for _, name := range []string{"awg", "amnezia-awg", "awg2", "amnezia-awg2", "awg3", "amnezia-awg3", kind} {
					add(object(c[name]))
				}
				found = true
				break
			}
			if !found {
				return "", errProfile
			}
		}
		t = val("config", "awg_config", "wg_config")
		last := val("last_config")
		if o := object(last); o != nil {
			add(o)
			t = val("config", "awg_config", "wg_config")
		} else if last != "" {
			t = last
		}
		if strings.HasPrefix(t, "vpn://") {
			t, err = unwrap(t)
			if err != nil {
				return "", errProfile
			}
		}
	}
	host := val("hostName", "host", "server", "server_ip")
	repl := strings.NewReplacer("$WIREGUARD_CLIENT_PRIVATE_KEY", a.Private, "$WIREGUARD_CLIENT_PUBLIC_KEY", a.Public, "$REMOTE_HOST", host, "$SERVER_IP_ADDRESS", host)
	// Map only supported fields. Nothing supplied by the gateway is evaluated.
	ini := map[string]string{}
	if t != "" {
		section := ""
		for _, ln := range strings.Split(t, "\n") {
			ln, _, _ = strings.Cut(ln, "#")
			ln, _, _ = strings.Cut(ln, ";")
			ln = strings.TrimSpace(ln)
			if ln == "" {
				continue
			}
			if strings.EqualFold(ln, "[interface]") && section == "" {
				section = "if"
				continue
			}
			if strings.EqualFold(ln, "[peer]") && section == "if" {
				section = "peer"
				continue
			}
			k, v, ok := strings.Cut(ln, "=")
			k = norm(strings.TrimSpace(k))
			if !ok || section == "" || strings.HasPrefix(k, "[") || slices.Contains([]string{"preup", "postup", "predown", "postdown"}, k) {
				return "", errProfile
			}
			if _, exists := ini[k]; exists {
				return "", errProfile
			}
			ini[k] = strings.TrimSpace(v)
		}
	}
	read := func(k string, alt ...string) string {
		v := ini[norm(k)]
		if v == "" {
			v = val(append(alt, k)...)
		}
		return repl.Replace(v)
	}
	addr := read("Address", "client_ip", "local_address")
	if addr == "" {
		return "", errProfile
	}
	endpoint := read("Endpoint")
	if endpoint == "" {
		endpoint = host + ":" + val("port", "server_port")
	}
	ip, port, ok := strings.Cut(endpoint, ":")
	pn, e := strconv.ParseUint(port, 10, 16)
	if !ok || e != nil || pn == 0 || !publicHost(ip) {
		return "", errProfile
	}
	server := read("PublicKey", "server_pub_key", "peer_public_key")
	if k, e := base64.StdEncoding.DecodeString(server); e != nil || len(k) != 32 || server == a.Public {
		return "", errProfile
	}
	if priv := read("PrivateKey", "client_priv_key"); priv != "" && priv != a.Private {
		return "", errProfile
	}
	var lines []string
	invalid := false
	emit := func(k, v string) {
		if len(v) > 4096 || strings.ContainsAny(v, "\r\n\x00'\\#;") {
			invalid = true
			return
		}
		if v != "" {
			lines = append(lines, k+" = "+v)
		}
	}
	lines = append(lines, "[Interface]")
	emit("Address", addr)
	emit("PrivateKey", a.Private)
	for _, k := range tunFields {
		emit(k, read(k))
	}
	if read("Jc") == "" && read("H1") == "" {
		return "", errProfile
	}
	lines = append(lines, "[Peer]")
	emit("PublicKey", server)
	emit("PresharedKey", read("PresharedKey", "psk_key", "pre_shared_key"))
	allowed := read("AllowedIPs")
	if allowed == "" {
		allowed = "0.0.0.0/0"
	}
	emit("AllowedIPs", allowed)
	emit("Endpoint", fmt.Sprintf("%s:%d", ip, pn))
	emit("PersistentKeepalive", read("PersistentKeepalive", "keepalive"))
	if invalid {
		return "", errProfile
	}
	return strings.Join(lines, "\n") + "\n", nil
}
