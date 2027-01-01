#!/usr/bin/env python3
"""tikeys.py 'CMD; CMD; ...'  the key script every kit understands -> lines for tools/ti.lua

  wait Nms     N milliseconds; a bare 'wait N' is N frames (60 a second)
  type TEXT    one key after the other; \\n is ENTER, \\; is a semicolon
  key NAME     RETURN ENTER SPACE, UP DOWN LEFT RIGHT (FCTN + E X S D), ESC (FCTN + 9, BACK),
               DEL (FCTN + 1), or one character
  joy DIR      joystick 1: up down left right fire
"""
import sys

NAMES = {"RETURN": "Enter", "ENTER": "Enter", "SPACE": "Space", "UP": "FCTN+e", "DOWN": "FCTN+x",
         "LEFT": "FCTN+s", "RIGHT": "FCTN+d", "ESC": "FCTN+9", "DEL": "FCTN+1"}
JOY = {"up": "P1 Up", "down": "P1 Down", "left": "P1 Left", "right": "P1 Right", "fire": "P1 Button 1"}


def main():
    text = " ".join(sys.argv[1:]).replace("\\;", "\0").replace("\n", ";")
    for part in text.split(";"):
        part = part.replace("\0", ";").lstrip()
        word, _, arg = part.partition(" ")
        name = arg.strip()
        if not part.strip():
            continue
        if word == "wait" and name.endswith("ms") and name[:-2].isdigit():
            print("wait", int(name[:-2]) / 1000)
        elif word == "wait" and name.isdigit():
            print("wait", int(name) / 60)
        elif word == "type":
            for ch in arg.replace("\\n", "\n"):
                if ch != "\n" and not " " <= ch <= "~":
                    sys.exit("tikeys: no key for %r" % ch)
                print("press Enter" if ch == "\n" else "press Space" if ch == " " else "char " + ch)
        elif word == "key" and name.upper() in NAMES:
            print("press", NAMES[name.upper()])
        elif word == "key" and len(name) == 1:
            print("char", name)
        elif word == "joy" and name.lower() in JOY:
            print("press", JOY[name.lower()])
        else:
            sys.exit("tikeys: not understood: %r" % part.strip())


if __name__ == "__main__":
    main()
