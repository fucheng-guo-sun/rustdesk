#!/usr/bin/env python3
# prints every key press as the application gets it
import gi
gi.require_version('Gtk', '3.0')
from gi.repository import Gtk, Gdk
w = Gtk.Window()
def press(_, e):
    n = Gdk.keyval_name(e.keyval); m = [k for k, b in (('Ctrl', Gdk.ModifierType.CONTROL_MASK), ('Shift', Gdk.ModifierType.SHIFT_MASK)) if e.state & b]
    if not n.startswith(('Control', 'Shift', 'ISO_')): print('KEY', '+'.join(m + [n]), 'keycode', e.hardware_keycode, flush=True)
w.connect('key-press-event', press); w.connect('destroy', Gtk.main_quit); w.show_all(); w.fullscreen(); w.present(); Gtk.main()
