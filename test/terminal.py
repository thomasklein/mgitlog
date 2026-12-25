# Run a command in a terminal and print what it shows there.
import os
import pty
import sys

pid, terminal = pty.fork()
if pid == 0:
    os.execvp(sys.argv[1], sys.argv[1:])
while True:
    try:
        shown = os.read(terminal, 1024)
    except OSError:  # Linux: the command has ended
        break
    if not shown:  # macOS: the same
        break
    os.write(1, shown)
sys.exit(os.waitpid(pid, 0)[1] >> 8)
