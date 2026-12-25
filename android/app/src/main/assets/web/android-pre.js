/* F50 Pro Android Host Pre-Boot Bridge (runs before index.html main script) */
(function () {
  "use strict";
  const STORE_KEY = "f50pro_web_prefs_v4";
  const DEFAULT_HOST = "192.168.77.1";
  const selfOrigin = location.origin;
  const selfHost = location.hostname;
  const selfPort = location.port || "80";

  window.__F50_ANDROID__ = true;

  // 1. Apply Android edge-to-edge safe area insets immediately (supports landscape cutouts & foldables)
  window.__f50ApplyInsets = function (topPx, bottomPx, leftPx, rightPx) {
    const root = document.documentElement;
    if (typeof topPx === "number" && isFinite(topPx)) {
      root.style.setProperty("--safe-top", Math.max(0, Math.round(topPx)) + "px");
    }
    if (typeof bottomPx === "number" && isFinite(bottomPx)) {
      root.style.setProperty("--safe-bottom", Math.max(0, Math.round(bottomPx)) + "px");
    }
    if (typeof leftPx === "number" && isFinite(leftPx)) {
      root.style.setProperty("--safe-left", Math.max(0, Math.round(leftPx)) + "px");
    }
    if (typeof rightPx === "number" && isFinite(rightPx)) {
      root.style.setProperty("--safe-right", Math.max(0, Math.round(rightPx)) + "px");
    }
  };
  try {
    if (window.F50Native && typeof window.F50Native.getSafeInsetsJson === "function") {
      const ins = JSON.parse(window.F50Native.getSafeInsetsJson() || "{}");
      window.__f50ApplyInsets(
        Number(ins.top) || 0,
        Number(ins.bottom) || 0,
        Number(ins.left) || 0,
        Number(ins.right) || 0
      );
    }
  } catch (_) {}

  // 2. Migrate saved credentials from legacy Android v1.6.0 SharedPreferences & ensure default host
  try {
    let prefs = {};
    const raw = localStorage.getItem(STORE_KEY);
    if (raw) {
      try { prefs = JSON.parse(raw) || {}; } catch (_) { prefs = {}; }
    }
    let changed = false;
    if ((!prefs.password || !prefs.host) && window.F50Native && typeof window.F50Native.getLegacyCredentialsJson === "function") {
      try {
        const legacy = JSON.parse(window.F50Native.getLegacyCredentialsJson() || "{}");
        if (!prefs.host && legacy.host) { prefs.host = String(legacy.host).trim(); changed = true; }
        if (!prefs.password && legacy.password) {
          prefs.password = String(legacy.password);
          prefs.rememberPass = true;
          changed = true;
        }
      } catch (_) {}
    }
    if (!prefs.host || !String(prefs.host).trim()) {
      prefs.host = DEFAULT_HOST;
      changed = true;
    }
    if (typeof prefs.rememberPass !== "boolean") {
      prefs.rememberPass = true;
      changed = true;
    }
    if (changed) {
      localStorage.setItem(STORE_KEY, JSON.stringify(prefs));
    }
  } catch (_) {}

  function getConfiguredRouterHost() {
    try {
      const p = JSON.parse(localStorage.getItem(STORE_KEY) || "{}");
      const h = String(p.host || "").trim().replace(/^https?:\/\//i, "").replace(/\/+$/, "");
      if (h && h !== "127.0.0.1" && h !== "localhost") return h;
    } catch (_) {}
    return DEFAULT_HOST;
  }
  window.__f50GetRouterHost = getConfiguredRouterHost;

  function parseHostPort(hostStr, fallbackPort) {
    const cleaned = String(hostStr || "").trim().replace(/^https?:\/\//i, "").replace(/\/.*$/, "");
    const idx = cleaned.lastIndexOf(":");
    if (idx > 0 && /^\d+$/.test(cleaned.slice(idx + 1))) {
      return { host: cleaned.slice(0, idx), port: cleaned.slice(idx + 1) };
    }
    return { host: cleaned || DEFAULT_HOST, port: String(fallbackPort || "80") };
  }

  function rewriteToProxyUrl(rawUrl) {
    if (typeof rawUrl !== "string") return rawUrl;
    if (rawUrl.startsWith("/__proxy__/") || rawUrl.startsWith("/__remote_fetch__")) return rawUrl;
    try {
      const parsed = new URL(rawUrl, selfOrigin);
      // Static assets & internal proxy endpoints served by our own loopback port stay untouched
      if (parsed.origin === selfOrigin) {
        if (parsed.pathname === "/ubus" || parsed.pathname.startsWith("/cgi-bin/luci")) {
          const hp = parseHostPort(getConfiguredRouterHost(), "80");
          return `/__proxy__/http/${hp.host}:${hp.port}${parsed.pathname}${parsed.search}`;
        }
        return rawUrl;
      }
      // Rewrite http(s) calls aimed at router or accidental 127.0.0.1:<mihomoPort>
      if (parsed.protocol === "http:" || parsed.protocol === "https:") {
        let targetHost = parsed.hostname;
        let targetPort = parsed.port || (parsed.protocol === "https:" ? "443" : "80");
        if (targetHost === selfHost || targetHost === "127.0.0.1" || targetHost === "localhost") {
          if (targetPort === selfPort) return rawUrl;
          const hp = parseHostPort(getConfiguredRouterHost(), targetPort);
          targetHost = hp.host;
          // Preserve explicit non-80 port (e.g., Mihomo :9090)
          if (parsed.port) targetPort = parsed.port;
        }
        const scheme = parsed.protocol === "https:" ? "https" : "http";
        return `/__proxy__/${scheme}/${targetHost}:${targetPort}${parsed.pathname}${parsed.search}`;
      }
    } catch (_) {}
    return rawUrl;
  }

  // 3. Wrap window.fetch to route all router ubus / LuCI / Mihomo traffic through zero-CORS local proxy
  const nativeFetch = window.fetch.bind(window);
  window.fetch = function (input, init) {
    try {
      if (typeof input === "string") {
        return nativeFetch(rewriteToProxyUrl(input), init);
      }
      if (input && typeof input === "object" && typeof input.url === "string") {
        const rewritten = rewriteToProxyUrl(input.url);
        if (rewritten !== input.url) {
          return nativeFetch(new Request(rewritten, input), init);
        }
      }
    } catch (_) {}
    return nativeFetch(input, init);
  };

  // 4. Wrap window.open so LuCI & MetaCubeXD open cleanly in Android browser / Custom Tab
  const nativeOpen = window.open ? window.open.bind(window) : null;
  window.open = function (url, target, features) {
    try {
      let resolved = String(url || "");
      if (resolved.startsWith("/")) {
        const hp = parseHostPort(getConfiguredRouterHost(), "80");
        resolved = `http://${hp.host}:${hp.port}${resolved}`;
      } else {
        const parsed = new URL(resolved, selfOrigin);
        if (parsed.hostname === "127.0.0.1" || parsed.hostname === "localhost") {
          const hp = parseHostPort(getConfiguredRouterHost(), parsed.port || "80");
          const portPart = (parsed.port && parsed.port !== selfPort) ? `:${parsed.port}` : (hp.port !== "80" ? `:${hp.port}` : "");
          resolved = `http://${hp.host}${portPart}${parsed.pathname}${parsed.search}${parsed.hash}`;
        }
      }
      if (window.F50Native && typeof window.F50Native.openExternalUrl === "function") {
        window.F50Native.openExternalUrl(resolved);
        return null;
      }
    } catch (_) {}
    return nativeOpen ? nativeOpen(url, target, features) : null;
  };
})();
