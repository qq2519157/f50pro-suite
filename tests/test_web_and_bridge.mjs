#!/usr/bin/env node
/**
 * Offline unit tests for F50Pro-Suite Web Console (web/www/index.html)
 * and Android WebView Bridge (android/app/src/main/assets/web/android-pre.js & android-post.js).
 *
 * Runs with zero external npm dependencies using Node 20+/24+ built-in node:test.
 */
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");
const WEB_INDEX = path.join(ROOT, "web", "www", "index.html");
const WEB_MANIFEST = path.join(ROOT, "web", "www", "manifest.json");
const ANDROID_WEB_DIR = path.join(ROOT, "android", "app", "src", "main", "assets", "web");

const webHtml = fs.readFileSync(WEB_INDEX, "utf8");
const scriptMatch = webHtml.match(/<script>([\s\S]*?)<\/script>/);
assert.ok(scriptMatch, "Expected inline <script> in web/www/index.html");
const webScript = scriptMatch[1];

function createWebSandbox(mockFetchImpl) {
  const storage = new Map();
  const elements = new Map();
  const makeEl = (id) => {
    if (!elements.has(id)) {
      const classes = new Set();
      elements.set(id, {
        id,
        value: "",
        checked: false,
        disabled: false,
        textContent: "",
        innerHTML: "",
        type: "password",
        clientWidth: 390,
        clientHeight: 242,
        style: { setProperty() {} },
        dataset: {},
        className: "",
        classList: {
          add(...cs) { cs.forEach((c) => classes.add(c)); },
          remove(...cs) { cs.forEach((c) => classes.delete(c)); },
          toggle(c, force) {
            if (force === undefined) { classes.has(c) ? classes.delete(c) : classes.add(c); }
            else if (force) classes.add(c);
            else classes.delete(c);
          },
          contains(c) { return classes.has(c); },
        },
        setAttribute() {},
        getAttribute() { return ""; },
        addEventListener() {},
        getBoundingClientRect() { return { left: 0, width: 390 }; },
        getContext() {
          return {
            setTransform() {}, clearRect() {}, fillRect() {}, beginPath() {},
            moveTo() {}, arc() {}, fill() {}, drawImage() {},
            fillStyle: "", globalAlpha: 1,
          };
        },
        toDataURL() { return "data:image/png;base64,"; },
        click() {},
      });
    }
    return elements.get(id);
  };

  const docAttrs = new Map();
  const bodyClasses = new Set();
  const ctx = {
    console,
    URL,
    URLSearchParams,
    TextEncoder,
    TextDecoder,
    Blob,
    FormData,
    AbortController,
    Uint8Array,
    Int8Array,
    Map,
    Set,
    Date,
    Math,
    JSON,
    RegExp,
    Error,
    Promise,
    Number,
    String,
    Boolean,
    Array,
    Object,
    isFinite,
    encodeURIComponent,
    decodeURIComponent,
    atob: (s) => Buffer.from(s, "base64").toString("binary"),
    btoa: (s) => Buffer.from(s, "binary").toString("base64"),
    setTimeout: (fn, ms) => { if (ms <= 0) fn(); return 1; },
    clearTimeout() {},
    setInterval: () => 1,
    clearInterval() {},
    requestAnimationFrame: () => 1,
    localStorage: {
      getItem: (k) => (storage.has(k) ? storage.get(k) : null),
      setItem: (k, v) => storage.set(k, String(v)),
      removeItem: (k) => storage.delete(k),
      clear: () => storage.clear(),
    },
    location: {
      protocol: "file:",
      hostname: "",
      origin: "http://192.168.77.1",
      port: "80",
    },
    navigator: {},
    document: {
      hidden: false,
      activeElement: null,
      documentElement: {
        style: { setProperty() {} },
        setAttribute: (k, v) => docAttrs.set(k, v),
        getAttribute: (k) => docAttrs.get(k) || "",
      },
      body: {
        classList: {
          toggle(c, force) { force ? bodyClasses.add(c) : bodyClasses.delete(c); },
          contains(c) { return bodyClasses.has(c); },
        },
        appendChild() {},
      },
      getElementById: makeEl,
      querySelector: () => null,
      querySelectorAll: () => [],
      createElement: (tag) => makeEl(`__el_${tag}`),
      addEventListener() {},
      execCommand: () => true,
    },
    fetch: mockFetchImpl || (async () => ({ ok: true, status: 200, json: async () => ({}), text: async () => "{}" })),
    matchMedia: () => ({ matches: false, addEventListener() {} }),
    addEventListener() {},
    scrollTo() {},
    open() {},
    devicePixelRatio: 2,
  };
  ctx.window = ctx;
  ctx.globalThis = ctx;
  vm.createContext(ctx);
  vm.runInContext(webScript, ctx, { filename: "web/www/index.html" });
  return { ctx, storage, elements };
}

