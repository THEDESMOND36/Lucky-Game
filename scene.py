"""Animated pixel-style backgrounds, drawn in code for every theme."""
import math
import random
import tkinter as tk

import common

W, H = 1120, 630
# what floats around on each screen
MOTIFS = {
    "guess": ["3", "7", "9", "?", "5", "1", "8", "?"],
    "snake": ["apple", "1", "apple", "2", "apple", "3", "apple", "4"],
    "ttt": ["X", "O", "X", "O", "O", "X", "O", "X"],
    "memory": ["card", "7", "card", "?", "card", "3", "card", "?"],
    "boss": ["eyes", "!", "eyes", "!", "eyes", "!", "eyes", "!"],
    "themes": ["die", "star", "die", "star", "die", "star", "die", "star"],
    "awards": ["crown", "star", "crown", "star", "star", "crown", "star",
               "star"],
}
SPOTS = [(70, 110), (205, 190), (105, 285), (225, 365),
         (1045, 110), (900, 210), (1010, 305), (905, 420)]


def mix(first, second, amount):
    """Blend two '#rrggbb' colours."""
    a = [int(first[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(second[i:i + 2], 16) for i in (1, 3, 5)]
    return "#%02x%02x%02x" % tuple(
        round(x + (y - x) * amount) for x, y in zip(a, b))


def box(c, x1, y1, x2, y2, fill, tags="still"):
    c.create_rectangle(x1, y1, x2, y2, fill=fill, width=0, tags=tags)


def landscape(c, theme, w, h):
    """Sky, pixel clouds and grassy ledges, sized to fit any canvas."""
    t = common.THEMES[theme]
    bands = 14
    for i in range(bands):  # sky gradient
        box(c, 0, h * i / bands, w, h * (i + 1) / bands + 1,
            mix(t["sky"], t["horizon"], (i / (bands - 1)) ** 2))
    rng = random.Random(theme)  # same hills every time
    for layer, base in ((0.35, 0.74), (0.7, 0.84)):
        shade = mix(t["horizon"], t["cloud"], layer)
        step = w / 28
        for i in range(29):
            edge = 1 - min(i, 28 - i) / 14  # taller at the sides
            top = h * (base - 0.22 * edge * edge - rng.random() * 0.07)
            box(c, i * step, top, (i + 1) * step + 1, h, shade)
    unit = max(2, w / 110)
    for left, right, top in ((0, 0.25, 0.9), (0.76, 1, 0.9),
                             (0.25, 0.76, 0.965)):
        x1, x2, y = w * left, w * right, h * top
        box(c, x1, y, x2, h, t["soil"])
        box(c, x1, y, x2, y + unit * 1.3, t["grass"])
        x = x1
        while x < x2:  # blades of grass and stones
            tall = rng.randint(0, 2) * unit
            box(c, x, y - tall, x + unit, y, t["grass"])
            if rng.random() < 0.3:
                sy = y + unit * 2 + rng.random() * unit * 3
                box(c, x, sy, x + unit, sy + unit,
                    mix(t["soil"], "#ffffff", 0.25))
            x += unit * 2


class Scene(tk.Canvas):
    def __init__(self, parent):
        super().__init__(parent, width=W, height=H, highlightthickness=0)
        self.job = None
        self.frame = 0
        self.floaters = []
        self.drifters = []
        self.offsets = []

    def set(self, page):
        """Redraw the background for a screen and start animating."""
        self.stop()
        self.delete("all")
        theme = common.data["theme"]
        if theme not in common.THEMES:
            theme = "Pixel Night"
        t = common.THEMES[theme]
        landscape(self, theme, W, H)
        for _ in range(45):  # square pixel stars
            x, y = random.randint(0, W), random.randint(0, 380)
            size = random.choice((2, 3, 5))
            box(self, x, y, x + size, y + size, mix(t["sky"], t["text"], 0.7))
        self.drifters = []
        for i in range(24):
            tag = f"drift{i}"
            x, y = random.randint(0, W), random.randint(0, H)
            self.particle(t["particle"], x, y, t, tag)
            self.drifters.append([tag, y, random.uniform(0.8, 2.2)])
        self.floaters = []
        for i, ((x, y), kind) in enumerate(
                zip(SPOTS, MOTIFS.get(page, MOTIFS["guess"]))):
            tag = f"float{i}"
            self.motif(kind, x, y, t[("a", "b", "c", "d")[i % 4]], t, tag)
            self.floaters.append(tag)
        self.offsets = [0.0] * len(self.floaters)
        self.animate()

    def particle(self, kind, x, y, t, tag):
        if kind == "bubble":
            self.create_oval(x, y, x + 9, y + 9, outline=t["b"], width=2,
                             tags=tag)
        elif kind == "ember":
            box(self, x, y, x + 5, y + 5, "#ff9a2e", tag)
        elif kind == "leaf":
            box(self, x, y, x + 8, y + 4, t["a"], tag)
            box(self, x + 4, y + 4, x + 12, y + 8, t["grass"], tag)
        elif kind == "candy":
            box(self, x, y, x + 7, y + 7, random.choice(
                (t["a"], t["b"], t["c"], t["d"])), tag)
        else:  # sparkle
            box(self, x + 3, y, x + 6, y + 9, t["d"], tag)
            box(self, x, y + 3, x + 9, y + 6, t["d"], tag)

    def motif(self, kind, x, y, fill, t, tag):
        dark = mix(fill, "#000000", 0.55)
        if kind == "apple":
            self.create_oval(x - 20, y - 18, x + 20, y + 22, fill=t["c"],
                             outline=dark, width=3, tags=tag)
            box(self, x - 2, y - 30, x + 4, y - 16, t["soil"], tag)
            box(self, x + 4, y - 28, x + 18, y - 20, t["grass"], tag)
        elif kind == "card":
            box(self, x - 22, y - 30, x + 28, y + 36, dark, tag)
            box(self, x - 26, y - 34, x + 24, y + 32, fill, tag)
            self.create_text(x - 1, y - 1, text="?", fill=t["bg"], tags=tag,
                             font=("Courier", 26, "bold"))
        elif kind == "die":
            box(self, x - 24, y - 24, x + 30, y + 30, dark, tag)
            box(self, x - 28, y - 28, x + 26, y + 26, "#f4f0ff", tag)
            for dx, dy in ((-15, -15), (-1, -1), (13, 13), (13, -15),
                           (-15, 13)):
                box(self, x + dx - 4, y + dy - 4, x + dx + 4, y + dy + 4,
                    t["bg"], tag)
        elif kind == "eyes":
            for dx in (-24, 8):
                box(self, x + dx, y - 6, x + dx + 18, y + 8, "#ff3b3b", tag)
                box(self, x + dx + 6, y - 2, x + dx + 12, y + 4, "#ffe12e",
                    tag)
        elif kind == "crown":
            self.create_polygon(
                x - 30, y + 20, x - 30, y - 20, x - 14, y, x, y - 26,
                x + 14, y, x + 30, y - 20, x + 30, y + 20, fill="#ffc928",
                outline="#8a5200", width=3, tags=tag)
        elif kind == "star":
            points = []
            for i in range(10):
                r = 26 if i % 2 == 0 else 11
                angle = i * math.pi / 5 - math.pi / 2
                points += [x + r * math.cos(angle), y + r * math.sin(angle)]
            self.create_polygon(*points, fill=fill, outline=dark, width=3,
                                tags=tag)
        else:  # a big chunky number or letter with a shadow
            font = ("Courier", 52, "bold")
            self.create_text(x + 5, y + 5, text=kind, fill=dark, font=font,
                             tags=tag)
            self.create_text(x, y, text=kind, fill=fill, font=font, tags=tag)

    def animate(self):
        """Move existing shapes instead of redrawing, so it stays smooth."""
        self.frame += 1
        for i, tag in enumerate(self.floaters):
            new = math.sin(self.frame / 12 + i * 1.4) * 10
            self.move(tag, 0, new - self.offsets[i])
            self.offsets[i] = new
        for d in self.drifters:
            tag, y, speed = d
            dy = -speed
            if y + dy < -15:
                dy += H + 30
            self.move(tag, math.sin(self.frame / 20 + speed * 5) * 0.6, dy)
            d[1] = y + dy
        self.job = self.after(50, self.animate)

    def stop(self):
        if self.job:
            self.after_cancel(self.job)
            self.job = None
