// SPDX-License-Identifier: GPL-3.0-only
// Transport compatible with the public Amnezia libagw v1.0.8 gateway contract.
// Fixed HTTPS directories only. Nothing here accepts a URL from a profile,
// a LuCI request, an HTTP redirect or a gateway error.
package main

import (
	"bytes"
	"context"
	"crypto/rsa"
	"crypto/sha512"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"net/url"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const primary = "https://gw.amnezia.org"

var directories = []string{
	"https://storage.googleapis.com/lambda-list/endpoints.json",
	"https://s3.eu-north-1.amazonaws.com/amnezia/endpoints.json",
	"https://amnzstrg01.blob.core.windows.net/lambda-list/endpoints.json",
}
var relayHost = regexp.MustCompile("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?([.][a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$")

func trustedBase(raw string) string {
	u, e := url.Parse(raw)
	if e != nil || u.Scheme != "https" || u.User != nil || u.Host != u.Hostname() || len(u.Host) > 253 || !relayHost.MatchString(u.Host) ||
		u.Opaque != "" || u.RawQuery != "" || u.ForceQuery || u.Fragment != "" || u.RawPath != "" || (u.Path != "" && u.Path != "/") {
		return ""
	}
	// Require both membership in the fetched provider list and a supported hosting zone.
	for _, end := range []string{".run.app", ".awsapprunner.com", ".azurecontainerapps.io", ".beaconusercontent.com", ".cloudrusercontent.com"} {
		if strings.HasSuffix(u.Host, end) {
			return "https://" + u.Host
		}
	}
	return ""
}
func decodeCatalog(data []byte) []string {
	if len(data) > 65536 {
		return nil
	}
	b, e := decode(string(data))
	if e != nil {
		return nil
	}
	sum := sha512.Sum512(bytes.TrimSpace(gatewayPEM))
	plaintext := (session{sum[:32], sum[32:48]}).open(b)
	var entries []string
	if json.Unmarshal(plaintext, &entries) != nil || len(entries) > 128 {
		return nil
	}
	var list []string
	seen := map[string]bool{}
	for _, v := range entries {
		base := trustedBase(v)
		if base != "" && !seen[base] {
			list = append(list, base)
			seen[base] = true
		}
		if len(list) == 8 {
			break
		}
	}
	return list
}

// Never expose curl stderr, response bodies, endpoint names or the subscription.
type reply struct {
	status, code int
	data         []byte
}

func (r reply) label() string {
	if r.code != 0 {
		return fmt.Sprintf("curl-%d", r.code)
	}
	return fmt.Sprintf("http-%03d", r.status)
}

type sender func(context.Context, string, []byte, string) reply

func curl(ctx context.Context, target string, body []byte, id string) reply {
	timeout := "5"
	args := []string{"-q", "-4", "-s", "--proto", "=https", "--max-redirs", "0", "--connect-timeout", "4", "--max-filesize", "1048576", "-H", "Content-Type: application/json", "-H", "Accept: application/json", "-A", "AmneziaVPN/" + apiVersion}
	if len(body) > 0 {
		args = append(args, "-H", "X-Client-Request-ID: "+id, "--data-binary", "@-")
		timeout = "9"
	}
	args = append(args, "--max-time", timeout, "-w", "%{http_code}", "--url", target)
	cmd := exec.CommandContext(ctx, "curl", args...)
	cmd.Stdin = bytes.NewReader(body)
	raw, e := cmd.Output()
	if e != nil {
		if ctx.Err() != nil {
			return reply{code: 28}
		}
		if ex, ok := e.(*exec.ExitError); ok {
			return reply{code: ex.ExitCode()}
		}
		return reply{code: 127}
	}
	if len(raw) < 3 {
		return reply{code: 52}
	}
	n, e := strconv.Atoi(string(raw[len(raw)-3:]))
	if e != nil {
		return reply{code: 52}
	}
	return reply{status: n, data: raw[:len(raw)-3]}
}

type transport struct {
	send   sender
	steps  []string
	routes []string
	good   string
}

func (t *transport) log(label string) {
	if len(t.steps) < 24 {
		t.steps = append(t.steps, label)
	}
}
func (t *transport) detail() string { return strings.Join(t.steps, " ") }
func (t *transport) getRoutes(ctx context.Context) []string {
	if len(t.routes) > 0 {
		return t.routes
	}
	for i, src := range directories {
		if ctx.Err() != nil {
			break
		}
		r := t.send(ctx, src, nil, "")
		if r.status == 200 {
			t.routes = decodeCatalog(r.data)
		}
		t.log(fmt.Sprintf("list%d=%s/%d", i+1, r.label(), len(t.routes)))
		if len(t.routes) > 0 {
			break
		}
	}
	return t.routes
}

// A public reachability check. This does not read the user's account or use POST.
func (t *transport) check() int {
	ctx, cancel := context.WithTimeout(context.Background(), 42*time.Second)
	defer cancel()
	r := t.send(ctx, primary+"/v1/account_info", nil, "")
	t.log("direct=" + r.label())
	ok := r.status == 405
	for i, base := range t.getRoutes(ctx) {
		if ctx.Err() != nil {
			break
		}
		r = t.send(ctx, base+"/lmbd-health", nil, "")
		t.log(fmt.Sprintf("relay%d=%s", i+1, r.label()))
		if r.status >= 200 && r.status < 300 {
			ok = true
			break
		}
	}
	fmt.Println("Gateway check:", t.detail())
	if ok {
		return 0
	}
	return 1
}

// Only fixed local reason codes leave the client. Never copy a gateway
// message to stdout, the status file or LuCI (it may contain account data).
func apiError(doc obj, status int) error {
	if n, e := strconv.Atoi(field(doc, "http_status")); e == nil && n >= 100 && n <= 599 && (status < 300 || n >= 300) {
		status = n
	}
	if status >= 200 && status < 300 {
		return nil
	}
	msg := strings.ToLower(field(doc, "message", "error", "detail"))
	switch {
	case status == 429:
		return errors.New("limited")
	case status == 428:
		return errors.New("signin")
	case status == 501 && strings.Contains(msg, "version"):
		return errors.New("upgrade")
	case doc["captcha_id"] != nil || doc["captcha_image"] != nil || strings.Contains(msg, "captcha") || msg == "rate_limit_exceeded":
		return errors.New("captcha")
	case status == 409 || strings.Contains(msg, "device limit") || strings.Contains(msg, "max device"):
		return errors.New("limit")
	case msg == "missing authentication token":
		return errors.New("request")
	case strings.Contains(msg, "subscription expired") || strings.Contains(msg, "subscription has expired") || doc["subscription_expired_by_server"] == true:
		return errors.New("expired")
	case status == 402 || strings.Contains(msg, "failed to retrieve subscription information"):
		return errors.New("inactive")
	case status == 401 || strings.Contains(msg, "account not found") || strings.Contains(msg, "invalid api key") || strings.Contains(msg, "invalid api_key"):
		return errors.New("auth")
	case status == 403:
		return errors.New("forbidden")
	case status == 404 || status == 405 || status == 501:
		return errors.New("missing")
	default:
		return errors.New("api")
	}
}
func (t *transport) request(action string, payload obj) (obj, error) {
	if action != "config" && action != "account_info" {
		return nil, errData
	}
	block, _ := pem.Decode(gatewayPEM)
	if block == nil {
		return nil, errors.New("transport")
	}
	kp, e := x509.ParsePKIXPublicKey(block.Bytes)
	pub, ok := kp.(*rsa.PublicKey)
	if e != nil || !ok || pub.N.BitLen() < 3072 {
		return nil, errors.New("transport")
	}
	sess, body, e := wrap(pub, payload)
	if e != nil {
		return nil, errors.New("transport")
	}
	return t.exchange(action, sess, body)
}
func (t *transport) exchange(action string, sess session, body []byte) (obj, error) {
	// Preserve one request ID and one encrypted body across retries of this operation.
	t.log(action)
	id := uuid()
	ctx, cancel := context.WithTimeout(context.Background(), 55*time.Second)
	defer cancel()
	routes := []string{primary}
	if t.good != "" && t.good != primary {
		routes = append([]string{t.good}, routes...)
	}
	tried := map[string]bool{}
	var last error = errServer
	for stage := 0; stage < 2; stage++ {
		if stage == 1 {
			routes = t.getRoutes(ctx)
			if len(routes) == 0 && ctx.Err() == nil {
				return nil, errors.New("directory")
			}
		}
		for i, base := range routes {
			if ctx.Err() != nil {
				break
			}
			if tried[base] {
				continue
			}
			tried[base] = true
			label := "direct"
			if stage == 1 {
				label = fmt.Sprintf("relay%d", i+1)
			} else if base != primary {
				label = "saved"
			}
			r := t.send(ctx, base+"/v1/"+action, body, id)
			desc := label + "=" + r.label()
			if r.status == 429 {
				t.log(desc)
				return nil, errors.New("limited")
			}
			if r.code != 0 || r.status < 200 || (r.status >= 300 && r.status < 400) {
				t.log(desc)
				continue
			}
			doc, e := sess.response(r.data)
			if e != nil {
				t.log(desc + "/no-envelope")
				// Even an unverified 401/403 is terminal. Do not retry an
				// access refusal against another origin or label the key invalid.
				if r.status == 401 || r.status == 403 {
					return nil, errors.New("denied")
				}
				if r.status == 404 || r.status == 405 {
					last = errors.New("missing")
				} else if r.status >= 200 && r.status < 300 {
					last = errData
				}
				continue
			}
			t.good = base
			if n, err := strconv.Atoi(field(doc, "http_status")); err == nil && n >= 100 && n <= 599 {
				desc += fmt.Sprintf("/api-%d", n)
			}
			t.log(desc)
			if err := apiError(doc, r.status); err != nil {
				return nil, err
			}
			return doc, nil
		}
	}
	return nil, last
}

var gateway = transport{send: curl}

func post(action string, payload obj) (obj, error) { return gateway.request(action, payload) }
