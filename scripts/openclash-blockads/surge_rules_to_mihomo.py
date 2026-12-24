#!/usr/bin/env python3
"""Convert the [Rule] section of a Surge/Loon .module into a mihomo (Clash Meta) classical rule-provider.

Only what a network-level proxy can enforce survives:

  kept   DOMAIN / DOMAIN-SUFFIX / DOMAIN-KEYWORD, IP-CIDR / IP-CIDR6 (always emitted with no-resolve),
         AND rules whose sub-conditions are all expressible in mihomo (DOMAIN*, IP-CIDR*, DST-PORT);
         nested OR groups are distributed into several AND rules.
  dropped  URL-REGEX / USER-AGENT (need MITM or per-request matching), AND rules mixing those in,
         REJECT-DROP (mihomo has REJECT-DROP but every such line in the module is a URL-REGEX), and
         everything outside [Rule]: [URL Rewrite], [Map Local], [Body Rewrite], [Script], [MITM] are
         Surge-side MITM features that mihomo cannot run.
  skipped  hosts in SAFE_SKIP: Apple endpoints that are *functional* (software update, Maps, Safari
         safe browsing) rather than ad/telemetry ones. A router-level REJECT of these would break the
         iPhones on the hotspot right after the「无互联网连接」fix. An AND rule touching one of them is
         dropped whole (dropping a single leg would broaden the rule). --keep adds more hosts;
         --no-safe-skip disables the filter.

The output has one rule per line WITHOUT the policy — the policy comes from the RULE-SET line
(`RULE-SET,blockAds,REJECT`) that references the provider. Feed it to mihomo as
`rule-providers: {blockAds: {type: file, behavior: classical, format: text}}`.
"""
import argparse
import datetime
import re
import sys

SIMPLE_KEEP = {"DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD"}
IP_TYPES = {"IP-CIDR", "IP-CIDR6"}
UNSUPPORTED_SUB = re.compile(r"\((URL-REGEX|USER-AGENT|PROTOCOL|PROCESS-NAME|IN-PORT|SRC-IP)")
OR_GROUP = re.compile(r"\(OR,\(\((.*?)\)\)\)")
SUB_COND = re.compile(r"\((DOMAIN-SUFFIX|DOMAIN-KEYWORD|DOMAIN|IP-CIDR6|IP-CIDR|DST-PORT|DEST-PORT|SRC-PORT),([^)]*)\)")
# Surge spells it DEST-PORT, mihomo DST-PORT
SUB_TYPE_ALIAS = {"DEST-PORT": "DST-PORT"}

# Apple hosts the module rejects that are NOT ad/telemetry endpoints. Exact payload match.
SAFE_SKIP = {
    "launch.apple.com",   # software-update launch config (not an ad host despite the name)
    "icloud-amap.com",    # Apple Maps data source in China
    "safebrowsing.apple", # Safari 安全浏览 (phishing/fraud warnings); also proxy./token. subdomains
}


def safe_skipped(rtype, value, keep):
    """Exact host or any subdomain of a SAFE_SKIP entry; a --keep entry covers its subdomains too."""
    if rtype not in ("DOMAIN", "DOMAIN-SUFFIX"):
        return False
    under = lambda host: value == host or value.endswith("." + host)
    if any(under(k) for k in keep):
        return False
    return any(under(s) for s in SAFE_SKIP)


def sub_conds(text):
    return [f"({SUB_TYPE_ALIAS.get(t, t)},{v.strip()})" for t, v in SUB_COND.findall(text)]


def parse_and(payload):
    """Return a list of AND-rule bodies (each a list of '(TYPE,value)' strings) or [] if not expressible."""
    or_groups = OR_GROUP.findall(payload)
    rest = OR_GROUP.sub(" ", payload)
    base = sub_conds(rest)
    if len(or_groups) > 1:
        return []
    if or_groups:
        members = sub_conds(or_groups[0])
        if not members:
            return []
        return [base + [m] for m in members]
    return [base] if base else []


