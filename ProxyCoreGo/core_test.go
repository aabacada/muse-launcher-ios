package main

import (
	"testing"
)

func TestValidateMultiAccountFailClosedConfig(t *testing.T) {
	cfg := `{
		"log": { "level": "warn" },
		"dns": {
			"servers": [{ "type": "local", "tag": "dns-local" }]
		},
		"inbounds": [
			{
				"type": "mixed",
				"tag": "mixed-in",
				"listen": "127.0.0.1",
				"listen_port": 18080,
				"users": [
					{ "username": "acct_1", "password": "secret" },
					{ "username": "acct_2", "password": "secret" },
					{ "username": "acct_3", "password": "secret" }
				]
			}
		],
		"outbounds": [
			{
				"type": "vless",
				"tag": "out_1",
				"server": "example.com",
				"server_port": 443,
				"uuid": "11111111-1111-1111-1111-111111111111",
				"flow": "xtls-rprx-vision",
				"tls": {
					"enabled": true,
					"server_name": "www.microsoft.com",
					"utls": { "enabled": true, "fingerprint": "chrome" },
					"reality": {
						"enabled": true,
						"public_key": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
						"short_id": "0123abcd"
					}
				}
			},
			{
				"type": "anytls",
				"tag": "out_2",
				"server": "any.example.com",
				"server_port": 443,
				"password": "secret-anytls-password",
				"idle_session_check_interval": "30s",
				"idle_session_timeout": "30s",
				"min_idle_session": 2,
				"tls": {
					"enabled": true,
					"server_name": "any.example.com",
					"utls": { "enabled": true, "fingerprint": "chrome" }
				}
			},
			{
				"type": "trojan",
				"tag": "out_3",
				"server": "tr.example.com",
				"server_port": 443,
				"password": "secret-trojan-password",
				"tls": {
					"enabled": true,
					"server_name": "tr.example.com",
					"utls": { "enabled": true, "fingerprint": "chrome" }
				},
				"transport": {
					"type": "grpc",
					"service_name": "grpc-svc"
				}
			}
		],
		"route": {
			"default_domain_resolver": "dns-local",
			"rules": [
				{ "inbound": ["mixed-in"], "auth_user": ["acct_1"], "action": "route", "outbound": "out_1" },
				{ "inbound": ["mixed-in"], "auth_user": ["acct_2"], "action": "route", "outbound": "out_2" },
				{ "inbound": ["mixed-in"], "auth_user": ["acct_3"], "action": "route", "outbound": "out_3" },
				{ "inbound": ["mixed-in"], "action": "reject" }
			]
		}
	}`
	if err := validateConfig(cfg); err != nil {
		t.Fatalf("expected valid multi-account config, got error: %v", err)
	}
}

func TestValidateAdditionalProtocols(t *testing.T) {
	protocols := map[string]string{
		"vless-ws": `{
			"type": "vless", "tag": "out", "server": "ws.example.com", "server_port": 443,
			"uuid": "22222222-2222-2222-2222-222222222222",
			"tls": { "enabled": true, "server_name": "ws.example.com", "utls": { "enabled": true, "fingerprint": "chrome" } },
			"transport": { "type": "ws", "path": "/ws", "headers": { "Host": "ws.example.com" } }
		}`,
		"vless-ws-earlydata": `{
			"type": "vless", "tag": "out", "server": "cf.example.com", "server_port": 443,
			"uuid": "474b1c2e-3f4a-4574-8b2f-112233445566",
			"tls": { "enabled": true, "server_name": "cf.example.com", "utls": { "enabled": true, "fingerprint": "chrome" } },
			"transport": { "type": "ws", "path": "/", "headers": { "Host": "cf.example.com" }, "max_early_data": 2048, "early_data_header_name": "Sec-WebSocket-Protocol" }
		}`,
		"trojan-ws": `{
			"type": "trojan", "tag": "out", "server": "fhl-direct-us.onrender.com", "server_port": 443,
			"password": "secret-trojan-password",
			"tls": { "enabled": true, "server_name": "fhl-direct-us.onrender.com", "utls": { "enabled": true, "fingerprint": "chrome" } },
			"transport": { "type": "ws", "path": "/ws", "headers": { "Host": "fhl-direct-us.onrender.com" } }
		}`,
		"shadowsocks": `{
			"type": "shadowsocks", "tag": "out", "server": "ss.example.com", "server_port": 8388,
			"method": "2022-blake3-aes-128-gcm", "password": "AAAAAAAAAAAAAAAAAAAAAA=="
		}`,
		"vmess": `{
			"type": "vmess", "tag": "out", "server": "vm.example.com", "server_port": 443,
			"uuid": "33333333-3333-3333-3333-333333333333", "security": "auto", "alter_id": 0,
			"tls": { "enabled": true, "server_name": "vm.example.com" },
			"transport": { "type": "ws", "path": "/vm" }
		}`,
		"hysteria2": `{
			"type": "hysteria2", "tag": "out", "server": "hy.example.com", "server_port": 443,
			"password": "hy2-password",
			"obfs": { "type": "salamander", "password": "obfs-password" },
			"tls": { "enabled": true, "server_name": "hy.example.com", "alpn": ["h3"] }
		}`,
		"tuic": `{
			"type": "tuic", "tag": "out", "server": "tuic.example.com", "server_port": 443,
			"uuid": "44444444-4444-4444-4444-444444444444", "password": "tuic-password",
			"congestion_control": "bbr", "udp_relay_mode": "native",
			"tls": { "enabled": true, "server_name": "tuic.example.com", "alpn": ["h3"] }
		}`,
	}
	for name, ob := range protocols {
		t.Run(name, func(t *testing.T) {
			cfg := `{"log":{"level":"error"},"dns":{"servers":[{"type":"local","tag":"dns-local"}]},"outbounds":[` + ob + `],"route":{"default_domain_resolver":"dns-local","final":"out"}}`
			if err := validateConfig(cfg); err != nil {
				t.Fatalf("%s failed validation: %v", name, err)
			}
		})
	}
}

func TestValidateRejectsInvalidJSON(t *testing.T) {
	if err := validateConfig(`{not-json`); err == nil {
		t.Fatal("expected error for invalid JSON")
	}
}
