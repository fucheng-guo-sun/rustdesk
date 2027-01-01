#!/usr/bin/env python3
from PyQt6.QtWidgets import QApplication, QLineEdit
a = QApplication([]); e = QLineEdit(); e.textChanged.connect(lambda t: print('TEXT', t, flush=True)); e.showFullScreen(); e.setFocus(); a.exec()
