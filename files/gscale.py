#!/usr/bin/env python3
# gscale.py <scale> : scale of the only monitor on GNOME
import sys, gi
gi.require_version('Gio', '2.0')
from gi.repository import Gio, GLib
b = Gio.bus_get_sync(Gio.BusType.SESSION); N, P = 'org.gnome.Mutter.DisplayConfig', '/org/gnome/Mutter/DisplayConfig'
call = lambda m, a, t=None: b.call_sync(N, P, N, m, a, t, 0, 8000, None).unpack()
ser, mons, logi, props = call('GetCurrentState', None); want = float(sys.argv[1]); (conn, *_), modes, _ = mons[0]
m = [x for x in modes if (x[1], x[2]) == (1920, 1080)][0]; sc = min(m[5], key=lambda s: abs(s - want))
call('ApplyMonitorsConfig', GLib.Variant('(uua(iiduba(ssa{sv}))a{sv})', (ser, 1, [(0, 0, sc, 0, True, [(conn, m[0], {})])], {})))
print('scale', sc, 'of', [round(s, 3) for s in m[5]])
