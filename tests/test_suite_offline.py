#!/usr/bin/env python3
"""
Offline verification suite for F50Pro-Suite across all five modules:
  - scripts/ (isolated OpenWrt sandbox execution of f50pro-net-optimize.sh + Ruby hook)
  - web/     (Ruby overwrite hook behavioral parity + shell syntax)
  - ios/     (Swift 6 parse check across all 14 files + real Foundation execution of ProxyConfigImporter + Info.plist lint)
  - android/ (Manifest/Kotlin/Bridge static contract & multi-screen/orientation audit)
  - prompts/ & repo-wide hygiene (all 5 pitfalls covered, zero sensitive words/credentials)
"""
import os
import re
import stat
import shutil
import tempfile
import unittest
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

FIXTURE_YAML = """mixed-port: 7890
dns:
  enable: true
  default-nameserver:
    - 8.8.8.8
  fallback:
    - https://doh.dns.sb/dns-query
    - https://1.1.1.1/dns-query
  nameserver:
    - https://doh.dns.sb/dns-query
    - https://dns.alidns.com/dns-query
proxies:
  - name: "官网地址：example.com"
    type: ss
    server: 0.0.0.0
    port: 443
    cipher: aes-128-gcm
    password: "x"
  - name: "剩余流量：88GB"
    type: vmess
    server: 127.0.0.1
    port: 443
    uuid: "00000000-0000-0000-0000-000000000001"
  - name: "本地提示"
    type: trojan
    server: LocalHost
    port: 443
    password: "x"
  - name: "回环6"
    type: trojan
    server: "::1"
    port: 443
    password: "x"
  - name: "日本专线-01"
    type: trojan
    server: jp.example.com
    port: 443
    password: "secret"
  - name: "新加坡-02"
    type: trojan
    server: sg.example.com
    port: 443
    password: "secret"
proxy-groups:
  - name: "出口选择"
    type: select
    proxies:
      - "♻️ 自动测速"
      - "官网地址：example.com"
      - "剩余流量：88GB"
      - "日本专线-01"
      - "新加坡-02"
  - name: "♻️ 自动测速"
    type: url-test
    url: http://www.gstatic.com/generate_204
    interval: 86400
    proxies:
      - "官网地址：example.com"
      - "本地提示"
      - "回环6"
      - "日本专线-01"
      - "新加坡-02"
rules:
  - MATCH,出口选择
"""


def run_cmd(cmd, timeout=30, **kwargs):
    return subprocess.run(cmd, text=True, capture_output=True, timeout=timeout, **kwargs)


