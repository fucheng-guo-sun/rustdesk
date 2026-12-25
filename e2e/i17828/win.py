# Issue 17828 on Windows: where RustDesk puts its main window when the saved frame has its title
# bar above a display that sits lower than its neighbour. Throwaway.
import ctypes, ctypes.wintypes as wt, os, re, shutil, subprocess, sys, time

u = ctypes.windll.user32
k = ctypes.windll.kernel32
u.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))

OUT = os.path.abspath(sys.argv[1])
BUILDS = [a.split('=', 1) for a in sys.argv[2:]]
os.makedirs(OUT, exist_ok=True)
RES = open(os.path.join(OUT, 'results.txt'), 'a', encoding='utf-8')
ROOT = os.path.join(os.environ['APPDATA'], 'RustDesk')
CFG = os.path.join(ROOT, 'config')
BAR = 28
fails = 0


def say(*a):
    s = ' '.join(str(x) for x in a)
    print(s, flush=True)
    RES.write(s + '\n')
    RES.flush()


class RECT(ctypes.Structure):
    _fields_ = [('l', wt.LONG), ('t', wt.LONG), ('r', wt.LONG), ('b', wt.LONG)]


class MONITORINFOEXW(ctypes.Structure):
    _fields_ = [('cbSize', wt.DWORD), ('rcMonitor', RECT), ('rcWork', RECT), ('dwFlags', wt.DWORD),
                ('szDevice', wt.WCHAR * 32)]


class DEVMODEW(ctypes.Structure):
    _fields_ = [('dmDeviceName', wt.WCHAR * 32), ('dmSpecVersion', wt.WORD), ('dmDriverVersion', wt.WORD),
                ('dmSize', wt.WORD), ('dmDriverExtra', wt.WORD), ('dmFields', wt.DWORD),
                ('dmPositionX', wt.LONG), ('dmPositionY', wt.LONG), ('dmDisplayOrientation', wt.DWORD),
                ('dmDisplayFixedOutput', wt.DWORD), ('dmColor', wt.SHORT), ('dmDuplex', wt.SHORT),
                ('dmYResolution', wt.SHORT), ('dmTTOption', wt.SHORT), ('dmCollate', wt.SHORT),
                ('dmFormName', wt.WCHAR * 32), ('dmLogPixels', wt.WORD), ('dmBitsPerPel', wt.DWORD),
                ('dmPelsWidth', wt.DWORD), ('dmPelsHeight', wt.DWORD), ('dmDisplayFlags', wt.DWORD),
                ('dmDisplayFrequency', wt.DWORD), ('dmICMMethod', wt.DWORD), ('dmICMIntent', wt.DWORD),
                ('dmMediaType', wt.DWORD), ('dmDitherType', wt.DWORD), ('dmReserved1', wt.DWORD),
                ('dmReserved2', wt.DWORD), ('dmPanningWidth', wt.DWORD), ('dmPanningHeight', wt.DWORD)]


MONCB = ctypes.WINFUNCTYPE(wt.BOOL, wt.HANDLE, wt.HANDLE, ctypes.c_void_p, wt.LPARAM)
WINCB = ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
u.EnumDisplayMonitors.argtypes = [wt.HANDLE, ctypes.c_void_p, MONCB, wt.LPARAM]
u.GetMonitorInfoW.argtypes = [wt.HANDLE, ctypes.c_void_p]
u.EnumWindows.argtypes = [WINCB, wt.LPARAM]
u.EnumDisplaySettingsW.argtypes = [wt.LPCWSTR, wt.DWORD, ctypes.c_void_p]
u.ChangeDisplaySettingsExW.argtypes = [wt.LPCWSTR, ctypes.c_void_p, wt.HWND, wt.DWORD, ctypes.c_void_p]
k.OpenProcess.restype = wt.HANDLE
k.OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
k.QueryFullProcessImageNameW.argtypes = [wt.HANDLE, wt.DWORD, wt.LPWSTR, ctypes.c_void_p]
k.CloseHandle.argtypes = [wt.HANDLE]


