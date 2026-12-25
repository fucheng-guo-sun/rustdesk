"""The same check with each display's own scale instead of the largest one. usage: each.py <common.dart>"""
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8', newline='').read()
nl = '\r\n' if '\r\n' in s else '\n'
s = s.replace('\r\n', '\n')
a = s[s.index('      if (titleBarOnly) {\n'):s.index('        final intersection = windowRect.intersect(screen.visibleFrame);\n')]
b = '''      bool isVisible = false;
      for (final screen in screens) {
        if (titleBarOnly) {
          // A window is moved by its title bar. After a display layout change
          // the rest of it can still be on a display while the title bar is
          // not. The frame is in physical pixels on Windows.
          final scale = isWindows ? screen.scaleFactor : 1.0;
          windowRect = windowRect.topLeft &
              Size(width, min(height, kDesktopRemoteTabBarHeight * scale));
        }
'''
assert a.count('reduce(max)') == 1 and s.count(a) == 1
open(p, 'w', encoding='utf-8', newline='').write(s.replace(a, b).replace('\n', nl))
print('per-display scale in place')