class TestScriptsAndRubyHook(unittest.TestCase):
    def test_shell_scripts_syntax(self):
        sh_files = [
            ("sh", ROOT / "scripts" / "f50pro-net-optimize.sh"),
            ("sh", ROOT / "scripts" / "install.sh"),
            ("bash", ROOT / "scripts" / "run-optimize-from-pc.sh"),
            ("bash", ROOT / "web" / "scripts" / "deploy-to-f50.sh"),
            ("bash", ROOT / "web" / "scripts" / "uninstall-from-f50.sh"),
        ]
        for shell, path in sh_files:
            res = run_cmd([shell, "-n", str(path)])
            self.assertEqual(res.returncode, 0, f"{shell} -n failed for {path}: {res.stderr}")

    def test_install_scripts_mirror_validation_3way_and_ascii_ps1(self):
        install_sh = ROOT / "scripts" / "install.sh"

        # 1. Piped --help execution (matches `curl ... | sh -s -- --help`)
        sh_text = install_sh.read_text(encoding="utf-8")
        help_res = run_cmd(["sh", "-s", "--", "--help"], input=sh_text)
        self.assertEqual(help_res.returncode, 0, help_res.stderr)
        self.assertIn("--mirror", help_res.stdout)
        self.assertIn("--proxy", help_res.stdout)

        # 2. Reject shell metacharacters, spaces, bare github.com, and missing option values
        bad_invocations = [
            ["--mirror", "https://ghfast.top/;id", "--check-only"],
            ["--mirror", "https://ghfast.top/ bad", "--check-only"],
            ["--mirror", "https://ghfast.top/$(id)", "--check-only"],
            ["--mirror", "https://github.com/qq2519157/f50pro-suite", "--check-only"],
            ["--mirror", "notahost", "--check-only"],
            ["--proxy", "http://127.0.0.1:7890;id", "--check-only"],
            ["--host", "192.168.77.1;id", "--check-only"],
            ["--mirror"],
            ["--proxy"],
        ]
        for args in bad_invocations:
            r = run_cmd(["sh", str(install_sh), *args])
            self.assertNotEqual(r.returncode, 0, f"Expected failure for install.sh {args}, got stdout={r.stdout}")

        # 3. Mock curl in PATH to test mirror normalization (BSD sed safe!) + 3-way probe in --check-only
        with tempfile.TemporaryDirectory(prefix="f50inst_test_") as td:
            td_path = Path(td)
            bin_dir = td_path / "bin"
            bin_dir.mkdir()
            mode_file = td_path / "mode.txt"
            curl_mock = bin_dir / "curl"
            curl_mock.write_text(
                f"""#!/usr/bin/env python3
import sys
from pathlib import Path
args = sys.argv[1:]
mode = Path({str(mode_file)!r}).read_text().strip()
url = args[-1]
out_file = None
write_out = None
for i, a in enumerate(args):
    if a == "-o" and i + 1 < len(args):
        out_file = args[i + 1]
    elif a == "-w" and i + 1 < len(args):
        write_out = args[i + 1]

def finish(body, eff_url=url, rc=0):
    if out_file:
        Path(out_file).write_text(body, encoding="utf-8")
    if write_out == "%{{url_effective}}":
        sys.stdout.write(eff_url)
    sys.exit(rc)

if mode == "mirror_redirect":
    if url.startswith("https://ghfast.top/https://github.com/"):
        finish("<html>ok</html>", "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/tag/v1.9.8", 0)
    finish("", url, 22)
elif mode == "api_fallback":
    if url.startswith("https://ghfast.top/"):
        finish("", url, 22)
    if "api.github.com" in url:
        finish('{{"tag_name":"v2.0.1"}}', url, 0)
    finish("", url, 22)
elif mode == "all_404":
    finish("", url, 22)
""",
                encoding="utf-8",
            )
            curl_mock.chmod(0o755)
            env = os.environ.copy()
            env["PATH"] = f"{bin_dir}:{env['PATH']}"

            # Mirror tail stripping + Path 2 redirect extraction
            mode_file.write_text("mirror_redirect", encoding="utf-8")
            r1 = run_cmd([
                "sh", str(install_sh),
                "--mirror", "ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/latest",
                "--check-only",
            ], env=env)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertIn("Resolved release: v1.9.8", r1.stdout)
            self.assertIn("https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/tag/v1.9.8", r1.stdout)

            # Path 3 API metadata fallback still wraps download URL with mirror
            mode_file.write_text("api_fallback", encoding="utf-8")
            r2 = run_cmd([
                "sh", str(install_sh),
                "--mirror", "https://ghfast.top",
                "--proxy", "http://127.0.0.1:7890",
                "--check-only",
            ], env=env)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertIn("Resolved release: v2.0.1", r2.stdout)
            self.assertIn("https://ghfast.top/https://raw.githubusercontent.com/qq2519157/f50pro-suite/v2.0.1/web/www/", r2.stdout)

            # 404 / no release falls back gracefully to main branch
            mode_file.write_text("all_404", encoding="utf-8")
            r3 = run_cmd(["sh", str(install_sh), "--check-only"], env=env)
            self.assertEqual(r3.returncode, 0, r3.stderr)
            self.assertIn("fallback ref: main", r3.stdout)

        # 4. Windows PowerShell scripts MUST be 100% pure ASCII with ZERO UTF-8 BOM + TLS 1.2 + Proxy + LiteralPath
        for ps_path in [ROOT / "scripts" / "install.ps1", ROOT / "web" / "scripts" / "deploy-to-f50.ps1"]:
            raw = ps_path.read_bytes()
            self.assertFalse(raw.startswith(b"\xef\xbb\xbf"), f"{ps_path} must NOT have a UTF-8 BOM")
            non_ascii = [(i, b) for i, b in enumerate(raw) if b >= 128]
            self.assertFalse(non_ascii, f"{ps_path} must be pure ASCII for Windows PS 5.1 CP936 compatibility; found {non_ascii[:5]}")
            txt = raw.decode("ascii")
            self.assertIn("Tls12", txt, f"{ps_path} missing TLS 1.2 setup")
            self.assertIn("-LiteralPath", txt, f"{ps_path} should use -LiteralPath")
            self.assertIn("/www/f50/.staging", txt, f"{ps_path} should stage atomically to preserve router files")
            self.assertIn("/tmp/f50-www-prev", txt, f"{ps_path} should back up previous /www/f50 before swapping")

        inst_ps = (ROOT / "scripts" / "install.ps1").read_text(encoding="ascii")
        for sym in ["Normalize-Mirror", "Resolve-LatestVersion", "WebProxy", "Wrap-Url", "f50pro-optimize-backup"]:
            self.assertIn(sym, inst_ps, f"scripts/install.ps1 missing {sym}")

    def test_optimizer_sandbox_check_apply_hook_rollback(self):
        with tempfile.TemporaryDirectory(prefix="f50opt_test_") as td:
            td_path = Path(td)
            bin_dir = td_path / "bin"
            bin_dir.mkdir()
            uci_db = td_path / "uci.db"
            uci_db.write_text(
                "dhcp.lan.ra=server\n"
                "dhcp.lan.dhcpv6=server\n"
                "dhcp.lan.ndp=relay\n"
                "dhcp.@dnsmasq[0]=dnsmasq\n"
                "dhcp.@dnsmasq[0].filter_aaaa=0\n"
                "openclash.config.enable=1\n"
                "openclash.config.filter_aaaa_dns=0\n"
                "openclash.config.china_ip_route=0\n"
                "openclash.config.enable_meta_sniffer=0\n"
                "openclash.config.enable_meta_sniffer_pure_ip=0\n"
                "openclash.config.enable_tcp_concurrent=0\n"
                "openclash.config.enable_unified_delay=0\n"
                "openclash.config.auto_update=0\n",
                encoding="utf-8",
            )

            # Mock uci backed by a simple key=value file
            uci_mock = bin_dir / "uci"
            uci_mock.write_text(
                f"""#!/usr/bin/env python3
import sys
from pathlib import Path
db_path = Path({str(uci_db)!r})
args = [a for a in sys.argv[1:] if a != "-q"]
data = {{}}
for line in db_path.read_text().splitlines():
    if "=" in line:
        k, v = line.split("=", 1)
        data[k] = v
if not args:
    sys.exit(1)
cmd = args[0]
if cmd == "get":
    key = args[1]
    if key in data:
        print(data[key])
        sys.exit(0)
    sys.exit(1)
elif cmd == "set":
    k, v = args[1].split("=", 1)
    data[k] = v
    db_path.write_text("\\n".join(f"{{kk}}={{vv}}" for kk, vv in data.items()) + "\\n")
    sys.exit(0)
elif cmd == "commit":
    sys.exit(0)
""",
                encoding="utf-8",
            )
            uci_mock.chmod(uci_mock.stat().st_mode | stat.S_IXUSR)

            # Mock ubus simulating built-in SIM 0 active initially
            active_card_file = td_path / "active_card.txt"
            active_card_file.write_text("0", encoding="utf-8")
            ubus_mock = bin_dir / "ubus"
            ubus_mock.write_text(
                f"""#!/bin/sh
if [ "$1" = "list" ]; then
  echo "f50pro-keys"
  exit 0
fi
if [ "$1" = "call" ] && [ "$2" = "f50pro-keys" ]; then
  card="$(cat {str(active_card_file)})"
  echo '{{"live":{{"active_card":'"$card"'}}}}'
  exit 0
fi
""",
                encoding="utf-8",
            )
            ubus_mock.chmod(ubus_mock.stat().st_mode | stat.S_IXUSR)

            release_file = td_path / "openwrt_release"
            release_file.write_text("DISTRIB_ID='OpenWrt'\n", encoding="utf-8")
            model_file = td_path / "model"
            model_file.write_text("ZTE F50 Pro\n", encoding="utf-8")
            dhcp_cfg = td_path / "dhcp"
            dhcp_cfg.write_text("config dhcp 'lan'\n\toption ra 'server'\n", encoding="utf-8")
            oc_cfg = td_path / "openclash"
            oc_cfg.write_text("config openclash 'config'\n\toption enable '1'\n", encoding="utf-8")
            oc_init = td_path / "init_openclash"
            oc_init.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            oc_init.chmod(0o755)
            hook_path = td_path / "custom" / "openclash_custom_overwrite.sh"
            backup_dir = td_path / "backup"
            marker_file = td_path / "openclash.change"
            marker_file.write_text("stale\n", encoding="utf-8")

            env = os.environ.copy()
            env["PATH"] = f"{bin_dir}:{env['PATH']}"
            env["F50_OPT_BACKUP_DIR"] = str(backup_dir)
            env["F50_OPT_HOOK_PATH"] = str(hook_path)
            env["F50_OPT_RELEASE_FILE"] = str(release_file)
            env["F50_OPT_OPENCLASH_CFG"] = str(oc_cfg)
            env["F50_OPT_OPENCLASH_INIT"] = str(oc_init)
            env["F50_OPT_DHCP_CFG"] = str(dhcp_cfg)
            env["F50_OPT_CHANGE_MARKER"] = str(marker_file)
            env["F50_OPT_MODEL_FILE"] = str(model_file)

            script = str(ROOT / "scripts" / "f50pro-net-optimize.sh")

            # 1. Read-only --check should detect all issues including SIM 0 & stale marker
            chk1 = run_cmd(["sh", script, "--check"], env=env)
            self.assertEqual(chk1.returncode, 0, chk1.stderr)
            self.assertIn("外置 SIM 1（卡 4）", chk1.stdout)
            self.assertIn("LAN IPv6 仍在广播", chk1.stdout)
            self.assertIn("openclash.change", chk1.stdout)
            self.assertTrue(marker_file.exists(), "--check must remain strictly read-only")

            # 2. Apply with --no-restart
            ap = run_cmd(["sh", script, "--no-restart"], env=env)
            self.assertEqual(ap.returncode, 0, ap.stderr)
            self.assertFalse(marker_file.exists(), "apply must remove /tmp/openclash.change")
            self.assertTrue(hook_path.exists() and os.access(hook_path, os.X_OK))
            self.assertTrue((backup_dir / ".backup_complete").exists())

            # 3. Execute the installed Ruby overwrite hook on fixture YAML
            yaml_file = td_path / "test.yaml"
            yaml_file.write_text(FIXTURE_YAML, encoding="utf-8")
            hk = run_cmd([str(hook_path), str(yaml_file)])
            self.assertEqual(hk.returncode, 0, hk.stderr)
            out_yaml = yaml_file.read_text(encoding="utf-8")
            self.assertIn("223.5.5.5", out_yaml)
            self.assertIn("119.29.29.29", out_yaml)
            self.assertIn("respect-rules: true", out_yaml)
            self.assertNotIn("doh.dns.sb", out_yaml)
            self.assertNotIn("0.0.0.0", out_yaml)
            self.assertNotIn("127.0.0.1", out_yaml)
            self.assertNotIn("官网地址", out_yaml)
            self.assertNotIn("剩余流量", out_yaml)
            self.assertNotIn("本地提示", out_yaml)
            self.assertNotIn("回环6", out_yaml)
            self.assertIn("日本专线-01", out_yaml)
            self.assertIn("新加坡-02", out_yaml)
            self.assertIn("interval: 300", out_yaml)
            self.assertIn("lazy: true", out_yaml)
            self.assertIn("tolerance: 80", out_yaml)

            # 4. After switching to card 4, --check should report 0 issues
            active_card_file.write_text("4", encoding="utf-8")
            chk2 = run_cmd(["sh", script, "--check"], env=env)
            self.assertEqual(chk2.returncode, 0, chk2.stderr)
            self.assertIn("全部检测项均已处于最佳状态", chk2.stdout)

            # 5. Rollback restores originals & removes hook
            rb = run_cmd(["sh", script, "--rollback", "--no-restart"], env=env)
            self.assertEqual(rb.returncode, 0, rb.stderr)
            self.assertFalse(hook_path.exists())

    def test_web_and_ios_embedded_hooks_execute_cleanly_in_ruby(self):
        # Extract hook from web/www/index.html via node to respect JS template escaping
        res_web = run_cmd([
            "node", "-e",
            "const fs=require('fs');const h=fs.readFileSync(process.argv[1],'utf8');"
            "const m=h.match(/const OPENCLASH_OVERWRITE_HOOK_SCRIPT = `([\\s\\S]*?)`;/);"
            "if(!m) process.exit(2); process.stdout.write(eval('`' + m[1] + '`'));",
            str(ROOT / "web" / "www" / "index.html"),
        ])
        self.assertEqual(res_web.returncode, 0, res_web.stderr)
        web_hook = res_web.stdout

        # Extract hook from ios/Sources/Services/F50ProAPIClient.swift
        swift_src = (ROOT / "ios" / "Sources" / "Services" / "F50ProAPIClient.swift").read_text(encoding="utf-8")
        m_ios = re.search(r'static let openClashOverwriteHookScript = """\n([\s\S]*?)\n    """', swift_src)
        self.assertIsNotNone(m_ios, "Missing openClashOverwriteHookScript in F50ProAPIClient.swift")
        ios_hook = "\n".join(line[4:] if line.startswith("    ") else line for line in m_ios.group(1).splitlines())
        ios_hook = ios_hook.replace("\\\\A", "\\A").replace("\\\\[", "\\[").replace("\\\\]", "\\]").replace("\\\\z", "\\z") + "\n"

        for label, hook_body in [("web", web_hook), ("ios", ios_hook)]:
            with tempfile.TemporaryDirectory() as td:
                hp = Path(td) / "hook.sh"
                hp.write_text(hook_body, encoding="utf-8")
                hp.chmod(0o755)
                yf = Path(td) / "cfg.yaml"
                yf.write_text(FIXTURE_YAML, encoding="utf-8")
                r = run_cmd([str(hp), str(yf)])
                self.assertEqual(r.returncode, 0, f"{label} hook failed: {r.stderr}")
                out = yf.read_text(encoding="utf-8")
                self.assertIn("223.5.5.5", out, f"{label} hook missed 223.5.5.5")
                self.assertIn("119.29.29.29", out, f"{label} hook missed 119.29.29.29")
                self.assertNotIn("0.0.0.0", out, f"{label} hook failed to strip 0.0.0.0")
                self.assertNotIn("127.0.0.1", out, f"{label} hook failed to strip 127.0.0.1")
                self.assertNotIn("doh.dns.sb", out, f"{label} hook failed to strip doh.dns.sb")
                self.assertIn("日本专线-01", out)