def monitors():
    res = []

    def cb(h, dc, rc, lp):
        mi = MONITORINFOEXW()
        mi.cbSize = ctypes.sizeof(mi)
        u.GetMonitorInfoW(h, ctypes.byref(mi))
        res.append(dict(dev=mi.szDevice, primary=bool(mi.dwFlags & 1),
                        mon=(mi.rcMonitor.l, mi.rcMonitor.t, mi.rcMonitor.r, mi.rcMonitor.b),
                        work=(mi.rcWork.l, mi.rcWork.t, mi.rcWork.r, mi.rcWork.b)))
        return True

    u.EnumDisplayMonitors(None, None, MONCB(cb), 0)
    return res


def place(dev, x, y):
    dm = DEVMODEW()
    dm.dmSize = ctypes.sizeof(DEVMODEW)
    if not u.EnumDisplaySettingsW(dev, 0xFFFFFFFF, ctypes.byref(dm)):
        return 'no current mode'
    dm.dmFields = 0x20
    dm.dmPositionX, dm.dmPositionY = x, y
    r1 = u.ChangeDisplaySettingsExW(dev, ctypes.byref(dm), None, 0x1 | 0x10000000, None)
    r2 = u.ChangeDisplaySettingsExW(None, None, None, 0, None)
    time.sleep(4)
    return '%d/%d' % (r1, r2)


def image(pid):
    h = k.OpenProcess(0x1000, False, pid)
    if not h:
        return ''
    buf = ctypes.create_unicode_buffer(1024)
    n = wt.DWORD(1024)
    ok = k.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n))
    k.CloseHandle(h)
    return buf.value if ok else ''


def rd_windows():
    res = []

    def cb(h, lp):
        if u.IsWindowVisible(h):
            pid = wt.DWORD()
            u.GetWindowThreadProcessId(h, ctypes.byref(pid))
            if os.path.basename(image(pid.value)).lower() == 'rustdesk.exe':
                r = RECT()
                u.GetWindowRect(h, ctypes.byref(r))
                if r.r - r.l >= 300 and r.b - r.t >= 200:
                    res.append((h, (r.l, r.t, r.r - r.l, r.b - r.t)))
        return True

    u.EnumWindows(WINCB(cb), 0)
    res.sort(key=lambda w: -w[1][2] * w[1][3])
    return res


def kill():
    subprocess.run(['taskkill', '/F', '/T', '/IM', 'rustdesk.exe'], capture_output=True)
    time.sleep(2)


def seed(x, y, w=800, h=600):
    shutil.rmtree(ROOT, ignore_errors=True)
    os.makedirs(CFG)
    frame = ('{"width":%d.0,"height":%d.0,"offsetWidth":%d.0,"offsetHeight":%d.0,'
             '"isMaximized":false,"isFullscreen":false}') % (w, h, x, y)
    with open(os.path.join(CFG, 'RustDesk2.toml'), 'w') as f:
        f.write("[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\n")
    with open(os.path.join(CFG, 'RustDesk_local.toml'), 'w') as f:
        f.write("[options]\nenable-check-update = 'N'\n\n[ui_flutter]\nwm_Main = '%s'\n" % frame)


def saved():
    try:
        m = re.search(r"wm_Main = '([^']*)'", open(os.path.join(CFG, 'RustDesk_local.toml')).read())
    except OSError:
        return 'no file'
    if not m:
        return 'none'
    v = m.group(1)
    g = lambda key: re.search('"%s":(-?[0-9.]+)' % key, v).group(1)
    return '(%s,%s %sx%s)' % (g('offsetWidth'), g('offsetHeight'), g('width'), g('height'))


def launch(app):
    subprocess.Popen([os.path.join(app, 'rustdesk.exe')], cwd=app, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL)
    end = time.time() + 120
    while time.time() < end and not rd_windows():
        time.sleep(1)
    time.sleep(7)
    w = rd_windows()
    return w[0] if w else (None, None)


def shot(name):
    try:
        from PIL import ImageGrab
        ImageGrab.grab(all_screens=True).save(os.path.join(OUT, name + '.png'))
    except Exception as e:
        say('   (screenshot failed: %s)' % e)


def bar_on_display(rect):
    if not rect:
        return False
    x, y, w, h = rect
    for m in monitors():
        l, t, r, b = m['work']
        if min(x + w, r) - max(x, l) >= 10 and min(y + BAR, b) - max(y, t) >= 10:
            return True
    return False


def fmt(rect):
    return '(%d,%d %dx%d)' % rect if rect else 'none'


