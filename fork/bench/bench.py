#!/usr/bin/env python3
"""fork/bench/bench.py -- time ugrep, GNU grep and BSD grep on one corpus.

    python3 -I fork/bench/bench.py --corpus FILE --tool NAME=PATH [--tool ...]
                                   [--select-string PWSH]
                                   [--runs 5] [--json OUT.json] [--md OUT.md]

--select-string also times PowerShell's Select-String on the same searches,
written in its own syntax (see CASES); pwsh starts once per run, and the report
gives that startup cost by itself.
--select-string 另外以 PowerShell 的 Select-String 計時同樣的搜尋（以它自己的語法寫成，見
CASES）；每次執行都會啟動一次 pwsh，報告另列單獨的啟動成本。

Every tool runs every case: one warm-up run, then --runs timed runs. The output
goes to a file, never to /dev/null: GNU grep and ugrep both stop after the
first match when stdout is /dev/null, which times nothing. The number of output
lines must be the same for every tool, or the case is marked MISMATCH: a fast
wrong answer is not a result. The report starts with the machine, so two
reports can be compared: CPU, cores, memory, OS, runner image, tool versions,
locale and the corpus sha256.

每個工具跑每個案例：先暖身一次，再計時 --runs 次。輸出寫進檔案而不是 /dev/null：GNU grep
與 ugrep 在 stdout 是 /dev/null 時都會在第一個命中後停止，那樣量不到東西。每個工具的輸出行數
必須相同，否則該案例標為 MISMATCH：快但錯的答案不算結果。報告開頭是機器資訊，讓兩份報告可以
比較：CPU、核心數、記憶體、OS、runner 映像、工具版本、locale 與語料的 sha256。
"""
import argparse
import hashlib
import json
import os
import platform
import statistics
import subprocess
import sys
import tempfile
import time

# (label, grep arguments before the corpus path, the same search for
# PowerShell's Select-String). Select-String is case-insensitive unless told
# otherwise, so "cs" is set wherever grep is case-sensitive; "out" is what
# it prints: the lines, one count, or each match (grep -o).
# （標籤、放在語料路徑前的 grep 參數、同一個搜尋的 PowerShell Select-String 寫法）。
# Select-String 預設不分大小寫，所以 grep 區分大小寫的案例都設 "cs"；"out" 是它印出的東西：
# 整行、一個計數，或每個命中（grep -o）。
CASES = [
    ("literal, rare",     ["-F", "status=500"],                 dict(pat="status=500", simple=True, cs=True)),
    ("literal, frequent", ["-F", "ERROR"],                      dict(pat="ERROR", simple=True, cs=True)),
    ("ignore case",       ["-i", "error"],                      dict(pat="error")),
    ("alternation -E",    ["-E", "status=500|ERROR worker-7 "], dict(pat="status=500|ERROR worker-7 ", cs=True)),
    ("class and star -E", ["-E", "id=[0-9]*99 "],               dict(pat="id=[0-9]*99 ", cs=True)),
    ("BRE -G",            ["-G", "worker-[3-5] id=[0-9]*7 "],   dict(pat="worker-[3-5] id=[0-9]*7 ", cs=True)),
    ("interval -E",       ["-E", "id=[0-9]{6}9 "],              dict(pat="id=[0-9]{6}9 ", cs=True)),
    ("word -w",           ["-w", "ok"],                         dict(pat=r"\bok\b", cs=True)),
    ("invert -v",         ["-v", "status=200"],                 dict(pat="status=200", simple=True, cs=True, invert=True)),
    ("count -c",          ["-c", "-E", "WARN worker-[0-3]"],    dict(pat="WARN worker-[0-3]", cs=True, out="count")),
    ("only matching -o",  ["-o", "-E", "id=[0-9]+5 "],          dict(pat="id=[0-9]+5 ", cs=True, out="only")),
    ("no match",          ["-F", "zzzznotthere"],               dict(pat="zzzznotthere", simple=True, cs=True)),
]

SELECT_STRING = "select-string"


def ps_quote(s):
    return "'" + s.replace("'", "''") + "'"


def select_string_cmd(pwsh, spec, corpus):
    """pwsh command line for one case; its stdout is what grep would print."""
    ss = "Select-String -LiteralPath %s -Pattern %s" % (ps_quote(corpus), ps_quote(spec["pat"]))
    if spec.get("simple"):
        ss += " -SimpleMatch"
    if spec.get("cs"):
        ss += " -CaseSensitive"
    if spec.get("invert"):
        ss += " -NotMatch"
    out = spec.get("out", "lines")
    if out == "count":
        script = "(%s | Measure-Object).Count" % ss
    elif out == "only":
        script = "%s -AllMatches | ForEach-Object { $_.Matches.Value }" % ss
    else:
        script = ss + " -Raw"
    return [pwsh, "-NoProfile", "-NonInteractive", "-Command", "$ProgressPreference='SilentlyContinue'; " + script]