class TestIOSLightweightStaticAndUnit(unittest.TestCase):
    def test_swift6_parse_all_files_and_plist(self):
        swift_files = sorted(str(p) for p in (ROOT / "ios" / "Sources").rglob("*.swift"))
        self.assertGreaterEqual(len(swift_files), 14)
        res = run_cmd(["swiftc", "-parse", "-swift-version", "6", *swift_files])
        self.assertEqual(res.returncode, 0, f"swiftc -parse failed:\n{res.stderr}")

        plist_path = ROOT / "ios" / "Resources" / "Info.plist"
        pl = run_cmd(["plutil", "-lint", str(plist_path)])
        self.assertEqual(pl.returncode, 0, pl.stderr)
        plist_txt = plist_path.read_text(encoding="utf-8")
        self.assertIn("UIInterfaceOrientationLandscapeLeft", plist_txt)
        self.assertIn("UISupportedInterfaceOrientations~ipad", plist_txt)

    def test_ios_proxy_config_importer_real_execution(self):
        if not shutil.which("swiftc"):
            self.skipTest("swiftc not available")
        importer = ROOT / "ios" / "Sources" / "Services" / "ProxyConfigImporter.swift"
        driver = """
import Foundation

assert(ProxyConfigImporter.isBogusProxyServer("0.0.0.0"))
assert(ProxyConfigImporter.isBogusProxyServer("127.0.0.1"))
assert(ProxyConfigImporter.isBogusProxyServer("127.0.5.9"))
assert(ProxyConfigImporter.isBogusProxyServer("LocalHost"))
assert(ProxyConfigImporter.isBogusProxyServer("[::1]"))
assert(!ProxyConfigImporter.isBogusProxyServer("jp.example.com"))
assert(!ProxyConfigImporter.isBogusProxyServer("1.1.1.1"))

let rawYAML = \"\"\"
mixed-port: 7890
dns:
  enable: true
  default-nameserver:
    - 8.8.8.8
  fallback:
    - https://doh.dns.sb/dns-query
    - https://1.1.1.1/dns-query
proxies:
  - {name: "官网地址：example.com", type: ss, server: 0.0.0.0, port: 443, cipher: aes-128-gcm, password: "x"}
  - name: "剩余流量：88GB"
    type: vmess
    server: 127.0.0.1
    port: 443
    uuid: "00000000-0000-0000-0000-000000000001"
  - {name: "日本专线-01", type: trojan, server: jp.example.com, port: 443, password: "pw"}
proxy-groups:
  - name: "🚀 节点选择"
    type: select
    proxies:
      - "♻️ 自动测速"
      - "官网地址：example.com"
      - "日本专线-01"
  - name: "♻️ 自动测速"
    type: url-test
    interval: 86400
    proxies:
      - "官网地址：example.com"
      - "剩余流量：88GB"
      - "日本专线-01"
rules:
  - MATCH,🚀 节点选择
\"\"\"

let hardened = ProxyConfigImporter.hardenClashYAML(rawYAML)
assert(hardened.removedFakeNodes.count == 2, "Expected 2 fake nodes stripped, got \\(hardened.removedFakeNodes)")
assert(!hardened.yaml.contains("官网地址：example.com"), "Fake flow node remained")
assert(!hardened.yaml.contains("剩余流量：88GB"), "Fake block node remained")
assert(!hardened.yaml.contains("doh.dns.sb"), "doh.dns.sb remained")
assert(hardened.yaml.contains("223.5.5.5"), "Missing 223.5.5.5")
assert(hardened.yaml.contains("119.29.29.29"), "Missing 119.29.29.29")
assert(hardened.yaml.contains("proxy-server-nameserver:"), "Missing proxy-server-nameserver")
assert(hardened.yaml.contains("respect-rules: true"), "Missing respect-rules: true")
assert(hardened.yaml.contains("interval: 300"), "Interval not tightened to 300")
assert(hardened.yaml.contains("lazy: true"), "Missing lazy: true")
assert(hardened.yaml.contains("tolerance: 80"), "Missing tolerance: 80")
assert(hardened.yaml.contains("日本专线-01"), "Real proxy stripped by mistake")

// Test URI import + bogus filtering
let uris = "ss://YWVzLTI1Ni1nY206cGFzcw==@0.0.0.0:443#FakeSS\\ntrojan://pw@sg.example.com:443#RealSG"
let kind = try ProxyConfigImporter.inspect(uris)
if case .parsedNodes(let nodes, _) = kind {
    let built = ProxyConfigImporter.buildMihomoYAML(from: nodes)
    assert(!built.contains("FakeSS"), "FakeSS should be filtered from built YAML")
    assert(built.contains("RealSG"), "RealSG missing from built YAML")
    assert(built.contains("223.5.5.5") && built.contains("119.29.29.29"))
    assert(built.contains("lazy: true"))
} else {
    fatalError("Expected parsedNodes")
}
print("SWIFT_IMPORTER_TESTS_OK")
"""
        with tempfile.TemporaryDirectory() as td:
            main_swift = Path(td) / "main.swift"
            bin_out = Path(td) / "importer_test"
            main_swift.write_text(driver, encoding="utf-8")
            comp = run_cmd(["swiftc", "-swift-version", "6", str(importer), str(main_swift), "-o", str(bin_out)])
            self.assertEqual(comp.returncode, 0, f"Swift importer test compile failed:\n{comp.stderr}")
            exe = run_cmd([str(bin_out)])
            self.assertEqual(exe.returncode, 0, f"Swift importer test failed:\n{exe.stderr}")
            self.assertIn("SWIFT_IMPORTER_TESTS_OK", exe.stdout)

    def test_ios_suite_updater_real_execution(self):
        if not shutil.which("swiftc"):
            self.skipTest("swiftc not available")
        importer = ROOT / "ios" / "Sources" / "Services" / "ProxyConfigImporter.swift"
        driver = """
import Foundation

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let h = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        do {
            let (resp, data) = try h(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}

@main
struct SuiteUpdaterTestRunner {
    static func main() async {
        // 1. Mirror normalization, tail stripping, and injection rejection
        assert(F50SuiteUpdater.validateAndNormalizeMirror("").prefix == "")
        assert(F50SuiteUpdater.validateAndNormalizeMirror("").error == nil)
        assert(F50SuiteUpdater.validateAndNormalizeMirror("ghfast.top").prefix == "https://ghfast.top/")
        assert(F50SuiteUpdater.validateAndNormalizeMirror("https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/latest").prefix == "https://ghfast.top/")
        assert(F50SuiteUpdater.validateAndNormalizeMirror("ghfast.top/https://raw.githubusercontent.com/qq2519157/f50pro-suite/main/scripts/install.sh").prefix == "https://ghfast.top/")
        assert(F50SuiteUpdater.validateAndNormalizeMirror("http://127.0.0.1:8080").prefix == "http://127.0.0.1:8080/")

        for bad in [
            "https://ghfast.top/ foo",
            "https://ghfast.top/';rm -rf /",
            "https://ghfast.top/$(id)",
            "https://ghfast.top/|cat",
            "https://github.com/qq2519157/f50pro-suite",
            "notahost",
        ] {
            assert(F50SuiteUpdater.validateAndNormalizeMirror(bad).error != nil, "Should reject: \\(bad)")
        }

        // 2. SemVer matrix
        assert(F50SuiteUpdater.isVersion("v1.9.1", newerThan: "1.9.0"))
        assert(F50SuiteUpdater.isVersion("v1.10.0", newerThan: "1.9.0"))
        assert(F50SuiteUpdater.isVersion("2.0", newerThan: "1.9.9"))
        assert(!F50SuiteUpdater.isVersion("v1.9.0", newerThan: "1.9.0"))
        assert(!F50SuiteUpdater.isVersion("1.8.9", newerThan: "1.9.0"))
        assert(!F50SuiteUpdater.isVersion("v1.9.0-beta.1", newerThan: "1.9.0"))
        assert(!F50SuiteUpdater.isVersion("invalid", newerThan: "1.9.0"))

        // 3. Safe upgrade command generation
        let cmdDirect = F50SuiteUpdater.buildUpgradeCommand(mirrorRaw: "", routerHost: "192.168.77.1")
        assert(cmdDirect == "curl -fsSL 'https://raw.githubusercontent.com/qq2519157/f50pro-suite/main/scripts/install.sh' | sh -s -- --host '192.168.77.1'")
        let cmdMirror = F50SuiteUpdater.buildUpgradeCommand(mirrorRaw: "ghfast.top", routerHost: "192.168.77.1;id")
        assert(cmdMirror == "curl -fsSL 'https://ghfast.top/https://raw.githubusercontent.com/qq2519157/f50pro-suite/main/scripts/install.sh' | sh -s -- --host '192.168.77.1' --mirror 'https://ghfast.top/'")

        // 4. Async 3-way checkForUpdates via MockURLProtocol
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: cfg)

        // Path 1: direct API
        MockURLProtocol.handler = { req in
            let body = #"{"tag_name":"v2.0.0","html_url":"https://github.com/qq2519157/f50pro-suite/releases/tag/v2.0.0","assets":[{"name":"F50Pro-v2.0.0.ipa","browser_download_url":"https://github.com/qq2519157/f50pro-suite/releases/download/v2.0.0/F50Pro-v2.0.0.ipa"}]}"#.data(using: .utf8)!
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let r1 = await F50SuiteUpdater.checkForUpdates(currentVersion: "1.9.0", mirrorRaw: "", session: session)
        assert(r1.ok && r1.hasUpdate && r1.latestTag == "v2.0.0" && r1.pathUsed == "api")
        assert(r1.downloadURL == "https://github.com/qq2519157/f50pro-suite/releases/download/v2.0.0/F50Pro-v2.0.0.ipa")

        // Path 2: mirror HTML body extraction
        MockURLProtocol.handler = { req in
            let body = #"<html><a href="/qq2519157/f50pro-suite/releases/tag/v1.9.6">v1.9.6</a></html>"#.data(using: .utf8)!
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let r2 = await F50SuiteUpdater.checkForUpdates(currentVersion: "1.9.0", mirrorRaw: "https://ghfast.top/", session: session)
        assert(r2.ok && r2.hasUpdate && r2.latestTag == "v1.9.6" && r2.pathUsed == "mirror-latest")
        assert(r2.downloadURL == "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/tag/v1.9.6")

        // Path 3: mirror fails -> falls back to direct API while STILL wrapping download URL with mirror
        MockURLProtocol.handler = { req in
            if req.url!.absoluteString.hasPrefix("https://ghfast.top/") {
                throw URLError(.timedOut)
            }
            let body = #"{"tag_name":"v2.1.0","html_url":"https://github.com/qq2519157/f50pro-suite/releases/tag/v2.1.0","assets":[{"name":"F50Pro-v2.1.0.ipa","browser_download_url":"https://github.com/qq2519157/f50pro-suite/releases/download/v2.1.0/F50Pro-v2.1.0.ipa"}]}"#.data(using: .utf8)!
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let r3 = await F50SuiteUpdater.checkForUpdates(currentVersion: "1.9.0", mirrorRaw: "https://ghfast.top/", session: session)
        assert(r3.ok && r3.hasUpdate && r3.latestTag == "v2.1.0" && r3.pathUsed == "api-fallback")
        assert(r3.downloadURL == "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/download/v2.1.0/F50Pro-v2.1.0.ipa")

        // Private repo 404 -> quiet ok, no error
        MockURLProtocol.handler = { req in
            return (HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }
        let r404 = await F50SuiteUpdater.checkForUpdates(currentVersion: "1.9.0", mirrorRaw: "", session: session)
        assert(r404.ok && r404.reachedServer && !r404.hasUpdate && r404.error == nil)

        // Offline LAN -> graceful offline=true
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        let rOff = await F50SuiteUpdater.checkForUpdates(currentVersion: "1.9.0", mirrorRaw: "https://ghfast.top/", session: session)
        assert(!rOff.ok && rOff.offline && !rOff.hasUpdate && rOff.pathUsed == "offline")

        session.invalidateAndCancel()
        print("SWIFT_UPDATER_TESTS_OK")
    }
}
"""
        with tempfile.TemporaryDirectory() as td:
            runner_swift = Path(td) / "SuiteUpdaterTestRunner.swift"
            bin_out = Path(td) / "updater_test"
            runner_swift.write_text(driver, encoding="utf-8")
            comp = run_cmd(
                ["swiftc", "-swift-version", "6", "-parse-as-library", str(importer), str(runner_swift), "-o", str(bin_out)],
                timeout=60,
            )
            self.assertEqual(comp.returncode, 0, f"Swift updater test compile failed:\n{comp.stderr}")
            exe = run_cmd([str(bin_out)], timeout=30)
            self.assertEqual(exe.returncode, 0, f"Swift updater test failed:\n{exe.stderr}")
            self.assertIn("SWIFT_UPDATER_TESTS_OK", exe.stdout)


