#!/usr/bin/env python3
# traymenu.py <label> : clicks an entry of RustDesk's tray menu through its D-Bus menu, as plasmashell does
import sys, gi
gi.require_version('Gio', '2.0')
from gi.repository import Gio, GLib
b = Gio.bus_get_sync(Gio.BusType.SESSION)
def call(dest, path, iface, m, args=None): return b.call_sync(dest, path, iface, m, args, None, 0, 5000, None).unpack()
def prop(dest, path, iface, p): return call(dest, path, 'org.freedesktop.DBus.Properties', 'Get', GLib.Variant('(ss)', (iface, p)))[0]
for item in prop('org.kde.StatusNotifierWatcher', '/StatusNotifierWatcher', 'org.kde.StatusNotifierWatcher', 'RegisteredStatusNotifierItems'):
    dest, _, path = item.partition('/'); dest = dest.rstrip('@'); path = '/' + path; print('registered', item)
    if not dest:   # the GNOME extension lists the path only: ask every connection for it
        for n in call('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'ListNames')[0]:
            try:
                if n.startswith(':') and prop(n, path, 'org.kde.StatusNotifierItem', 'Id'): dest = n
            except GLib.Error: pass
    i = prop(dest, path, 'org.kde.StatusNotifierItem', 'Id'); menu = prop(dest, path, 'org.kde.StatusNotifierItem', 'Menu'); print('item', i, menu)
    if 'rustdesk' not in i.lower() and 'tray' not in i.lower(): continue
    _, (root, _, kids) = call(dest, menu, 'com.canonical.dbusmenu', 'GetLayout', GLib.Variant('(iias)', (0, -1, [])))
    for k in kids:
        n, p, _ = k; print('  entry', n, p.get('label'))
        if (p.get('label') or '').replace('_', '').lower().startswith(sys.argv[1].lower()):
            b.call_sync(dest, menu, 'com.canonical.dbusmenu', 'Event', GLib.Variant('(isvu)', (n, 'clicked', GLib.Variant('s', ''), 0)), None, 0, 5000, None); print('  clicked', n)