def run(cmd, out_path, env):
    with open(out_path, "wb") as out:
        t = time.perf_counter()
        p = subprocess.run(cmd, stdout=out, stderr=subprocess.PIPE, env=env)
        dt = time.perf_counter() - t
    if p.returncode not in (0, 1):
        raise RuntimeError("%s exited %d: %s" % (" ".join(cmd), p.returncode, p.stderr.decode(errors="replace").strip()))
    with open(out_path, "rb") as f:
        lines = sum(1 for _ in f)
    return dt, lines


def sh(cmd):
    try:
        return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30).stdout.decode(errors="replace").strip()
    except Exception as e:  # noqa: BLE001 -- machine info is best-effort
        return "unavailable (%s)" % e.__class__.__name__


def cpu_model():
    s = platform.system()
    if s == "Darwin":
        return sh(["sysctl", "-n", "machdep.cpu.brand_string"])
    if s == "Linux":
        try:
            with open("/proc/cpuinfo") as f:
                for line in f:
                    if line.lower().startswith(("model name", "hardware", "cpu model")):
                        return line.split(":", 1)[1].strip()
        except OSError:
            pass
        lscpu = sh(["lscpu"])
        for line in lscpu.splitlines():
            if line.startswith("Model name:"):
                return line.split(":", 1)[1].strip()
        return platform.processor() or "unknown"
    if s == "Windows":
        out = sh(["powershell", "-NoProfile", "-Command", "(Get-CimInstance Win32_Processor | Select-Object -First 1).Name"])
        return out or os.environ.get("PROCESSOR_IDENTIFIER", "unknown")
    return platform.processor() or "unknown"


def memory_bytes():
    s = platform.system()
    if s == "Darwin":
        out = sh(["sysctl", "-n", "hw.memsize"])
        return int(out) if out.isdigit() else None
    if s == "Linux":
        try:
            with open("/proc/meminfo") as f:
                for line in f:
                    if line.startswith("MemTotal:"):
                        return int(line.split()[1]) * 1024
        except OSError:
            return None
    if s == "Windows":
        out = sh(["powershell", "-NoProfile", "-Command", "(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory"])
        return int(out) if out.isdigit() else None
    return None


def os_version():
    s = platform.system()
    if s == "Darwin":
        return "macOS %s (%s)" % (sh(["sw_vers", "-productVersion"]), sh(["sw_vers", "-buildVersion"]))
    if s == "Linux":
        try:
            with open("/etc/os-release") as f:
                kv = dict(l.rstrip("\n").split("=", 1) for l in f if "=" in l)
            return "%s, kernel %s" % (kv.get("PRETTY_NAME", "Linux").strip('"'), platform.release())
        except OSError:
            return "Linux %s" % platform.release()
    return platform.platform()


def physical_cores():
    s = platform.system()
    if s == "Darwin":
        out = sh(["sysctl", "-n", "hw.physicalcpu"])
        return int(out) if out.isdigit() else None
    if s == "Linux":
        out = sh(["sh", "-c", "lscpu -p=Core,Socket 2>/dev/null | grep -v '^#' | sort -u | wc -l"])
        return int(out) if out.isdigit() and int(out) > 0 else None
    if s == "Windows":
        out = sh(["powershell", "-NoProfile", "-Command", "(Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfCores -Sum).Sum"])
        return int(out) if out.isdigit() else None
    return None