class TestAndroidStaticAndParity(unittest.TestCase):
    def test_manifest_and_kotlin_contracts(self):
        manifest_path = ROOT / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
        tree = ET.parse(manifest_path)
        root = tree.getroot()
        ns = "{http://schemas.android.com/apk/res/android}"
        activities = root.findall(".//activity")
        self.assertTrue(activities)
        cfg = activities[0].attrib.get(f"{ns}configChanges", "")
        for token in ["orientation", "screenSize", "screenLayout", "smallestScreenSize", "uiMode"]:
            self.assertIn(token, cfg, f"AndroidManifest MainActivity missing configChanges token: {token}")

        kt_files = sorted((ROOT / "android" / "app" / "src" / "main" / "java").rglob("*.kt"))
        self.assertGreaterEqual(len(kt_files), 5)
        kt_token_re = re.compile(
            r'"""[\s\S]*?"""|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|/\*[\s\S]*?\*/|//[^\n]*'
        )
        for p in kt_files:
            txt = p.read_text(encoding="utf-8")
            cleaned = kt_token_re.sub("", txt)
            self.assertEqual(cleaned.count("{"), cleaned.count("}"), f"Unbalanced braces in {p}")
            self.assertEqual(cleaned.count("("), cleaned.count(")"), f"Unbalanced parens in {p}")

        main_kt = (ROOT / "android" / "app" / "src" / "main" / "java" / "ing" / "yushu" / "f50pro" / "MainActivity.kt").read_text(encoding="utf-8")
        for sym in ["safeLeftDp", "safeRightDp", "onConfigurationChanged", "onReceivedError", "onRenderProcessGone", "LAYOUT_IN_DISPLAY_CUTOUT_MODE"]:
            self.assertIn(sym, main_kt, f"MainActivity.kt missing {sym}")

        proxy_kt = (ROOT / "android" / "app" / "src" / "main" / "java" / "ing" / "yushu" / "f50pro" / "LocalF50ProxyServer.kt").read_text(encoding="utf-8")
        for sym in ["::ffff:127.", "cookieJar.remove(hostOnly)", "extractHostFromHostPort", "/__check_update__", "UpdateChecker.checkForUpdates"]:
            self.assertIn(sym, proxy_kt, f"LocalF50ProxyServer.kt missing {sym}")

        updater_kt = (ROOT / "android" / "app" / "src" / "main" / "java" / "ing" / "yushu" / "f50pro" / "UpdateChecker.kt").read_text(encoding="utf-8")
        for sym in ["validateAndNormalizeMirror", "isVersionNewer", "extractReleaseTag", "https://ghfast.top/", "api-fallback", "mirror-latest", "isLoopbackHost"]:
            self.assertIn(sym, updater_kt, f"UpdateChecker.kt missing {sym}")

        bridge_kt = (ROOT / "android" / "app" / "src" / "main" / "java" / "ing" / "yushu" / "f50pro" / "F50NativeBridge.kt").read_text(encoding="utf-8")
        bridge_methods = set(re.findall(r"@JavascriptInterface\s+fun\s+(\w+)", bridge_kt))
        for expected_fn in ["getAppVersionName", "getUpdateMirror", "setUpdateMirror"]:
            self.assertIn(expected_fn, bridge_methods, f"F50NativeBridge.kt missing @JavascriptInterface {expected_fn}")
        js_calls = set()
        for js_name in ["android-pre.js", "android-post.js"]:
            js_txt = (ROOT / "android" / "app" / "src" / "main" / "assets" / "web" / js_name).read_text(encoding="utf-8")
            js_calls.update(re.findall(r"(?:F50Native|Native)\.(\w+)\s*\(", js_txt))
        missing = js_calls - bridge_methods
        self.assertFalse(missing, f"JS calls missing @JavascriptInterface in F50NativeBridge.kt: {missing}")


