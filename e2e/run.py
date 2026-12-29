#!/usr/bin/env python3
"""run.py rates|disk: uploads with client::io_loop of master and of the PR to the released 1.5.5.
Only for a throwaway Windows runner: it replaces RustDesk's settings."""

import ctypes
import json
import os
import statistics
import subprocess
import sys
import time
from ctypes import wintypes
from pathlib import Path

ROOT = Path.cwd()
WORK = Path(os.environ.get("E2E_WORK", r"C:\e2e-work"))
OUT = ROOT / "results"
CONFIG = Path(os.environ["APPDATA"]) / "RustDesk/config"
LOGS = Path(os.environ["APPDATA"]) / "RustDesk/log"
EXE = ROOT / "app/rustdesk.exe"
QUIET = {"stdin": subprocess.DEVNULL, "stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}
MIB = 1 << 20


class Counters(ctypes.Structure):
    _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD)] + [
        (n, ctypes.c_size_t)
        for n in "PeakWorkingSetSize WorkingSetSize QPP QP QPNP QNP PagefileUsage PeakPagefileUsage PrivateUsage".split()
    ]


def private_mb(proc):
    c = Counters()
    c.cb = ctypes.sizeof(c)
    ok = ctypes.windll.psapi.GetProcessMemoryInfo(wintypes.HANDLE(int(proc._handle)), ctypes.byref(c), c.cb)
    return c.PrivateUsage / 1e6 if ok else -1


def shell(*args):
    return subprocess.run(args, capture_output=True, text=True, errors="replace").stdout


def wait_for(test, seconds, step=0.1):
    end = time.monotonic() + seconds
    while not test():
        if time.monotonic() > end:
            return False
        time.sleep(step)
    return True


def listening():
    return any(":21118 " in l and "LISTENING" in l for l in shell("netstat", "-an").splitlines())


def kill():
    shell("taskkill", "/F", "/T", "/IM", "rustdesk.exe")
    wait_for(lambda: not listening(), 20)


def start_host():
    kill()
    CONFIG.mkdir(parents=True, exist_ok=True)
    (CONFIG / "RustDesk.toml").write_text(f"id = '100000001'\npassword = '{os.environ['E2E_PASSWORD']}'\n")
    (CONFIG / "RustDesk2.toml").write_text("[options]\ndirect-server = 'Y'\ncustom-rendezvous-server = '127.0.0.1'\n")
    host = subprocess.Popen([EXE, "--server"], **QUIET)
    assert wait_for(listening, 90), "the host does not listen"
    time.sleep(6)
    cm = subprocess.Popen([EXE, "--cm"], **QUIET)
    assert wait_for(lambda: any(n.lower() == "rustdesk\\query_cm" for n in os.listdir("\\\\.\\pipe\\")), 60), "no cm"
    time.sleep(2)
    return host, cm


def size_of(path):
    try:
        with open(path, "rb") as f:
            return f.seek(0, os.SEEK_END)
    except OSError:
        return 0


def upload(build, payload, target, timer, address="127.0.0.1:21118", sample=False):
    host, cm = start_host()
    part = Path(f"{target}.download")
    for p in (Path(target), part, Path(f"{target}.digest")):
        p.unlink(missing_ok=True)
    result = WORK / "seconds.txt"
    result.unlink(missing_ok=True)
    base = private_mb(host)
    client = subprocess.Popen([ROOT / f"clients/upload-{build}.exe", address, payload, target, timer, result], **QUIET)
    start, rows, peak, peak_cm = None, [], base, 0
    while client.poll() is None:
        size = size_of(part)
        if start is None and size:
            start = time.monotonic()
        mem = private_mb(host)
        peak, peak_cm = max(peak, mem), max(peak_cm, private_mb(cm))
        if start is not None and sample and (not rows or time.monotonic() - start >= rows[-1][0] + 5):
            rows.append([round(time.monotonic() - start, 1), size // 1_000_000, round(mem)])
        time.sleep(0.1)
    seconds = float(result.read_text()) if result.exists() else None
    r = dict(build=build, timer=timer, seconds=seconds, base_mb=round(base), peak_mb=round(peak), peak_cm_mb=round(peak_cm))
    r["ok"] = size_of(target) == os.path.getsize(payload)
    if seconds:
        r["mb_s"] = round(os.path.getsize(payload) / seconds / 1e6, 1)
    if sample:
        r["samples"] = rows
    kill()
    return r


def payload(mib, sparse=False):
    path = WORK / f"payload-{mib}.zip"
    if not path.exists():
        with open(path, "wb") as f:
            if sparse:
                f.truncate(mib * MIB)
            else:
                chunk = os.urandom(16 * MIB)
                for _ in range(mib // 16):
                    f.write(chunk)
    return path


def report(rows):
    OUT.mkdir(exist_ok=True)
    (OUT / f"{sys.argv[1]}.json").write_text(json.dumps(rows, indent=1))


def rates():
    rows = []
    file = payload(512)
    small = payload(96)
    cases = [("full", "default", None), ("full", "1ms", None)] + [(f"{r} MB/s", "default", r) for r in (3, 6, 12, 25, 50)]
    for n in range(3):
        for name, timer, rate in cases:
            for build in ("master", "pr"):
                link, address, f = None, "127.0.0.1:21118", file
                if rate:
                    f = small if rate < 20 else file
                    address = "127.0.0.1:31118"
                    link = subprocess.Popen([ROOT / "e2e/bench/target/release/timerbench.exe", "relay", address, "127.0.0.1:21118", str(rate * 1_000_000), "10"], **QUIET)
                r = upload(build, f, str(WORK / "received.zip"), timer, address)
                if link:
                    link.kill()
                r["link"] = name
                rows.append(r)
                print(json.dumps(r), flush=True)
                report(rows)
    for name, timer, _ in cases:
        for build in ("master", "pr"):
            mine = [r["mb_s"] for r in rows if r["link"] == name and r["timer"] == timer and r["build"] == build and r["ok"]]
            print(f"RESULT {name:8} timer={timer:7} {build:6} {len(mine)}/3 ok MB/s {mine} median {statistics.median(mine) if mine else None}")
    return all(r["ok"] for r in rows)


def disk():
    rows = []
    file = payload(int(os.environ.get("E2E_DISK_MIB", "8192")), sparse=True)
    targets = [("local", str(WORK / "received.zip"))]
    if os.environ.get("E2E_SHARE"):
        targets += [("slow", os.environ["E2E_SHARE"] + "\\received.zip")]
    for n in range(2):
        for name, target in targets:
            for build in ("master", "pr"):
                r = upload(build, file, target, "1ms", sample=True)
                r["disk"] = name
                rows.append(r)
                print(json.dumps(r), flush=True)
                report(rows)
    return all(r["ok"] for r in rows)


WORK.mkdir(exist_ok=True)
ok = {"rates": rates, "disk": disk}[sys.argv[1]]()
for log in LOGS.rglob("*.log"):
    text = log.read_text(encoding="utf-8", errors="replace").replace(os.environ["E2E_PASSWORD"], "***")
    (OUT / f"log-{log.parent.name}-{log.name}").write_text("\n".join(text.splitlines()[-80:]), encoding="utf-8")
sys.exit(0 if ok else 1)
