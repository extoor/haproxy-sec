package main

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestParseTarget(t *testing.T) {
	good := []string{
		"http://127.0.0.1:8405/healthz",
		"http://127.1.2.3:80/",
		"http://[::1]:8405/healthz",
		"http://[::ffff:127.0.0.1]:8405/x",
	}
	for _, raw := range good {
		if _, err := parseTarget(raw); err != nil {
			t.Errorf("%s: unexpected error %v", raw, err)
		}
	}
	bad := []string{
		"https://127.0.0.1:8405/",
		"http://localhost:8405/",          // a name: no lookup
		"http://10.0.0.1:8405/",           // not loopback
		"http://1.1.1.1:80/",              // outside
		"http://127.0.0.1/healthz",        // no port
		"http://user:pw@127.0.0.1:1/",     // credentials
		"ftp://127.0.0.1:21/",             // other scheme
		"http:127.0.0.1:1",                // opaque
		"http://[::ffff:10.0.0.1]:8405/x", // mapped, not loopback
		"%",
	}
	for _, raw := range bad {
		if _, err := parseTarget(raw); err == nil {
			t.Errorf("%s: accepted", raw)
		}
	}
}

func TestRun(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/ok":
			_, _ = w.Write([]byte(strings.Repeat("x", 1<<20))) // longer than maxBody
		case "/redirect":
			http.Redirect(w, r, "/ok", http.StatusFound)
		default:
			w.WriteHeader(http.StatusServiceUnavailable)
		}
	}))
	defer srv.Close()

	cases := []struct {
		args []string
		want int
	}{
		{[]string{srv.URL + "/ok"}, exitOK},
		{[]string{srv.URL + "/down"}, exitFail},
		{[]string{srv.URL + "/redirect"}, exitFail}, // 302 is not followed
		{[]string{"http://127.0.0.1:1/"}, exitFail}, // nothing listens
		{[]string{"http://192.0.2.1:80/"}, exitArgs},
		{nil, exitArgs},
		{[]string{"a", "b"}, exitArgs},
		{[]string{"--version"}, exitOK},
	}
	for _, c := range cases {
		var out, errOut bytes.Buffer
		if got := run(c.args, &out, &errOut); got != c.want {
			t.Errorf("run(%q) = %d, want %d (stderr %q)", c.args, got, c.want, errOut.String())
		}
	}
}

func TestNoProxyFromEnvironment(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {}))
	defer srv.Close()
	t.Setenv("HTTP_PROXY", "http://192.0.2.1:3128")
	t.Setenv("http_proxy", "http://192.0.2.1:3128")
	var out, errOut bytes.Buffer
	if got := run([]string{srv.URL + "/"}, &out, &errOut); got != exitOK {
		t.Fatalf("proxy from the environment was used: %d %q", got, errOut.String())
	}
}