def convert(lines, keep=()):
    keep = set(keep)
    out, stats = [], {"kept": 0, "dropped": 0, "dropped_by_type": {}, "and_dropped": 0, "safe_skipped": []}
    in_rules = False
    for raw in lines:
        line = raw.strip()
        if line.startswith("["):
            in_rules = line.lower() == "[rule]"
            continue
        if not in_rules or not line or line.startswith("#") or line.startswith(";"):
            continue
        body = line.rstrip(",")
        parts = [p.strip() for p in body.split(",")]
        rtype = parts[0].upper()
        emitted = None
        if rtype in SIMPLE_KEEP:
            value = parts[1]
            if safe_skipped(rtype, value, keep):
                stats["safe_skipped"].append(f"{rtype},{value}")
                continue
            emitted = [f"{rtype},{value}"]
        elif rtype in IP_TYPES:
            cidr = parts[1]
            emitted = [f"{rtype},{cidr},no-resolve" if not cidr.endswith(",no-resolve") else f"{rtype},{cidr}"]
        elif rtype == "AND":
            payload = body[len(rtype) + 1:].lstrip()
            # strip the trailing policy: AND,(...),REJECT -> inner payload ends at the matching ')'
            depth, end = 0, None
            for i, ch in enumerate(payload):
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth == 0:
                        end = i
                        break
            if end is None:
                stats["dropped"] += 1
                continue
            inner = payload[: end + 1]
            hit = [f"{t},{v.strip()}" for t, v in SUB_COND.findall(inner) if safe_skipped(t, v.strip(), keep)]
            if hit:
                stats["safe_skipped"].extend(hit)
                continue
            if UNSUPPORTED_SUB.search(inner):
                stats["and_dropped"] += 1
                stats["dropped"] += 1
                stats["dropped_by_type"][rtype] = stats["dropped_by_type"].get(rtype, 0) + 1
                continue
            emitted = parse_and(inner)
            if not emitted:
                stats["and_dropped"] += 1
                stats["dropped"] += 1
                stats["dropped_by_type"][rtype] = stats["dropped_by_type"].get(rtype, 0) + 1
                continue
            emitted = ["AND,(" + ",".join(b) + ")" for b in emitted]
        else:
            stats["dropped"] += 1
            stats["dropped_by_type"][rtype] = stats["dropped_by_type"].get(rtype, 0) + 1
            continue
        if emitted:
            out.extend(emitted)
            stats["kept"] += len(emitted)
    # de-duplicate, keep order
    seen, uniq = set(), []
    for r in out:
        if r not in seen:
            seen.add(r)
            uniq.append(r)
    stats["unique"] = len(uniq)
    return uniq, stats


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("module", help="Surge .module / .sgmodule file (or - for stdin)")
    ap.add_argument("-o", "--output", default="-", help="output provider file (default: stdout)")
    ap.add_argument("--source-url", default="", help="recorded in the header")
    ap.add_argument("--keep", action="append", default=[], metavar="HOST",
                    help="also keep this host (exact payload match); repeatable")
    ap.add_argument("--no-safe-skip", action="store_true", help="do not filter the built-in Apple SAFE_SKIP list")
    args = ap.parse_args()

    data = sys.stdin.read() if args.module == "-" else open(args.module, encoding="utf-8", errors="replace").read()
    keep = set(SAFE_SKIP) if args.no_safe_skip else set(args.keep)
    rules, stats = convert(data.splitlines(), keep)
    header = [
        "# f50pro-blockads: mihomo classical rule-provider generated from a Surge module's [Rule] section.",
        f"# source: {args.source_url or args.module}",
        f"# generated: {datetime.datetime.now().strftime('%Y-%m-%d %H:%M')}",
        f"# kept {stats['unique']} unique rules ({stats['kept']} before de-dup); dropped {stats['dropped']}"
        f" (AND not expressible: {stats['and_dropped']}; by type: {stats['dropped_by_type']}).",
    ]
    if stats["safe_skipped"]:
        header.append("# safe-skipped (functional Apple hosts, router-level REJECT would break iPhones): "
                      + ", ".join(stats["safe_skipped"]))
    header += [
        "# Surge-only sections ([URL Rewrite]/[Map Local]/[Body Rewrite]/[Script]/[MITM]) are NOT converted:",
        "# they need MITM on the client. Use the Surge module on the phone for those.",
    ]
    text = "\n".join(header + rules) + "\n"
    if args.output == "-":
        sys.stdout.write(text)
    else:
        open(args.output, "w", encoding="utf-8").write(text)
    print(f"converted: {stats}", file=sys.stderr)


if __name__ == "__main__":
    main()
