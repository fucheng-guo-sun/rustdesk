"""Screenshot of the View Camera window. usage: shot.py <png>"""
import ctypes, ctypes.wintypes as wt, sys
from PIL import ImageGrab, ImageStat
u = ctypes.windll.user32
u.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
res = []
CB = ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
def cb(h, _):
    if u.IsWindowVisible(h):
        t = ctypes.create_unicode_buffer(256); u.GetWindowTextW(h, t, 256)
        c = ctypes.create_unicode_buffer(256); u.GetClassNameW(h, c, 256)
        r = wt.RECT(); u.GetWindowRect(h, ctypes.byref(r))
        if 'FLUTTER' in c.value.upper() and r.right - r.left > 200:
            res.append((h, t.value, (r.left, r.top, r.right, r.bottom)))
    return True
u.EnumWindows(CB(cb), 0)
print('windows:', [(('camera' if 'amera' in t else 'other'), r) for _, t, r in res])
cam = [w for w in res if '127.0.0.1' in w[1] or 'amera' in w[1]] or res
if cam:
    h, _, r = cam[0]
    u.ShowWindow(h, 9); u.SetForegroundWindow(h)
    import time; time.sleep(2)
    u.GetWindowRect(h, ctypes.byref(q := wt.RECT()))
    im = ImageGrab.grab(bbox=(max(0, q.left), max(0, q.top), q.right, q.bottom), all_screens=True)
    im.save(sys.argv[1])
    print('picture', im.size, 'colour spread', [round(s) for s in ImageStat.Stat(im.convert('RGB')).stddev])
