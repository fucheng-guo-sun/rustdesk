#!/usr/bin/env python3
# rbench.py BINDIR OUT TAG ROUNDS MIB WORKERS CC VARIANT...
#   Interleaved runs of BINDIR/rd-throughput-<variant>; one JSON line per run with the program's own figures
#   plus wall time, CPU time and peak memory of the process as the OS reports them.
import json, os, re, subprocess, sys, threading, time

bindir, out, tag, rounds, mib, workers, cc = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5], sys.argv[6], sys.argv[7]
variants = sys.argv[8:]
exe = '.exe' if os.name == 'nt' else ''
pat = re.compile(r'([\d.]+) MB in ([\d.]+) s = ([\d.]+) MB/s')


def run(cmd):
    t0 = time.time()
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    timer = threading.Timer(420, p.kill)
    timer.start()
    text = p.stdout.read().decode(errors='replace')
    if os.name == 'nt':
        import ctypes
        from ctypes import wintypes
        p.wait()
        rc = p.returncode
        h = wintypes.HANDLE(int(p._handle))
        ft = [wintypes.FILETIME() for _ in range(4)]
        k32 = ctypes.windll.kernel32
        k32.GetProcessTimes.argtypes = [wintypes.HANDLE] + [ctypes.c_void_p] * 4
        k32.GetProcessTimes(h, *[ctypes.byref(f) for f in ft])
        cpu = sum((f.dwHighDateTime << 32 | f.dwLowDateTime) for f in ft[2:]) / 1e7

        class PMC(ctypes.Structure):
            _fields_ = [('cb', wintypes.DWORD), ('PageFaultCount', wintypes.DWORD)] + [
                (n, ctypes.c_size_t) for n in ('PeakWorkingSetSize', 'WorkingSetSize', 'QuotaPeakPagedPoolUsage',
                                               'QuotaPagedPoolUsage', 'QuotaPeakNonPagedPoolUsage',
                                               'QuotaNonPagedPoolUsage', 'PagefileUsage', 'PeakPagefileUsage')]
        pmc = PMC()
        pmc.cb = ctypes.sizeof(pmc)
        psapi = ctypes.windll.psapi
        psapi.GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD]
        psapi.GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb)
        rss = pmc.PeakWorkingSetSize / 1048576.0
    else:
        _, status, ru = os.wait4(p.pid, 0)
        rc = os.waitstatus_to_exitcode(status)
        p.returncode = rc
        cpu = ru.ru_utime + ru.ru_stime
        rss = ru.ru_maxrss / (1048576.0 if sys.platform == 'darwin' else 1024.0)
    timer.cancel()
    return rc, text, time.time() - t0, cpu, rss


for r in range(rounds):
    k = r % len(variants)
    for v in variants[k:] + variants[:k]:
        rc, text, wall, cpu, rss = run([os.path.join(bindir, 'rd-throughput-' + v + exe), mib, workers, cc])
        mb = int(mib) * 1.048576
        rec = dict(tag=tag, variant=v, round=r, mib=int(mib), workers=int(workers), cc=cc, exit=rc,
                   wall=round(wall, 2), cpu_total=round(cpu, 2), maxrss_mb=round(rss, 1),
                   cpu_ms_per_mb=round(cpu * 1000 / mb, 1))
        m = pat.search(text)
        if m:
            rec.update(secs=float(m.group(2)), mbps=float(m.group(3)))
        if not m or rc != 0:
            rec['output'] = text[-400:]
        with open(out, 'a') as f:
            f.write(json.dumps(rec) + '\n')
        print(json.dumps(rec), flush=True)
        time.sleep(1)