def run(variant, app, name, x, y, want):
    global fails
    kill()
    seed(x, y)
    u.SetCursorPos(*CENTER)
    hwnd, rect = launch(app)
    at_saved = rect is not None and abs(rect[0] - x) <= 2 and abs(rect[1] - y) <= 2
    on = bar_on_display(rect)
    shot('%s-%s' % (variant, name))
    ok = {'saved': at_saved and on, 'reachable': on, 'any': True}[want]
    fails += 0 if ok else 1
    say('%s | %s | %s | saved=(%d,%d 800x600) | window=%s | at the saved place: %s | title bar on a display: %s'
        % ('ok  ' if ok else 'FAIL', variant, name, x, y, fmt(rect), 'yes' if at_saved else 'no',
           'yes' if on else 'no'))
    kill()


def drag_case(variant, app):
    kill()
    seed(100, 100)
    u.SetCursorPos(*CENTER)
    hwnd, rect = launch(app)
    if not rect:
        say('FAIL | %s | dragged-above-top | no window' % variant)
        return
    x0, y0 = rect[0] + 400, rect[1] + 25
    u.SetCursorPos(x0, y0)
    time.sleep(0.4)
    u.mouse_event(0x0002, 0, 0, 0, 0)
    time.sleep(0.3)
    for i in range(1, 41):
        u.SetCursorPos(x0, int(y0 + (1 - y0) * i / 40))
        u.mouse_event(0x0001, 0, 0, 0, 0)
        time.sleep(0.03)
    time.sleep(0.6)
    u.mouse_event(0x0004, 0, 0, 0, 0)
    time.sleep(1.5)
    w = rd_windows()
    rect1 = w[0][1] if w else None
    zoomed = bool(u.IsZoomed(w[0][0])) if w else False
    time.sleep(4)
    s = saved()
    shot('%s-dragged-above-top-1' % variant)
    kill()
    u.SetCursorPos(*CENTER)
    hwnd, rect2 = launch(app)
    shot('%s-dragged-above-top-2' % variant)
    say('info | %s | dragged-above-top | start=%s | pressed at y=%d, released at y=1 | after the drag=%s maximized=%s '
        '| saved=%s | after a restart=%s | title bar on a display: %s'
        % (variant, fmt(rect), y0, fmt(rect1), zoomed, s, fmt(rect2), 'yes' if bar_on_display(rect2) else 'no'))
    kill()


end = time.time() + 60
while time.time() < end and len(monitors()) < 2:
    time.sleep(2)
ms = monitors()
if len(ms) < 2:
    say('FAIL | only %d display(s): %s' % (len(ms), ms))
    sys.exit(1)
P = [m for m in ms if m['primary']][0]
V = [m for m in ms if not m['primary']][0]
vw, vh = V['mon'][2] - V['mon'][0], V['mon'][3] - V['mon'][1]
say('displays at the start: %s' % ms)
say('move the second display to (%d, 300): ChangeDisplaySettingsEx -> %s' % (-vw, place(V['dev'], -vw, 300)))
ms = monitors()
for m in ms:
    say('display %s%s: frame=%s work=%s' % (m['dev'].replace('\\\\.\\', ''), ' (primary)' if m['primary'] else '',
                                             m['mon'], m['work']))
P = [m for m in ms if m['primary']][0]
V = [m for m in ms if not m['primary']][0]
CENTER = ((P['mon'][0] + P['mon'][2]) // 2, (P['mon'][1] + P['mon'][3]) // 2)
vl, vt = V['mon'][0], V['mon'][1]
if vt < 200:
    say('FAIL | the second display is not lower than the primary one')
    sys.exit(1)

for variant, app in BUILDS:
    app = os.path.abspath(app)
    # The reported case: the top of the window is 200 px above the left display.
    run(variant, app, 'titlebar-above-left-display', vl + 100, vt - 200, 'any' if variant == 'before' else 'reachable')
    # Ordinary cases that must not change.
    run(variant, app, 'on-left-display', vl + 100, vt + 50, 'saved')
    run(variant, app, 'across-two-displays', -400, vt + 50, 'saved')
    run(variant, app, 'top-10px-above-primary', 100, -10, 'saved')
    drag_case(variant, app)

say('done, %d failure(s)' % fails)
sys.exit(1 if fails else 0)
