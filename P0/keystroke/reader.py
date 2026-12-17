#!/usr/bin/env python3
"""P0: liest im Raw-Modus (wie Claude Code) jedes Byte, das im Terminal ankommt, und protokolliert es.
Beendet sich bei 'QQQ' oder nach 120 s Inaktivität."""
import os, sys, termios, time, tty, select

log = open(sys.argv[1], "a")
fd = 0
old = termios.tcgetattr(fd)
tty.setraw(fd)
buf = b""
os.write(1, b"P0-Leser bereit (Raw-Modus). Ende mit QQQ.\r\n")
try:
    while True:
        r, _, _ = select.select([fd], [], [], 120)
        if not r:
            break
        b = os.read(fd, 1024)
        log.write(f"{time.time():.3f} {b!r}\n"); log.flush()
        os.write(1, (repr(b) + "\r\n").encode())
        buf += b
        if b"QQQ" in buf:
            break
finally:
    termios.tcsetattr(fd, termios.TCSADRAIN, old)
