#!/usr/bin/env python3
"""fork/bench/bench.py -- time ugrep, GNU grep and BSD grep on one corpus.

    python3 -I fork/bench/bench.py --corpus FILE --tool NAME=PATH [--tool ...]
                                   [--select-string PWSH] [--sink file|both]
                                   [--runs 5] [--json OUT.json] [--md OUT.md]

--select-string also times PowerShell's Select-String on the same searches,
written in its own syntax (see CASES); pwsh starts once per run, and the report
gives that startup cost by itself.
--sink both times every case twice per tool: output to a file, and output to
the null device (/dev/null, NUL on Windows), the way a benchmark that writes
"> /dev/null" would run it. GNU grep and ugrep notice a /dev/null stdout and
stop at the first match, so the two columns show how far such a benchmark is
off. Line counts, and MISMATCH, come from the file runs only: nothing can be
counted on the null device.
--sink both 讓每個工具的每個案例跑兩種：輸出到檔案，以及輸出到 null 裝置（/dev/null，
Windows 上是 NUL），也就是一個寫 "> /dev/null" 的 benchmark 的跑法。GNU grep 與 ugrep 會察覺
stdout 是 /dev/null 而在第一個命中就停，所以兩欄並列就看得出那種 benchmark 偏差多少。行數與
MISMATCH 只看輸出到檔案的那幾次：null 裝置上數不到任何東西。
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


def select_string_cmd(pwsh, spec, corpus, out_path):
    """pwsh command line for one case; it writes what grep would print to out_path.

    The lines go through one buffered StreamWriter, not to stdout: pwsh sends
    each string on stdout through Out-Default and the host one write at a
    time, about 35 us a line on a GitHub Windows runner (run 48717869255:
    27.6 s for 750,000 lines, 106 s for 3,000,000, where the search alone is
    about 1 s). That measures the console host, not Select-String.
    輸出經由單一個有緩衝的 StreamWriter 寫入，而不是 stdout：pwsh 寫到 stdout 的每個字串都要
    經過 Out-Default 與 host、一行寫一次，在 GitHub Windows runner 上每行約 35 微秒（run
    48717869255：75 萬行 27.6 秒、300 萬行 106 秒，而搜尋本身約 1 秒）。那量的是 console
    host，不是 Select-String。
    """
    ss = "Select-String -LiteralPath %s -Pattern %s" % (ps_quote(corpus), ps_quote(spec["pat"]))
    if spec.get("simple"):
        ss += " -SimpleMatch"
    if spec.get("cs"):
        ss += " -CaseSensitive"
    if spec.get("invert"):
        ss += " -NotMatch"
    out = spec.get("out", "lines")
    if out == "count":
        body = "$w.WriteLine((%s | Measure-Object).Count)" % ss
    elif out == "only":
        body = "foreach ($m in (%s -AllMatches)) { foreach ($x in $m.Matches) { $w.WriteLine($x.Value) } }" % ss
    else:
        body = "foreach ($l in (%s -Raw)) { $w.WriteLine($l) }" % ss
    # out_path None: the null sink, a writer on Stream.Null
    # out_path 為 None：null sink，寫入 Stream.Null 的 writer
    target = "[IO.Stream]::Null" if out_path is None else "%s, $false" % ps_quote(out_path)
    script = ("$ProgressPreference='SilentlyContinue'; "
              "$w = [IO.StreamWriter]::new(%s, [Text.UTF8Encoding]::new($false), 1MB); "
              "try { %s } finally { $w.Close() }" % (target, body))
    return [pwsh, "-NoProfile", "-NonInteractive", "-Command", script]

def run(cmd, out_path, env, writes_itself=False):
    """Time cmd; its output lands in out_path, from stdout unless writes_itself."""
    if writes_itself:
        if os.path.exists(out_path):
            os.remove(out_path)
        t = time.perf_counter()
        p = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, env=env)
        dt = time.perf_counter() - t
    else:
        with open(out_path, "wb") as out:
            t = time.perf_counter()
            p = subprocess.run(cmd, stdout=out, stderr=subprocess.PIPE, env=env)
            dt = time.perf_counter() - t
    check_exit(cmd, p, writes_itself)
    return dt, output_digest(out_path)


def check_exit(cmd, p, is_pwsh):
    # grep exits 1 for "no match"; pwsh -Command exits 1 when the script failed
    # grep 以 1 表示「沒有命中」；pwsh -Command 以 1 表示腳本失敗
    if p.returncode not in ((0,) if is_pwsh else (0, 1)):
        raise RuntimeError("%s exited %d: %s" % (" ".join(cmd), p.returncode, p.stderr.decode(errors="replace").strip()))


def output_digest(path):
    """(lines, sha256) of the output with CRLF read as LF.

    The tools must print the same text, not only the same number of lines:
    every -c prints one line, whatever the count in it. CRLF is folded
    because StreamWriter.WriteLine on Windows ends lines with it.
    各工具必須印出相同的文字，而不只是相同的行數：每個 -c 都只印一行，不論裡面的數字是多少。
    CRLF 視同 LF，因為 Windows 上 StreamWriter.WriteLine 以它結尾。
    """
    h = hashlib.sha256()
    lines = 0
    carry = b""
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            b = carry + b
            carry = b"\r" if b.endswith(b"\r") else b""
            if carry:
                b = b[:-1]
            b = b.replace(b"\r\n", b"\n")
            lines += b.count(b"\n")
            h.update(b)
    h.update(carry)
    return lines, h.hexdigest()


def run_null(cmd, env, is_pwsh=False):
    """Time cmd with stdout on the null device itself, as "> /dev/null" does."""
    with open(os.devnull, "wb") as out:
        t = time.perf_counter()
        p = subprocess.run(cmd, stdout=out, stderr=subprocess.PIPE, env=env)
        dt = time.perf_counter() - t
    check_exit(cmd, p, is_pwsh)
    return dt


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
    ap.add_argument("--sink", choices=("file", "both"), default="file",
                    help="both: also time each case with output on the null device")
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
                own = name == SELECT_STRING
                cmd = select_string_cmd(path, spec, a.corpus, out_path) if own else [path] + args + [a.corpus]
                run(cmd, out_path, env, own)  # warm-up: the corpus is read from the page cache afterwards
                times, digests = [], set()
                for _ in range(a.runs):
                    dt, (lines, digest) = run(cmd, out_path, env, own)
                    times.append(dt)
                    digests.add(digest)
                # a tool that prints different text on different runs disagrees with itself
                # 同一工具不同次執行印出不同文字，就是與自己不一致
                row["tools"][name] = {"min_s": round(min(times), 4), "median_s": round(statistics.median(times), 4),
                                      "lines": lines, "sha256": digest if len(digests) == 1 else "unstable"}
                if a.sink == "both":
                    ncmd = select_string_cmd(path, spec, a.corpus, None) if own else cmd
                    run_null(ncmd, env, own)
                    nt = [run_null(ncmd, env, own) for _ in range(a.runs)]
                    row["tools"][name].update(null_min_s=round(min(nt), 4), null_median_s=round(statistics.median(nt), 4))
            outputs = {v["sha256"] for v in row["tools"].values()}
            row["agree"] = len(outputs) == 1 and "unstable" not in outputs
            mismatches += not row["agree"]
            results.append(row)
            print("%-22s %s%s" % (label, "  ".join("%s %.3fs" % (n, row["tools"][n]["median_s"]) for n, _ in tools),
                                  "" if row["agree"] else "  MISMATCH %s" % {n: "%d lines %s" % (row["tools"][n]["lines"], row["tools"][n]["sha256"][:12]) for n, _ in tools}),
                  file=sys.stderr)

    report = {"machine": machine, "corpus": corpus, "versions": versions, "runs": a.runs, "sink": a.sink, "results": results}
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
        both = a.sink == "both"
        if both:
            L.append("Median of %d runs after one warm-up, seconds: output to a file, then to %s "
                     "(output lines, counted from the file, in parentheses)." % (a.runs, os.devnull))
        else:
            L.append("Median of %d runs after one warm-up, seconds (output lines in parentheses; every tool printed the same text unless MISMATCH)." % a.runs)
        L.append("")
        heads = ["%s file | %s null" % (n, n) for n in names] if both else names
        L.append("| Case | Arguments | " + " | ".join(heads) + " |")
        L.append("|---|---|" + "---|" * (len(names) * (2 if both else 1)))
        for r in results:
            if both:
                cells = ["%.3f (%d) | %.3f" % (r["tools"][n]["median_s"], r["tools"][n]["lines"], r["tools"][n]["null_median_s"]) for n in names]
            else:
                cells = ["%.3f (%d)" % (r["tools"][n]["median_s"], r["tools"][n]["lines"]) for n in names]
            L.append("| %s%s | `%s` | %s |" % (r["case"], "" if r["agree"] else " **MISMATCH**",
                                              " ".join(r["args"]).replace("|", "\\|"), " | ".join(cells)))
        L.append("")
        with open(a.md, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(L))
    return 1 if mismatches else 0


if __name__ == "__main__":
    sys.exit(main())