class TestPromptsAndRepoHygiene(unittest.TestCase):
    def test_prompts_cover_all_5_pitfalls_with_zero_sensitive_words(self):
        txt = (ROOT / "prompts" / "ai-flash-prompts.md").read_text(encoding="utf-8")
        for required in ["外置 SIM 1", "dhcpv6", "filter_aaaa", "223.5.5.5", "119.29.29.29", "0.0.0.0", "127.0.0.1", "/tmp/openclash.change"]:
            self.assertIn(required, txt, f"prompts/ai-flash-prompts.md missing pitfall coverage: {required}")
        for banned in ["翻墙", "科学上网", "梯子", "机场", "小火箭"]:
            self.assertNotIn(banned, txt, f"prompts/ai-flash-prompts.md contains sensitive word: {banned}")

    def test_zero_secret_or_personal_path_leaks(self):
        scan_exts = {".html", ".js", ".mjs", ".py", ".sh", ".ps1", ".swift", ".kt", ".md", ".json", ".xml", ".plist"}
        forbidden_patterns = [
            re.compile(r"/Users/xiaoyubot"),
            re.compile(r"BEGIN (?:RSA|OPENSSH|EC|PRIVATE) KEY"),
            re.compile(r"BWG-144-920099|BANDWAGON2", re.I),
        ]
        for p in ROOT.rglob("*"):
            if not p.is_file() or p.suffix not in scan_exts:
                continue
            if any(part in {".git", "build", ".gradle", "DerivedData"} for part in p.parts):
                continue
            if p.resolve() == Path(__file__).resolve():
                continue
            text = p.read_text(encoding="utf-8", errors="ignore")
            for pat in forbidden_patterns:
                self.assertIsNone(pat.search(text), f"Sensitive pattern {pat.pattern} found in {p}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
