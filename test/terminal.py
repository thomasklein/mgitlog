# Run a command in a terminal with 120 columns and print what it shows there.
import fcntl
import os
import pty
import signal
import struct
import sys
import termios

pid, terminal = pty.fork()
if pid == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 120, 0, 0))
    os.execvp(sys.argv[1], sys.argv[1:])
signal.alarm(10)  # stop if the command hangs
while True:
    try:
        shown = os.read(terminal, 1024)
    except OSError:  # Linux: the command has ended
        break
    if not shown:  # macOS: the same
        break
    os.write(1, shown)
sys.exit(os.waitpid(pid, 0)[1] >> 8)
