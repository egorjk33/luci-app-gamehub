// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bytes"
	"context"
	"crypto/sha512"
	"strings"
	"testing"
)

func directoryFixture(entries ...string) []byte {
	h := sha512.Sum512(bytes.TrimSpace(gatewayPEM))
	s := session{h[:32], h[32:48]}
	return []byte(b64.EncodeToString(s.encrypt(enc(entries))))
}
func TestCatalogSafety(t *testing.T) {
	good := "https://first.example.run.app"
	rejected := []string{"http://first.example.run.app", "file:///tmp", "https://127.0.0.1", "https://169.254.169.254", "https://evil.invalid", "https://a.run.app.evil.invalid", good + ":825", good + "/foo", good + "?test", "https://foo@first.example.run.app", "https://.run.app"}
	for _, s := range rejected {
		if trustedBase(s) != "" {
			t.Fatalf("invalid origin accepted")
		}
	}
	x := decodeCatalog(directoryFixture(append(rejected, good+"/", good)...))
	if len(x) != 1 || x[0] != good {
		t.Fatal("expected one unique approved base")
	}
	if len(decodeCatalog(enc([]string{good}))) != 0 {
		t.Fatal("unexpected directory format accepted")
	}
}
func TestTLSResetThenRedirectThenSuccess(t *testing.T) {
	a, b := "https://first.example.run.app", "https://second.example.run.app"
	dir := directoryFixture(a, b)
	secret := "sample-credential"
	s := session{random(32), random(32)}
	payload := []byte("synthetic-body")
	calls := 0
	var requestID string
	client := transport{send: func(_ context.Context, url string, body []byte, id string) reply {
		calls++
		if url == directories[0] {
			if len(body) != 0 || id != "" {
				t.Fatal("directory received private request")
			}
			return reply{status: 200, data: dir}
		}
		if requestID == "" {
			requestID = id
		}
		if id == "" || requestID != id || !bytes.Equal(body, payload) {
			t.Fatal("retry changed")
		}
		switch url {
		case primary + "/v1/account_info":
			return reply{code: 35}
		case a + "/v1/account_info":
			return reply{status: 302, data: []byte(secret)}
		case b + "/v1/account_info":
			return reply{status: 200, data: s.encrypt(enc(obj{"http_status": 200, "available_countries": []any{"DE"}}))}
		}
		t.Fatal("unknown target")
		return reply{}
	}}
	got, err := client.exchange("account_info", s, payload)
	if err != nil || calls != 4 || client.good != b {
		t.Fatal("no successful route")
	}
	loc, e := countries(got)
	if e != nil || len(loc) != 1 || loc[0].Code != "DE" {
		t.Fatal("catalog")
	}
	if strings.Contains(client.detail(), secret) || strings.Contains(client.detail(), ".run.app") || !strings.Contains(client.detail(), "http-302") {
		t.Fatal("unexpected diagnostics")
	}
	requestID = ""
	_, err = client.exchange("account_info", s, payload)
	if err != nil || calls != 5 {
		t.Fatal("working path was not reused")
	}
}
func TestGatewayDenial(t *testing.T) {
	s := session{random(32), random(32)}
	calls := 0
	client := transport{send: func(_ context.Context, url string, b []byte, id string) reply {
		calls++
		if bytes.Contains(b, []byte("private-example-value")) {
			t.Fatal("raw credential in request")
		}
		return reply{status: 200, data: s.encrypt(enc(obj{"http_status": 401, "message": "private-example-value"}))}
	}}
	_, err := client.exchange("account_info", s, []byte("fixture"))
	if err == nil || err.Error() != "auth" || calls != 1 || strings.Contains(client.detail(), "private-example-value") {
		t.Fatal("authentication failure must stop retries")
	}
}
func TestDirectoryFailure(t *testing.T) {
	calls := 0
	client := transport{send: func(_ context.Context, url string, b []byte, id string) reply {
		calls++
		if bytes.Contains(b, []byte("private-example-value")) {
			t.Fatal("raw credential")
		}
		if url == primary+"/v1/account_info" {
			return reply{code: 35}
		}
		if b != nil || id != "" {
			t.Fatal("unexpected data at storage")
		}
		return reply{status: 200, data: []byte("html")}
	}}
	_, e := client.request("account_info", obj{"auth_data": obj{"api_key": "private-example-value"}})
	if e == nil || e.Error() != "directory" || calls != 1+len(directories) {
		t.Fatal("directory retries")
	}
}
func TestLocationRequestIsSingleAndAuthenticated(t *testing.T) {
	calls := 0
	a := Account{Token: "test-key", Device: "test-device", UserCountry: "DE"}
	list, err := a.locations(func(path string, p obj) (obj, error) {
		calls++
		if path != "account_info" || p["installation_uuid"] != a.Device || field(object(p["auth_data"]), "api_key") != a.Token || p["user_country_code"] != "DE" {
			t.Fatal("wrong request")
		}
		return obj{"available_countries": []any{"DE"}}, nil
	})
	if err != nil || calls != 1 || len(list) != 1 {
		t.Fatal("country request")
	}
}
func TestSubscriptionErrors(t *testing.T) {
	for _, tc := range []struct {
		status int
		body   obj
		result string
	}{
		{403, obj{"message": "private-example-value"}, "forbidden"},
		{403, obj{"http_status": 200}, "forbidden"},
		{403, obj{"message": "Missing Authentication Token"}, "request"},
		{403, obj{"message": "Invalid API key"}, "auth"},
		{200, obj{"http_status": 409}, "limit"},
		{200, obj{"http_status": 428}, "signin"},
		{200, obj{"http_status": 402, "captcha_id": "example"}, "captcha"},
		{200, obj{"http_status": 402}, "inactive"},
		{403, nil, "denied"},
		{401, nil, "denied"},
	} {
		s := session{random(32), random(32)}
		var calls int
		client := transport{send: func(_ context.Context, url string, b []byte, id string) reply {
			calls++
			if url != primary+"/v1/account_info" {
				t.Fatal("retry after denial")
			}
			data := []byte("private-example-value")
			if tc.body != nil {
				data = s.encrypt(enc(tc.body))
			}
			return reply{status: tc.status, data: data}
		}}
		_, e := client.exchange("account_info", s, []byte("fixture"))
		if e == nil || e.Error() != tc.result || calls != 1 || strings.Contains(client.detail(), "private-example-value") {
			t.Fatalf("unexpected handling of %d, want %s, got %v", tc.status, tc.result, e)
		}
	}
}
