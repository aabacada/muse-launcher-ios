package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	box "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/option"
	sbjson "github.com/sagernet/sing/common/json"
)

var (
	coreMu       sync.Mutex
	coreInstance *box.Box
	testStartMu  sync.Mutex
)

func newCoreContext() context.Context {
	return include.Context(context.Background())
}

func parseBoxOptions(ctx context.Context, configJSON string) (option.Options, error) {
	return sbjson.UnmarshalExtendedContext[option.Options](ctx, []byte(configJSON))
}

func validateConfig(configJSON string) error {
	trimmed := strings.TrimSpace(configJSON)
	if trimmed == "" {
		return fmt.Errorf("empty sing-box config")
	}
	ctx := newCoreContext()
	opts, err := parseBoxOptions(ctx, trimmed)
	if err != nil {
		return fmt.Errorf("parse config: %w", err)
	}
	inst, err := box.New(box.Options{
		Context: ctx,
		Options: opts,
	})
	if err != nil {
		return fmt.Errorf("init box: %w", err)
	}
	_ = inst.Close()
	return nil
}

func startCore(configJSON string) error {
	coreMu.Lock()
	defer coreMu.Unlock()

	if coreInstance != nil {
		_ = coreInstance.Close()
		coreInstance = nil
	}

	ctx := newCoreContext()
	opts, err := parseBoxOptions(ctx, strings.TrimSpace(configJSON))
	if err != nil {
		return fmt.Errorf("parse config: %w", err)
	}
	inst, err := box.New(box.Options{
		Context: ctx,
		Options: opts,
	})
	if err != nil {
		return fmt.Errorf("init box: %w", err)
	}
	if err := inst.Start(); err != nil {
		_ = inst.Close()
		return fmt.Errorf("start box: %w", err)
	}
	coreInstance = inst
	return nil
}

func stopCore() {
	coreMu.Lock()
	defer coreMu.Unlock()
	if coreInstance != nil {
		_ = coreInstance.Close()
		coreInstance = nil
	}
}

func isCoreRunning() bool {
	coreMu.Lock()
	defer coreMu.Unlock()
	return coreInstance != nil
}

type testResult struct {
	Success   bool   `json:"success"`
	LatencyMs int    `json:"latencyMs"`
	IP        string `json:"ip,omitempty"`
	Country   string `json:"country,omitempty"`
	Error     string `json:"error,omitempty"`
}

func marshalTestResult(r testResult) string {
	b, _ := json.Marshal(r)
	return string(b)
}

func pickFreeLocalPort() (int, error) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return 0, err
	}
	port := ln.Addr().(*net.TCPAddr).Port
	_ = ln.Close()
	return port, nil
}

func testSingleOutbound(outboundJSON string, timeoutMs int) string {
	if timeoutMs <= 0 {
		timeoutMs = 10000
	}
	trimmed := strings.TrimSpace(outboundJSON)
	if trimmed == "" {
		return marshalTestResult(testResult{Success: false, Error: "empty outbound JSON"})
	}

	var ob map[string]any
	if err := json.Unmarshal([]byte(trimmed), &ob); err != nil {
		return marshalTestResult(testResult{Success: false, Error: "invalid outbound JSON: " + err.Error()})
	}
	ob["tag"] = "test-out"

	// Serialize ephemeral port allocation + listener bind across concurrent probes,
	// releasing the lock immediately before network probing runs in parallel.
	testStartMu.Lock()
	port, err := pickFreeLocalPort()
	if err != nil {
		testStartMu.Unlock()
		return marshalTestResult(testResult{Success: false, Error: "allocate local port: " + err.Error()})
	}

	cfg := map[string]any{
		"log": map[string]any{
			"level": "error",
		},
		"dns": map[string]any{
			"servers": []map[string]any{
				{"type": "local", "tag": "dns-local"},
			},
		},
		"inbounds": []map[string]any{
			{
				"type":        "mixed",
				"tag":         "test-in",
				"listen":      "127.0.0.1",
				"listen_port": port,
			},
		},
		"outbounds": []map[string]any{ob},
		"route": map[string]any{
			"default_domain_resolver": "dns-local",
			"final":                   "test-out",
		},
	}

	cfgBytes, err := json.Marshal(cfg)
	if err != nil {
		testStartMu.Unlock()
		return marshalTestResult(testResult{Success: false, Error: err.Error()})
	}

	ctx := newCoreContext()
	opts, err := parseBoxOptions(ctx, string(cfgBytes))
	if err != nil {
		testStartMu.Unlock()
		return marshalTestResult(testResult{Success: false, Error: "parse test config: " + err.Error()})
	}
	inst, err := box.New(box.Options{
		Context: ctx,
		Options: opts,
	})
	if err != nil {
		testStartMu.Unlock()
		return marshalTestResult(testResult{Success: false, Error: "init test core: " + err.Error()})
	}
	if err := inst.Start(); err != nil {
		testStartMu.Unlock()
		_ = inst.Close()
		return marshalTestResult(testResult{Success: false, Error: "start test core: " + err.Error()})
	}
	testStartMu.Unlock()
	defer inst.Close()

	proxyURL, _ := url.Parse(fmt.Sprintf("http://127.0.0.1:%d", port))
	transport := &http.Transport{
		Proxy:             http.ProxyURL(proxyURL),
		DisableKeepAlives: true,
	}
	defer transport.CloseIdleConnections()

	client := &http.Client{
		Transport: transport,
		Timeout:   time.Duration(timeoutMs) * time.Millisecond,
	}

	endpoints := []string{
		"https://ipwho.is/",
		"http://ip-api.com/json/?fields=status,query,country",
	}

	start := time.Now()
	lastErr := "connection failed"
	for _, ep := range endpoints {
		resp, err := client.Get(ep)
		if err != nil {
			lastErr = err.Error()
			continue
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, 16384))
		_ = resp.Body.Close()
		latency := int(time.Since(start).Milliseconds())
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			lastErr = fmt.Sprintf("HTTP %d", resp.StatusCode)
			continue
		}
		if readErr == nil {
			ip, country := parseExitIP(body)
			if ip != "" {
				return marshalTestResult(testResult{
					Success:   true,
					LatencyMs: latency,
					IP:        ip,
					Country:   country,
				})
			}
		}
		return marshalTestResult(testResult{
			Success:   true,
			LatencyMs: latency,
		})
	}

	return marshalTestResult(testResult{
		Success:   false,
		LatencyMs: int(time.Since(start).Milliseconds()),
		Error:     lastErr,
	})
}

func parseExitIP(body []byte) (string, string) {
	var m map[string]any
	if err := json.Unmarshal(body, &m); err != nil {
		return "", ""
	}
	if ok, exists := m["success"].(bool); exists && !ok {
		return "", ""
	}
	if st, exists := m["status"].(string); exists && st != "success" {
		return "", ""
	}
	ip, _ := m["ip"].(string)
	if strings.TrimSpace(ip) == "" {
		ip, _ = m["query"].(string)
	}
	country, _ := m["country"].(string)
	return strings.TrimSpace(ip), strings.TrimSpace(country)
}