def version_of(path):
    out = sh([path, "--version"]).splitlines()
    return out[0] if out else "unknown"


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--corpus", required=True)
    ap.add_argument("--tool", action="append", required=True, help="NAME=PATH, e.g. ugrep=bin/ugrep")
    ap.add_argument("--select-string", metavar="PWSH", help="also time PowerShell's Select-String, run by this pwsh")
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--locale", default=None, help="LC_ALL for every tool (default: keep the environment)")
    ap.add_argument("--title", default=None, help="report heading (default: system and architecture)")
    ap.add_argument("--json")
    ap.add_argument("--md")
    a = ap.parse_args()

    tools = []
    for t in a.tool:
        name, _, path = t.partition("=")
        if not path:
            ap.error("--tool %r is not NAME=PATH" % t)
        tools.append((name, path))
    if a.select_string:
        tools.append((SELECT_STRING, a.select_string))

    env = dict(os.environ)
    if a.locale:
        env["LC_ALL"] = a.locale

    mem = memory_bytes()
    machine = {
        "cpu": cpu_model(),
        "arch": platform.machine(),
        "logical_cpus": os.cpu_count(),
        "physical_cores": physical_cores(),
        "memory_gib": round(mem / 2**30, 1) if mem else None,
        "os": os_version(),
        "python": platform.python_version(),
        "runner": {k: os.environ[k] for k in ("RUNNER_NAME", "RUNNER_OS", "RUNNER_ARCH", "ImageOS", "ImageVersion", "RUNNER_ENVIRONMENT") if k in os.environ},
        "locale": env.get("LC_ALL") or env.get("LANG") or "unset",
        "date_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    corpus = {"path": os.path.basename(a.corpus), "bytes": os.path.getsize(a.corpus), "sha256": sha256(a.corpus)}
    versions = {name: version_of(path) for name, path in tools}
    startup = None
    if a.select_string:
        # every Select-String timing includes starting pwsh; this is that cost alone
        # 每個 Select-String 的時間都包含啟動 pwsh；這是單獨啟動的成本
        with tempfile.TemporaryDirectory() as tmp:
            cmd = [a.select_string, "-NoProfile", "-NonInteractive", "-Command", "exit 0"]
            run(cmd, os.path.join(tmp, "out"), env)
            startup = round(statistics.median(run(cmd, os.path.join(tmp, "out"), env)[0] for _ in range(a.runs)), 4)

    results = []
    mismatches = 0
    with tempfile.TemporaryDirectory() as tmp:
        out_path = os.path.join(tmp, "out")
        for label, args, spec in CASES:
            row = {"case": label, "args": args, "tools": {}}
            for name, path in tools:
                if name == SELECT_STRING:
                    cmd = select_string_cmd(path, spec, a.corpus)
                else:
                    cmd = [path] + args + [a.corpus]
                run(cmd, out_path, env)  # warm-up: the corpus is read from the page cache afterwards
                times, lines = [], None
                for _ in range(a.runs):
                    dt, n = run(cmd, out_path, env)
                    times.append(dt)
                    lines = n
                row["tools"][name] = {"min_s": round(min(times), 4), "median_s": round(statistics.median(times), 4), "lines": lines}
            counts = {v["lines"] for v in row["tools"].values()}
            row["agree"] = len(counts) == 1
            mismatches += not row["agree"]
            results.append(row)
            print("%-22s %s%s" % (label, "  ".join("%s %.3fs" % (n, row["tools"][n]["median_s"]) for n, _ in tools),
                                  "" if row["agree"] else "  MISMATCH %s" % {n: row["tools"][n]["lines"] for n, _ in tools}),
                  file=sys.stderr)

    report = {"machine": machine, "corpus": corpus, "versions": versions, "runs": a.runs, "results": results}
    if startup is not None:
        report["pwsh_startup_s"] = startup
    if a.json:
        with open(a.json, "w") as f:
            json.dump(report, f, indent=2)
    if a.md:
        names = [n for n, _ in tools]
        L = ["## %s" % (a.title or "%s %s" % (platform.system(), machine["arch"])), ""]
        L.append("| Machine | |")
        L.append("|---|---|")
        L.append("| CPU | %s |" % machine["cpu"])
        L.append("| Cores (physical / logical) | %s / %s |" % (machine["physical_cores"], machine["logical_cpus"]))
        L.append("| Memory | %s GiB |" % machine["memory_gib"])
        L.append("| OS | %s |" % machine["os"])
        if machine["runner"]:
            L.append("| Runner | %s |" % ", ".join("%s=%s" % kv for kv in sorted(machine["runner"].items())))
        L.append("| Locale | %s |" % machine["locale"])
        L.append("| Corpus | %s, %d bytes, sha256 `%s` |" % (corpus["path"], corpus["bytes"], corpus["sha256"]))
        for n in names:
            L.append("| %s | `%s` |" % (n, versions[n]))
        if startup is not None:
            L.append("| pwsh startup, included in every select-string time | %.3f s |" % startup)
        L.append("| Date (UTC) | %s |" % machine["date_utc"])
        L.append("")
        L.append("Median of %d runs after one warm-up, seconds (output lines in parentheses)." % a.runs)
        L.append("")
        L.append("| Case | Arguments | " + " | ".join(names) + " |")
        L.append("|---|---|" + "---|" * len(names))
        for r in results:
            cells = ["%.3f (%d)" % (r["tools"][n]["median_s"], r["tools"][n]["lines"]) for n in names]
            L.append("| %s%s | `%s` | %s |" % (r["case"], "" if r["agree"] else " **MISMATCH**",
                                              " ".join(r["args"]).replace("|", "\\|"), " | ".join(cells)))
        L.append("")
        with open(a.md, "w", encoding="utf-8") as f:
            f.write("\n".join(L))
    return 1 if mismatches else 0


if __name__ == "__main__":
    sys.exit(main())
