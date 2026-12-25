# Issue 17828 on Windows with display scaling: does the main window come back with its tab bar in
# reach? The tab bar is 28 logical px, the saved frame and the work areas are physical px. Throwaway.
import os, sys, time
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'win.py'), encoding='utf-8').read()
exec(src.split('\nend = time.time() + 60\n')[0])
import disp

u.GetDpiForWindow.argtypes = [wt.HWND]
u.GetDpiForWindow.restype = wt.UINT
TABLE = []


def visible_bar(rect, scale):
    """Height in px of the part of the real tab bar that is on a work area at least 10 px wide."""
    x, y, w, h = rect
    best = 0
    for m in monitors():
        l, t, r, b = m['work']
        if min(x + w, r) - max(x, l) >= 10:
            best = max(best, min(y + BAR * scale, b) - max(y, t))
    return max(0, round(best))


def case(layout, variant, app, name, x, y, want):
    global fails
    kill()
    seed(x, y)
    u.SetCursorPos(*CENTER)
    hwnd, rect = launch(app)
    if not rect:
        fails += 1
        say('FAIL | %s | %s | %s | no window' % (layout, variant, name))
        return
    scale = u.GetDpiForWindow(hwnd) / 96
    at_saved = abs(rect[0] - x) <= 2 and abs(rect[1] - y) <= 2
    vis = visible_bar(rect, scale)
    got = ('kept' if at_saved else 'moved') + (', bar in reach' if vis >= 10 else ', BAR OUT OF REACH')
    ok = variant == 'before' or got == want
    fails += 0 if ok else 1
    shot('%s-%s-%s' % (layout.replace('/', '-'), variant, name))
    say('%s | %s | %s | %s | saved=(%d,%d) | window=%s at %d%% | tab bar %d px, %d px of it on a display | %s (want %s)'
        % ('ok  ' if ok else 'FAIL', layout, variant, name, x, y, fmt(rect), scale * 100, round(BAR * scale), vis, got, want))
    kill()


end = time.time() + 60
while time.time() < end and len(monitors()) < 2:
    time.sleep(2)
V = [d['name'] for d in disp.devices() if d['active'] and d['amyuni']][0]
P = [d['name'] for d in disp.devices() if d['active'] and not d['amyuni']][0]
say('modes of the main display: %s' % disp.modes(P))
say('set 1600x1200 on it: %s; 2560x1440 on the virtual one: %s' % (disp.set_mode(P, 1600, 1200), disp.set_mode(V, 2560, 1440)))
time.sleep(5)


def layout(ps, vs, vy):
    global CENTER
    rc = [disp.set_scale(P, ps), disp.set_scale(V, vs)]
    time.sleep(4)
    vw = [m for m in monitors() if m['dev'] == V][0]['mon']
    r = place(V, -(vw[2] - vw[0]), vy)
    now = {d['name']: d for d in disp.devices()}
    name = '%d/%d' % (now[P]['dpi'] * 100 // 96, now[V]['dpi'] * 100 // 96)
    say('--- main display %s%% (%s), second display %s%% (%s) at %s; rc %s %s'
        % (name.split('/')[0], now[P]['mode'], name.split('/')[1], now[V]['mode'], now[V]['pos'], rc, r))
    if (now[P]['dpi'], now[V]['dpi']) != (ps * 96 // 100, vs * 96 // 100):
        say('SKIP | the scales asked for (%d/%d) were not taken; allowed: %s %s' % (ps, vs, disp.get_scale(P), disp.get_scale(V)))
        return None
    ms = {m['dev']: m['mon'] for m in monitors()}
    CENTER = ((ms[P][0] + ms[P][2]) // 2, (ms[P][1] + ms[P][3]) // 2)
    return name, ms


KEPT, MOVED = 'kept, bar in reach', 'moved, bar in reach'
for ps, vs, vy in ((100, 100, 300), (150, 150, 300), (100, 200, 300), (100, 200, -900), (150, 100, 300), (125, 200, -900)):
    got = layout(ps, vs, vy)
    if not got:
        continue
    name, ms = got
    # The window goes to the display that sits lower: only its top is above that display.
    low, s = (V, vs / 100) if vy > 0 else (P, ps / 100)
    x, top, bar = ms[low][0] + 200, ms[low][1], round(BAR * s)
    for variant, app in BUILDS:
        app = os.path.abspath(app)
        case(name, variant, app, 'low-display-%d-bar-half-visible' % (s * 100), x, top - (bar - 16), KEPT)
        case(name, variant, app, 'low-display-%d-bar-just-off' % (s * 100), x, top - bar - 11, MOVED)
        case(name, variant, app, 'low-display-%d-far-off' % (s * 100), x, top - 200, MOVED)
        case(name, variant, app, 'low-display-%d-inside' % (s * 100), x, top + 60, KEPT)
say('done, %d failure(s)' % fails)
sys.exit(0)