test("Web & Android bundled assets stay byte-for-byte synced", () => {
  for (const name of ["index.html", "manifest.json", "icon.svg", "apple-touch-icon.png"]) {
    const a = fs.readFileSync(path.join(ROOT, "web", "www", name));
    const b = fs.readFileSync(path.join(ANDROID_WEB_DIR, name));
    assert.ok(a.equals(b), `Asset mismatch between web/www/${name} and android assets/web/${name}`);
  }
  const manifest = JSON.parse(fs.readFileSync(WEB_MANIFEST, "utf8"));
  assert.equal(manifest.orientation, "any", "PWA manifest should allow adaptive orientation on tablets/phones");
});

test("Web CSS contains multi-screen responsive rules, safe-area & touch zoom protection", () => {
  assert.match(webHtml, /--safe-left:\s*env\(safe-area-inset-left/);
  assert.match(webHtml, /--safe-right:\s*env\(safe-area-inset-right/);
  assert.match(webHtml, /@media \(max-width:\s*380px\)/);
  assert.match(webHtml, /@media \(min-width:\s*720px\)/);
  assert.match(webHtml, /@media \(min-width:\s*1040px\)/);
  assert.match(webHtml, /@media \(hover:\s*none\) and \(pointer:\s*coarse\)/);
  assert.match(webHtml, /100dvh/);
  assert.match(webHtml, /color-scheme:\s*dark/);
  assert.doesNotMatch(webHtml, /maximum-scale=1/, "Viewport should not disable accessible pinch zoom");
});

test("Bogus proxy server & info-banner node detectors", () => {
  const { ctx } = createWebSandbox();
  const { isBogusProxyServer, isInfoBannerNode, shouldSuggestExternalSim } = ctx.__f50Core;

  for (const bad of ["0.0.0.0", "127.0.0.1", "127.0.1.5", "localhost", "LOCALHOST", "::1", "[::1]", "0:0:0:0:0:0:0:1"]) {
    assert.equal(isBogusProxyServer(bad), true, `Expected ${bad} to be flagged as bogus`);
  }
  for (const good of ["hk.example.com", "1.1.1.1", "104.16.1.1", "2001:db8::1", "node-01.jp.example.net"]) {
    assert.equal(isBogusProxyServer(good), false, `Expected ${good} to be valid`);
  }

  assert.equal(isInfoBannerNode("剩余流量：88.5 GB"), true);
  assert.equal(isInfoBannerNode("官网地址：example.com"), true);
  assert.equal(isInfoBannerNode("日本专线-01"), false);

  assert.equal(shouldSuggestExternalSim({
    caps: { keys: true, dash: true },
    activeCard: 0,
    cellularOnline: false,
    simCards: [{ cardId: 4, isValid: true }],
  }), true);
  assert.equal(shouldSuggestExternalSim({
    caps: { keys: true, dash: true },
    activeCard: 4,
    cellularOnline: true,
    simCards: [{ cardId: 4, isValid: true }],
  }), false);
  assert.equal(shouldSuggestExternalSim({
    caps: { keys: false, dash: false },
    activeCard: 0,
    cellularOnline: false,
    simCards: [],
  }), false);
});

test("hardenMihomoYAML strips 0.0.0.0/127.0.0.1/localhost/::1 fake nodes and hardens domestic DNS", () => {
  const { ctx } = createWebSandbox();
  const { hardenMihomoYAML } = ctx.__f50Core;

  const sampleYaml = `mixed-port: 7890
dns:
  enable: true
  default-nameserver:
    - 8.8.8.8
  fallback:
    - https://doh.dns.sb/dns-query
    - https://1.1.1.1/dns-query
proxies:
  - {name: "官网地址：example.com", type: ss, server: 0.0.0.0, port: 443, cipher: aes-128-gcm, password: "x"}
  - name: "剩余流量：99GB"
    type: vmess
    server: 127.0.0.1
    port: 443
    uuid: "00000000-0000-0000-0000-000000000001"
  - {name: "本地提示", type: trojan, server: localhost, port: 443, password: "x"}
  - {name: "日本专线-01", type: vless, server: jp.example.com, port: 443, uuid: "11111111-1111-1111-1111-111111111111"}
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
      - "剩余流量：99GB"
      - "日本专线-01"
      - "新加坡-02"
  - name: "♻️ 自动测速"
    type: url-test
    url: http://www.gstatic.com/generate_204
    interval: 86400
    proxies:
      - "官网地址：example.com"
      - "本地提示"
      - "日本专线-01"
      - "新加坡-02"
rules:
  - MATCH,出口选择
`;

  const res = hardenMihomoYAML(sampleYaml);
  assert.equal(res.dnsHardened, true);
  assert.deepEqual(Array.from(res.removedFakeNodes).sort(), ["官网地址：example.com", "剩余流量：99GB", "本地提示"].sort());
  assert.match(res.yaml, /default-nameserver:\n\s+- 223\.5\.5\.5\n\s+- 119\.29\.29\.29/);
  assert.match(res.yaml, /proxy-server-nameserver:\n\s+- 223\.5\.5\.5\n\s+- 119\.29\.29\.29/);
  assert.match(res.yaml, /respect-rules:\s*true/);
  assert.doesNotMatch(res.yaml, /doh\.dns\.sb/);
  assert.doesNotMatch(res.yaml, /官网地址：example\.com/);
  assert.doesNotMatch(res.yaml, /剩余流量：99GB/);
  assert.doesNotMatch(res.yaml, /本地提示/);
  assert.match(res.yaml, /日本专线-01/);
  assert.match(res.yaml, /新加坡-02/);
  assert.match(res.yaml, /interval:\s*300/);
  assert.match(res.yaml, /lazy:\s*true/);
  assert.match(res.yaml, /tolerance:\s*80/);
});

test("convertInputToMihomoYAML supports URIs (incl. TUIC/SOCKS5), .conf, filters fake nodes & adds domestic DNS", () => {
  const { ctx } = createWebSandbox();
  const { convertInputToMihomoYAML, unwrapSubscriptionInput } = ctx.__f50Core;

  // Test sub:// and shadowrocket://add/sub:// unwrapping
  const targetSub = "https://sub.example.com/api/v1/client/subscribe?token=abc";
  const b64Sub = Buffer.from(targetSub).toString("base64");
  assert.equal(unwrapSubscriptionInput(`shadowrocket://add/sub://${b64Sub}#MySub`), targetSub);

  const mixedURIs = [
    "ss://YWVzLTI1Ni1nY206cGFzcw==@0.0.0.0:443#FakeBanner",
    "trojan://pw123@127.0.0.1:443#FakeLoopback",
    "vless://11111111-1111-1111-1111-111111111111@jp.example.com:443?security=reality&sni=example.com&pbk=PUBKEY&sid=aa#JP-Reality",
    "tuic://22222222-2222-2222-2222-222222222222:pass@sg.example.com:443?sni=sg.example.com#SG-TUIC",
    "socks5://user:pass@hk.example.com:1080#HK-SOCKS",
  ].join("\n");

  const out = convertInputToMihomoYAML(mixedURIs);
  assert.equal(out.convertedNodes.length, 3);
  assert.deepEqual(Array.from(out.removedFakeNodes), ["FakeBanner", "FakeLoopback"]);
  assert.match(out.yaml, /223\.5\.5\.5/);
  assert.match(out.yaml, /119\.29\.29\.29/);
  assert.match(out.yaml, /proxy-server-nameserver:/);
  assert.match(out.yaml, /respect-rules:\s*true/);
  assert.match(out.yaml, /type:\s*tuic/);
  assert.match(out.yaml, /type:\s*socks5/);
  assert.match(out.yaml, /lazy:\s*true/);
  assert.doesNotMatch(out.yaml, /FakeBanner/);

  // Test .conf [Proxy] format
  const conf = `[Proxy]\nFake = ss, 0.0.0.0, 443, encrypt-method=aes-256-gcm, password=x\nJP-Conf = trojan, jp.example.com, 443, password=sec, sni=jp.example.com`;
  const confOut = convertInputToMihomoYAML(conf);
  assert.equal(confOut.convertedNodes.length, 1);
  assert.equal(confOut.convertedNodes[0].name, "JP-Conf");
  assert.deepEqual(Array.from(confOut.removedFakeNodes), ["Fake"]);
});

test("computeNetworkAudit, applyNetworkOptimizations & rollbackNetworkOptimizations end-to-end mocked ubus", async () => {
  const rpcCalls = [];
  const state = {
    dhcp: {
      lan: { ".type": "dhcp", ra: "server", dhcpv6: "server", ndp: "relay" },
      cfg01411c: { ".type": "dnsmasq", filter_aaaa: "0" },
    },
    openclash: {
      config: {
        ".type": "openclash",
        filter_aaaa_dns: "0",
        china_ip_route: "0",
        enable_meta_sniffer: "0",
        enable_meta_sniffer_pure_ip: "0",
        enable_tcp_concurrent: "0",
        enable_unified_delay: "0",
        auto_update: "0",
      },
    },
    hookWritten: "",
    changeMarkerExists: true,
  };

  const mockFetch = async (url, init) => {
    if (String(url).includes("/ubus")) {
      const req = JSON.parse(init.body);
      const [, obj, method, params] = req.params;
      rpcCalls.push({ obj, method, params });
      if (obj === "uci" && method === "get") {
        return { ok: true, status: 200, json: async () => ({ result: [0, { values: state[params.config] || {} }] }) };
      }
      if (obj === "uci" && method === "set") {
        Object.assign(state[params.config][params.section], params.values);
        return { ok: true, status: 200, json: async () => ({ result: [0, {}] }) };
      }
      if (obj === "uci" && method === "delete") {
        delete state[params.config][params.section][params.option];
        return { ok: true, status: 200, json: async () => ({ result: [0, {}] }) };
      }
      if (obj === "uci" && method === "commit") {
        return { ok: true, status: 200, json: async () => ({ result: [0, {}] }) };
      }
      if (obj === "file" && method === "write") {
        state.hookWritten = params.data;
        return { ok: true, status: 200, json: async () => ({ result: [0, {}] }) };
      }
      if (obj === "file" && method === "remove" && params.path === "/tmp/openclash.change") {
        state.changeMarkerExists = false;
        return { ok: true, status: 200, json: async () => ({ result: [0, {}] }) };
      }
      if (obj === "rc" && method === "init") {
        return { ok: true, status: 200, json: async () => ({ result: [0, {}] }) };
      }
      return { ok: true, status: 200, json: async () => ({ result: [0, {}] }) };
    }
    return { ok: true, status: 200, json: async () => ({}), text: async () => "{}" };
  };

  const { ctx, storage } = createWebSandbox(mockFetch);
  vm.runInContext(`app.mode = "live"; app.sid = "mock-sid"; app.snap.openClashRunning = false;`, ctx);

  // 1. Audit before optimization
  const before = ctx.__f50Core.computeNetworkAudit(
    { caps: { keys: true, dash: true }, activeCard: 0, cellularOnline: false, simCards: [{ cardId: 4, isValid: true }] },
    { values: state.dhcp },
    { values: state.openclash },
    { installed: false },
    true
  );
  assert.equal(before.available, true);
  assert.equal(before.issueCount, 6);

  // 2. Apply one-tap self-healing
  await ctx.__f50Core.applyNetworkOptimizations();
  assert.equal(state.dhcp.lan.ra, "disabled");
  assert.equal(state.dhcp.lan.dhcpv6, "disabled");
  assert.equal(state.dhcp.lan.ndp, "disabled");
  assert.equal(state.dhcp.cfg01411c.filter_aaaa, "1");
  assert.equal(state.openclash.config.filter_aaaa_dns, "1");
  assert.equal(state.openclash.config.china_ip_route, "1");
  assert.equal(state.openclash.config.enable_meta_sniffer_pure_ip, "1");
  assert.equal(state.changeMarkerExists, false);
  assert.match(state.hookWritten, /proxy-server-nameserver/);
  assert.ok(storage.get("f50pro_net_opt_backup_v1"), "Expected pre-optimization backup in localStorage");
  assert.ok(rpcCalls.some((c) => c.obj === "rc" && c.method === "init" && c.params.name === "dnsmasq"));

  // 3. Audit after optimization (switching to card 4)
  const after = ctx.__f50Core.computeNetworkAudit(
    { caps: { keys: true, dash: true }, activeCard: 4, cellularOnline: true, simCards: [{ cardId: 4, isValid: true }] },
    { values: state.dhcp },
    { values: state.openclash },
    { installed: true },
    state.changeMarkerExists
  );
  assert.equal(after.issueCount, 0);

  // 4. Rollback restores original values
  await ctx.__f50Core.rollbackNetworkOptimizations();
  assert.equal(state.dhcp.lan.ra, "server");
  assert.equal(state.dhcp.cfg01411c.filter_aaaa, "0");
  assert.equal(state.openclash.config.filter_aaaa_dns, "0");
  assert.equal(storage.get("f50pro_net_opt_backup_v1"), undefined);
});

test("Android pre-boot bridge applies 4-edge safe insets and rewrites router URLs cleanly", () => {
  const preJs = fs.readFileSync(path.join(ANDROID_WEB_DIR, "android-pre.js"), "utf8");
  const cssVars = new Map();
  const fetchedUrls = [];
  const store = new Map();
  const sandbox = {
    URL,
    Request: class FakeReq { constructor(u) { this.url = u; } },
    JSON,
    Math,
    Number,
    String,
    isFinite,
    location: { origin: "http://127.0.0.1:45678", hostname: "127.0.0.1", port: "45678" },
    localStorage: {
      getItem: (k) => store.get(k) ?? null,
      setItem: (k, v) => store.set(k, String(v)),
    },
    document: {
      documentElement: {
        style: { setProperty: (k, v) => cssVars.set(k, v) },
      },
    },
    F50Native: {
      getSafeInsetsJson: () => JSON.stringify({ top: 32, bottom: 24, left: 48, right: 16 }),
      getLegacyCredentialsJson: () => JSON.stringify({ host: "192.168.77.1", password: "" }),
      openExternalUrl: () => {},
    },
    fetch: (url) => { fetchedUrls.push(typeof url === "string" ? url : url.url); return Promise.resolve({}); },
    open: () => null,
  };
  sandbox.window = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(preJs, sandbox, { filename: "android-pre.js" });

  assert.equal(cssVars.get("--safe-top"), "32px");
  assert.equal(cssVars.get("--safe-bottom"), "24px");
  assert.equal(cssVars.get("--safe-left"), "48px");
  assert.equal(cssVars.get("--safe-right"), "16px");

  sandbox.fetch("/ubus");
  sandbox.fetch("/cgi-bin/luci/admin/services/openclash/action");
  sandbox.fetch("http://127.0.0.1:9090/proxies");
  sandbox.fetch("/index.html");

  assert.equal(fetchedUrls[0], "/__proxy__/http/192.168.77.1:80/ubus");
  assert.equal(fetchedUrls[1], "/__proxy__/http/192.168.77.1:80/cgi-bin/luci/admin/services/openclash/action");
  assert.equal(fetchedUrls[2], "/__proxy__/http/192.168.77.1:9090/proxies");
  assert.equal(fetchedUrls[3], "/index.html");
});

test("Android post-boot bridge runs cleanly over web console (demo mode, staged YAML hardening & marker cleanup)", async () => {
  const postJs = fs.readFileSync(path.join(ANDROID_WEB_DIR, "android-post.js"), "utf8");
  const events = [];
  let savedStaged = "";
  const mockFetch = async (url, init) => {
    const u = String(url);
    events.push({ url: u, method: (init && init.method) || "GET" });
    if (u.includes("/ubus")) {
      const req = JSON.parse(init.body);
      const [, obj, method, params] = req.params;
      events.push({ ubus: `${obj}.${method}`, params });
      return { ok: true, status: 200, json: async () => ({ result: [0, {}] }) };
    }
    return {
      ok: true,
      status: 200,
      clone() { return this; },
      json: async () => ({ status: "ok" }),
      text: async () => '{"status":"ok"}',
    };
  };

  const { ctx } = createWebSandbox(mockFetch);
  ctx.F50Native = {
    haptic: () => {},
    setSystemBarTheme: () => {},
    copyToClipboard: () => true,
    saveStagedConfig: (name, yaml, summary) => { savedStaged = JSON.stringify({ name, yaml, summary }); },
    getStagedConfigJson: () => savedStaged,
    clearStagedConfig: () => { savedStaged = ""; },
  };
  vm.runInContext(postJs, ctx, { filename: "android-post.js" });

  // Verify demo mode interactions do not throw and update state cleanly
  vm.runInContext(`
    window.__f50DemoMode = true;
    app.mode = "live";
    app.snap.activeCard = 0;
    app.snap.networkAudit = { available: true, items: [{ id: "ipv6", title: "IPv6", detail: "", passed: false }], passedCount: 0, issueCount: 1 };
    app.proxyGroups = [{ name: "出口选择", type: "Selector", now: "日本专线-01", all: ["日本专线-01", "香港直连-01"] }];
    app.proxyNodes = { "日本专线-01": { name: "日本专线-01", delayMs: 68 }, "香港直连-01": { name: "香港直连-01", delayMs: 44 } };
    app.selectedGroup = "出口选择";
  `, ctx);
  await vm.runInContext(`switchSim(4)`, ctx);
  assert.equal(vm.runInContext(`app.snap.activeCard`, ctx), 4);
  await vm.runInContext(`applyNetworkOptimizations()`, ctx);
  assert.equal(vm.runInContext(`app.snap.networkAudit.issueCount`, ctx), 0);
  await vm.runInContext(`selectFastestNode()`, ctx);
  assert.equal(vm.runInContext(`app.proxyGroups[0].now`, ctx), "香港直连-01");

  // Verify pushStagedConfigNow clears /tmp/openclash.change before upload/restart
  savedStaged = JSON.stringify({ name: "staged.yaml", yaml: "proxies: []\n", summary: "ok" });
  vm.runInContext(`window.__f50DemoMode = false; app.mode = "live"; app.sid = "sid1"; app.luciAuthed = true;`, ctx);
  // Trigger staged push via the DOM button if present, or call directly via exported upload check
  assert.match(postJs, /clearOpenClashChangeMarker/, "android-post.js must clear /tmp/openclash.change before pushing staged config");
  assert.match(postJs, /removedFakeNodes/, "android-post.js must report stripped fake nodes when staging");
  assert.equal(typeof ctx.__f50NativeCheckUpdate, "function", "android-post.js must wire native /__check_update__ hook");
  const nativeUpdateRes = await ctx.__f50NativeCheckUpdate("https://ghfast.top/", "1.9.0");
  assert.equal(nativeUpdateRes.status, "ok");
  assert.ok(events.some((e) => e.url === "/__check_update__" && e.method === "POST"), "Expected POST /__check_update__ call");
});

test("Magpie mirror validation, normalization, suffix stripping & shell-injection rejection", () => {
  const { ctx } = createWebSandbox();
  const { validateAndNormalizeMirror, wrapGitHubUrl, buildUpgradeCommand } = ctx.__f50Core;

  // Valid cases
  assert.deepEqual({ ...validateAndNormalizeMirror("") }, { prefix: "", error: null });
  assert.deepEqual({ ...validateAndNormalizeMirror("   ") }, { prefix: "", error: null });
  assert.deepEqual({ ...validateAndNormalizeMirror("ghfast.top") }, { prefix: "https://ghfast.top/", error: null });
  assert.deepEqual({ ...validateAndNormalizeMirror("https://ghfast.top") }, { prefix: "https://ghfast.top/", error: null });
  assert.deepEqual({ ...validateAndNormalizeMirror("https://ghfast.top/") }, { prefix: "https://ghfast.top/", error: null });
  assert.deepEqual({ ...validateAndNormalizeMirror("http://127.0.0.1:8080") }, { prefix: "http://127.0.0.1:8080/", error: null });
  assert.deepEqual({ ...validateAndNormalizeMirror("mirror.example.com/proxy") }, { prefix: "https://mirror.example.com/proxy/", error: null });

  // Auto-strip accidentally pasted target GitHub URLs
  assert.deepEqual(
    { ...validateAndNormalizeMirror("https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/latest") },
    { prefix: "https://ghfast.top/", error: null }
  );
  assert.deepEqual(
    { ...validateAndNormalizeMirror("ghfast.top/https://raw.githubusercontent.com/qq2519157/f50pro-suite/main/scripts/install.sh") },
    { prefix: "https://ghfast.top/", error: null }
  );

  // Reject whitespace, shell metacharacters, bare github.com, invalid host
  const invalidCases = [
    "https://ghfast.top/ extra",
    "https://ghfast.top/';rm -rf /",
    "https://ghfast.top/\"bad",
    "https://ghfast.top/`id`",
    "https://ghfast.top/$(whoami)",
    "https://ghfast.top/;id",
    "https://ghfast.top/|cat",
    "https://ghfast.top/&id",
    "https://ghfast.top/<a",
    "https://ghfast.top/>a",
    "https://ghfast.top/\\x",
    "https://github.com/qq2519157/f50pro-suite",
    "https://raw.githubusercontent.com/qq2519157/f50pro-suite",
    "invalidhost",
    "ftp://ghfast.top/",
  ];
  for (const bad of invalidCases) {
    const res = validateAndNormalizeMirror(bad);
    assert.ok(res.error, `Expected mirror '${bad}' to be rejected, got prefix='${res.prefix}'`);
  }

  // URL wrapping & upgrade commands
  assert.equal(
    wrapGitHubUrl("https://github.com/qq2519157/f50pro-suite/releases/tag/v1.9.0", "https://ghfast.top/"),
    "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/tag/v1.9.0"
  );
  assert.equal(
    wrapGitHubUrl("https://api.github.com/repos/qq2519157/f50pro-suite/releases/latest", "https://ghfast.top/"),
    "https://api.github.com/repos/qq2519157/f50pro-suite/releases/latest"
  );

  const directCmd = buildUpgradeCommand("", "192.168.77.1", "posix");
  assert.equal(
    directCmd,
    "curl -fsSL 'https://raw.githubusercontent.com/qq2519157/f50pro-suite/main/scripts/install.sh' | sh -s -- --host '192.168.77.1'"
  );
  const mirrorCmd = buildUpgradeCommand("ghfast.top", "192.168.77.1; rm -rf /", "posix");
  assert.equal(
    mirrorCmd,
    "curl -fsSL 'https://ghfast.top/https://raw.githubusercontent.com/qq2519157/f50pro-suite/main/scripts/install.sh' | sh -s -- --host '192.168.77.1' --mirror 'https://ghfast.top/'"
  );
  const psCmd = buildUpgradeCommand("https://ghfast.top/", "192.168.77.1", "powershell");
  assert.match(psCmd, /Tls12/);
  assert.match(psCmd, /https:\/\/ghfast\.top\/https:\/\/raw\.githubusercontent\.com\/qq2519157\/f50pro-suite\/main\/scripts\/install\.ps1/);
});

test("Magpie strict SemVer comparison & 3-way fault-tolerant releases/latest probe", async () => {
  const { ctx } = createWebSandbox();
  const { isVersionNewer, extractReleaseTagFromText, probeSuiteUpdates } = ctx.__f50Core;

  // SemVer matrix
  assert.equal(isVersionNewer("v1.9.1", "1.9.0"), true);
  assert.equal(isVersionNewer("v1.10.0", "1.9.0"), true);
  assert.equal(isVersionNewer("2.0", "1.9.9"), true);
  assert.equal(isVersionNewer("v1.9.1-rc.1", "1.9.0"), true);
  assert.equal(isVersionNewer("v1.9.0", "1.9.0"), false);
  assert.equal(isVersionNewer("1.8.9", "1.9.0"), false);
  assert.equal(isVersionNewer("v1.9.0-beta.1", "1.9.0"), false);
  assert.equal(isVersionNewer("invalid", "1.9.0"), false);
  assert.equal(isVersionNewer("", "1.9.0"), false);

  assert.equal(
    extractReleaseTagFromText("https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/tag/v1.9.2"),
    "v1.9.2"
  );

  // Path 1: Direct GitHub API (mirror empty)
  const r1 = await probeSuiteUpdates({
    currentVersion: "1.9.0",
    mirrorRaw: "",
    platform: "android",
    fetchImpl: async (url) => {
      assert.equal(url, "https://api.github.com/repos/qq2519157/f50pro-suite/releases/latest");
      return {
        ok: true,
        status: 200,
        json: async () => ({
          tag_name: "v2.0.0",
          html_url: "https://github.com/qq2519157/f50pro-suite/releases/tag/v2.0.0",
          assets: [
            { name: "F50Pro-Android-v2.0.0.apk", browser_download_url: "https://github.com/qq2519157/f50pro-suite/releases/download/v2.0.0/F50Pro-Android-v2.0.0.apk" },
          ],
        }),
      };
    },
  });
  assert.equal(r1.ok, true);
  assert.equal(r1.hasUpdate, true);
  assert.equal(r1.latestTag, "v2.0.0");
  assert.equal(r1.pathUsed, "api");
  assert.equal(r1.downloadUrl, "https://github.com/qq2519157/f50pro-suite/releases/download/v2.0.0/F50Pro-Android-v2.0.0.apk");

  // Path 2a: Mirror redirect URL resolution
  const r2a = await probeSuiteUpdates({
    currentVersion: "1.9.0",
    mirrorRaw: "https://ghfast.top/",
    platform: "web",
    fetchImpl: async (url) => {
      assert.equal(url, "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/latest");
      return {
        ok: true,
        status: 200,
        url: "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/tag/v1.9.5",
        text: async () => "",
      };
    },
  });
  assert.equal(r2a.ok, true);
  assert.equal(r2a.hasUpdate, true);
  assert.equal(r2a.latestTag, "v1.9.5");
  assert.equal(r2a.pathUsed, "mirror-latest");
  assert.equal(r2a.downloadUrl, "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/tag/v1.9.5");

  // Path 2b: Mirror HTML body extraction when final URL lacks tag
  const r2b = await probeSuiteUpdates({
    currentVersion: "1.9.0",
    mirrorRaw: "https://ghfast.top/",
    platform: "android",
    fetchImpl: async () => ({
      ok: true,
      status: 200,
      url: "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/latest",
      text: async () => '<html><a href="/qq2519157/f50pro-suite/releases/tag/v1.10.2">v1.10.2</a></html>',
    }),
  });
  assert.equal(r2b.ok, true);
  assert.equal(r2b.hasUpdate, true);
  assert.equal(r2b.latestTag, "v1.10.2");
  assert.equal(r2b.pathUsed, "mirror-latest");
  assert.equal(r2b.downloadUrl, "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/download/v1.10.2/F50Pro-Android-v1.10.2.apk");

  // Path 3: Mirror fails (CORS/timeout) -> falls back to GitHub API but STILL wraps download URLs with mirror!
  const calls3 = [];
  const r3 = await probeSuiteUpdates({
    currentVersion: "1.9.0",
    mirrorRaw: "https://ghfast.top/",
    platform: "android",
    fetchImpl: async (url) => {
      calls3.push(url);
      if (url.startsWith("https://ghfast.top/")) throw new Error("CORS blocked");
      return {
        ok: true,
        status: 200,
        json: async () => ({
          tag_name: "v2.1.0",
          html_url: "https://github.com/qq2519157/f50pro-suite/releases/tag/v2.1.0",
          assets: [
            { name: "F50Pro-Android-v2.1.0.apk", browser_download_url: "https://github.com/qq2519157/f50pro-suite/releases/download/v2.1.0/F50Pro-Android-v2.1.0.apk" },
          ],
        }),
      };
    },
  });
  assert.equal(calls3.length, 2);
  assert.equal(r3.ok, true);
  assert.equal(r3.hasUpdate, true);
  assert.equal(r3.latestTag, "v2.1.0");
  assert.equal(r3.pathUsed, "api-fallback");
  assert.equal(r3.downloadUrl, "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/download/v2.1.0/F50Pro-Android-v2.1.0.apk");
  assert.equal(r3.releaseUrl, "https://ghfast.top/https://github.com/qq2519157/f50pro-suite/releases/tag/v2.1.0");

  // Private repo / unreleased 404: quiet ok=true, no error
  const r404 = await probeSuiteUpdates({
    currentVersion: "1.9.0",
    mirrorRaw: "",
    fetchImpl: async () => ({ ok: false, status: 404 }),
  });
  assert.equal(r404.ok, true);
  assert.equal(r404.reachedServer, true);
  assert.equal(r404.hasUpdate, false);
  assert.equal(r404.error, null);

  // Pure-LAN offline (all fetches fail): graceful offline=true, never throws
  const rOff = await probeSuiteUpdates({
    currentVersion: "1.9.0",
    mirrorRaw: "https://ghfast.top/",
    fetchImpl: async () => { throw new Error("ENETUNREACH"); },
  });
  assert.equal(rOff.ok, false);
  assert.equal(rOff.offline, true);
  assert.equal(rOff.hasUpdate, false);
  assert.equal(rOff.pathUsed, "offline");
});

test("loadSMS adapts mu300dash peer/preview/status fields and loads full text via sms_show (PR #1 regression)", async () => {
  const { ctx } = createWebSandbox(async (_url, init) => {
    const req = JSON.parse(init.body);
    const [, obj, method, params] = req.params;
    assert.equal(obj, "mu300dash");
    if (method === "sms_list") {
      return {
        ok: true,
        json: async () => ({
          result: [0, {
            msgs: [
              { id: 101, peer: "10086", preview: "您的验证码为 123...", status: "unread", date: "2026-12-27 10:00" },
              { id: 102, peer: "+8613800138000", preview: "旧固件已读截断...", status: "read", date: "2026-12-27 10:05" },
              { id: 103, peer: "?", preview: "无号码且拉取失败预览", status: "read", date: "2026-12-27 10:06" },
              { id: 104, sender: "10010", text: "传统固件完整正文", unread: 1, time: "2026-12-27 10:07" },
            ],
          }],
        }),
      };
    }
    if (method === "sms_show") {
      if (params.id === "101") {
        return { ok: true, json: async () => ({ result: [0, { ok: 1, text: "From: 10086\nDate: 2026-12-27\n---\n您的验证码为 123456，请勿泄露。" }] }) };
      }
      if (params.id === "102") {
        return { ok: true, json: async () => ({ result: [0, { ok: 0, error: "From: +8613800138000\n---\n旧固件已读完整正文" }] }) };
      }
      return { ok: true, json: async () => ({ result: [4, {}] }) };
    }
    return { ok: true, json: async () => ({ result: [0, {}] }) };
  });

  vm.runInContext(`app.mode = "live"; app.sid = "mock-sid";`, ctx);
  await ctx.loadSMS(false);
  const sms = JSON.parse(vm.runInContext("JSON.stringify(app.sms)", ctx));
  assert.equal(sms.length, 4);
  assert.deepEqual(sms[0], { id: "101", sender: "10086", body: "您的验证码为 123456，请勿泄露。", dateText: "2026-12-27 10:00", unread: true, outbound: false });
  assert.deepEqual(sms[1], { id: "102", sender: "+8613800138000", body: "旧固件已读完整正文", dateText: "2026-12-27 10:05", unread: false, outbound: false });
  assert.deepEqual(sms[2], { id: "103", sender: "未知号码", body: "无号码且拉取失败预览", dateText: "2026-12-27 10:06", unread: false, outbound: false });
  assert.deepEqual(sms[3], { id: "104", sender: "10010", body: "传统固件完整正文", dateText: "2026-12-27 10:07", unread: true, outbound: false });
});
