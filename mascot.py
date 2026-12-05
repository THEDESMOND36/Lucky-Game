"""Pip, the pixel robot who cheers (or teases) you."""
import random
import tkinter as tk

import common

PIXELS = ["...##...",
          "########",
          "#oo##oo#",
          "########",
          "##____##",
          "########",
          ".##..##."]

CHEERS = ["Amazing!", "You're on fire!", "Brilliant!"]
TEASES = ["Is that your best?", "Oops!", "So close... or not."]


class Mascot(tk.Canvas):
    def __init__(self, parent):
        super().__init__(parent, width=250, height=170,
                         bg=common.color("bg"), highlightthickness=4,
                         highlightbackground=common.color("b"))
        self.jobs = []
        self.say("Hi! I'm Pip. Pick a game!")

    def say(self, text, mood="calm"):
        self.cancel()
        self.delete("all")
        body = common.color({"calm": "b", "happy": "a", "tease": "c"}[mood])
        for row, line in enumerate(PIXELS):
            for col, ch in enumerate(line):
                if ch == ".":
                    continue
                fill = {"#": body, "o": common.color("text"),
                        "_": common.color("bg")}[ch]
                x, y = 95 + col * 8, 18 + row * 8
                self.create_rectangle(x, y, x + 8, y + 8, fill=fill, width=0)
        self.create_text(129, 125, text=text, width=230, justify="center",
                         fill=common.color("text"), font=("Arial", 12, "bold"))

    def cheer(self, text=None):
        self.say(text or random.choice(CHEERS), "happy")
        self.bell()
        for _ in range(45):  # confetti
            x, y = random.randint(0, 255), random.randint(-70, 0)
            self.create_rectangle(
                x, y, x + 5, y + 5, width=0, tags="confetti",
                fill=common.color(random.choice("abcd")))
        self.fall(25)

    def tease(self, text=None):
        self.say(text or random.choice(TEASES), "tease")

    def fall(self, steps):
        if steps == 0:
            self.delete("confetti")
            self.jobs = []
            return
        self.move("confetti", 0, 6)
        self.jobs = [self.after(40, lambda: self.fall(steps - 1))]

    def cancel(self):
        for job in self.jobs:
            self.after_cancel(job)
        self.jobs = []
