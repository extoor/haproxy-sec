// Command healthcheck is the container health check of the image: an HTTP GET of one URL on a loopback address,
// exit code 0 for a 2xx answer, 1 otherwise, 2 for bad usage. The image has no shell and no other tools; this one
// only talks to loopback (127.0.0.0/8, ::1), so it is of no use for reaching anything outside the container.
//
//	healthcheck http://127.0.0.1:8405/healthz
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"os"
	"time"
)

// version is set at build time (-ldflags "-X main.version=…").
var version = "dev"

const (
	timeout  = 3 * time.Second // below Docker's health check timeout
	maxBody  = 64 << 10        // read at most this much of the answer, then close
	exitOK   = 0
	exitFail = 1
	exitArgs = 2
)

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

func run(args []string, stdout, stderr io.Writer) int {
	if len(args) == 1 && args[0] == "--version" {
		fmt.Fprintln(stdout, "healthcheck", version)
		return exitOK
	}
	if len(args) != 1 {
		fmt.Fprintln(stderr, "usage: healthcheck http://<loopback address>:<port>/<path>")
		return exitArgs
	}
	target, err := parseTarget(args[0])
	if err != nil {
		fmt.Fprintln(stderr, "healthcheck:", err)
		return exitArgs
	}
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	status, err := get(ctx, target)
	if err != nil {
		fmt.Fprintln(stderr, "healthcheck:", err)
		return exitFail
	}
	if status < 200 || status > 299 {
		fmt.Fprintf(stderr, "healthcheck: %s answered %d\n", target, status)
		return exitFail
	}
	return exitOK
}

// parseTarget accepts only http:// URLs whose host is a loopback IP literal with an explicit port.
func parseTarget(raw string) (*url.URL, error) {
	u, err := url.Parse(raw)
	if err != nil {
		return nil, fmt.Errorf("bad URL: %w", err)
	}
	if u.Scheme != "http" || u.User != nil || u.Opaque != "" {
		return nil, errors.New("only plain http://host:port/path URLs")
	}
	addr, err := netip.ParseAddr(u.Hostname())
	if err != nil || !addr.Unmap().IsLoopback() {
		return nil, fmt.Errorf("host %q is not a loopback address", u.Hostname())
	}
	if u.Port() == "" {
		return nil, errors.New("the port is required")
	}
	return u, nil
}

// get makes one request and returns the status code. No proxy from the environment, no redirects, no keep-alive,
// and the dialer connects only to the address already checked (the host is an IP literal: no name lookup).
func get(ctx context.Context, target *url.URL) (int, error) {
	dialer := &net.Dialer{Timeout: timeout}
	client := &http.Client{
		Transport: &http.Transport{
			Proxy:             nil,
			DialContext:       dialer.DialContext,
			DisableKeepAlives: true,
		},
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, target.String(), nil)
	if err != nil {
		return 0, err
	}
	req.Header.Set("User-Agent", "healthcheck/"+version)
	resp, err := client.Do(req)
	if err != nil {
		return 0, err
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, maxBody))
	return resp.StatusCode, nil
}
