"""Picture menu: menu_bg.png with live text, clickable buttons and effects."""
import math
import os
import random
import tkinter as tk

import common

W, H = 1120, 630
SCALE = W / 1672  # positions below are measured on the original picture
PICTURE = os.path.join(common.FILES, "menu_bg.png")
NEEDED_FOR_BOSS = {"guess", "snake", "ttt"}

BUTTONS = {
    "guess": (563, 390, 1110, 457),
    "snake": (563, 476, 1110, 544),
    "ttt": (563, 556, 1110, 623),
    "memory": (563, 634, 1110, 700),
    "boss": (563, 712, 1110, 769),
    "themes": (563, 781, 1110, 842),
    "awards": (563, 851, 1110, 911),
}
NUMBERS = [(160, 195), (258, 335), (362, 470), (1525, 195), (1392, 350),
           (1500, 490)]
LINES = ["You're\non fire!", "Pick a\ngame!", "Lucky\nday?",
         "Beat the\nBoss!"]


def s(*values):
    """Scale picture positions to window positions."""
    return [v * SCALE for v in values]


class Menu(common.Page):
    def __init__(self, app):
        super().__init__(app, None)
        self.c = tk.Canvas(self, width=W, height=H, bg="#05051b",
                           highlightthickness=0, cursor="none")
        self.c.pack()
        self.picture = tk.PhotoImage(file=PICTURE)  # keep a reference!
        self.c.create_image(0, 0, image=self.picture, anchor="nw",
                            tags="back")
        self.c.bind("<Motion>", self.on_move)
        self.c.bind("<Leave>", self.on_leave)
        self.c.bind("<Button-1>", self.on_click)
        self.frame = 0
        self.mouse = None
        self.trail = []
        self.sparks = []
        self.talk, self.talk_time = None, 0

    def start(self):
        self.mouse = None
        self.trail = []
        self.animate()

    def animate(self):
        self.jobs = []
        self.frame += 1
        if self.talk_time:
            self.talk_time -= 1
        self.draw()
        self.later(40, self.animate)

    # ---------- mouse ----------
    def button_at(self, x, y):
        for name, box in BUTTONS.items():
            x1, y1, x2, y2 = s(*box)
            if x1 <= x <= x2 and y1 <= y <= y2:
                return name
        return None

    def on_move(self, event):
        self.mouse = (event.x, event.y)

    def on_leave(self, event):
        self.mouse = None
        self.trail = []

    def on_click(self, event):
        self.burst(event.x, event.y, 16)
        name = self.button_at(event.x, event.y)
        snake_x, snake_y = event.x / SCALE, event.y / SCALE
        if name == "boss" and not self.boss_open():
            self.say("Win 3\ngames first!")
        elif name:
            self.app.show(name)
        elif snake_x < 390 and snake_y > 580:  # clicked the snake
            self.say(random.choice(["Hisss!\nHello!", "That\ntickles!",
                                    "Let's\nplay!"]))
            self.bell()

    def boss_open(self):
        return NEEDED_FOR_BOSS <= set(common.data["wins"])

    def say(self, text):
        self.talk, self.talk_time = text, 70

    def burst(self, x, y, amount):
        for _ in range(amount):
            angle = random.uniform(0, 2 * math.pi)
            self.sparks.append([x, y, 5 * math.cos(angle),
                                5 * math.sin(angle), 14])

    # ---------- drawing ----------
    def text(self, x, y, value, fill, size, angle=0, anchor="center"):
        # a negative font size means pixels
        self.c.create_text(*s(x, y), text=value, fill=fill, anchor=anchor,
                           angle=angle, justify="center", tags="live",
                           font=("Arial", -round(size * SCALE), "bold"))

    def patch(self, box, fill):
        """Paint over text in the picture so live text can replace it."""
        self.c.create_rectangle(*s(*box), fill=fill, width=0, tags="live")

    def star(self, x, y, outer, inner, spin, points, fill, outline=""):
        shape = []
        for i in range(points * 2):
            r = outer if i % 2 == 0 else inner
            angle = spin + i * math.pi / points
            shape += [x + r * math.cos(angle), y + r * math.sin(angle)]
        self.c.create_polygon(*shape, fill=fill, outline=outline,
                              tags="live")

    def draw(self):
        self.c.delete("live")
        self.draw_live_text()
        f = self.frame
        # twinkles around the floating numbers and the title
        spots = NUMBERS + [(418, 62), (1247, 62), (1603, 316), (1290, 466)]
        for i, (x, y) in enumerate(spots):
            glow = math.sin(f / 7 + i * 1.7)
            if glow > 0:
                dx = 55 if i < len(NUMBERS) else 0
                px, py = s(x + dx, y - dx)
                self.star(px, py, 3 + glow * 10, 2, 0, 4, "#fff3b0")
        # coins drifting upward
        for i in range(14):
            x = (i * 137 + 60) % 1672
            y = 940 - (f * (2 + i % 3) + i * 91) % 940
            wide = abs(math.cos(f / 6 + i)) * 4 + 1
            px, py = s(x + math.sin(f / 15 + i) * 18, y)
            self.c.create_oval(px - wide, py - 5, px + wide, py + 5,
                               fill="#ffc928", outline="#a86a00",
                               tags="live")
        hover = self.button_at(*self.mouse) if self.mouse else None
        if hover:
            self.draw_hover(BUTTONS[hover])
        self.draw_cursor(hover)

    def draw_live_text(self):
        # coin count
        self.patch((80, 40, 218, 75), "#0d0b2b")
        self.text(86, 57, f"Coins: {common.data['coins']}", "white", 30,
                  anchor="w")
        # today's lucky number
        self.patch((972, 290, 1048, 327), "#05051b")
        self.text(1005, 310, str(common.lucky_today()), "#ffe12e", 35)
        # boss button
        wins = len(NEEDED_FOR_BOSS & set(common.data["wins"]))
        if self.boss_open():
            self.patch((690, 720, 1100, 763), "#6405cb")
            self.text(862, 742, "FIGHT THE BOSS!", "#ffe12e", 29)
        else:
            self.patch((720, 725, 1000, 760), "#6405cb")
            self.text(856, 742, f"Boss locked ({wins}/3 wins)", "white", 24)
        # speech bubble: changes every few seconds
        words = self.talk if self.talk_time else \
            LINES[(self.frame // 110) % len(LINES)]
        self.c.create_polygon(*s(201, 613, 369, 592, 378, 678, 208, 699),
                              fill="#fae5e7", tags="live")
        self.text(289, 646, words, "#14102e", 27, angle=6)

    def draw_hover(self, box):
        x1, y1, x2, y2 = s(*box)
        pulse = 3 + math.sin(self.frame / 3) * 2
        self.c.create_rectangle(x1 - pulse, y1 - pulse, x2 + pulse,
                                y2 + pulse, outline="white", width=3,
                                tags="live")
        shine = x1 + (self.frame * 18) % (x2 - x1 - 30)
        self.c.create_polygon(shine + 18, y1, shine + 28, y1, shine + 10, y2,
                              shine, y2, fill="white", stipple="gray50",
                              tags="live")
        mid = (y1 + y2) / 2
        for side, edge in ((-1, x1), (1, x2)):  # bouncing arrows
            tip = edge + side * (14 + abs(math.sin(self.frame / 4)) * 10)
            self.c.create_polygon(tip, mid, tip + side * 18, mid - 12,
                                  tip + side * 18, mid + 12, fill="#ffe12e",
                                  tags="live")

    def draw_cursor(self, hover):
        for spark in self.sparks:
            spark[0] += spark[2]
            spark[1] += spark[3]
            spark[4] -= 1
            self.star(spark[0], spark[1], 6, 2, 0, 4, "#ffe12e")
        self.sparks = [p for p in self.sparks if p[4] > 0]
        if not self.mouse:
            return
        self.trail = (self.trail + [self.mouse])[-8:]
        colors = ["#ff4fa3", "#b44cff", "#3ea8ff", "#42e66c"]
        for i, (x, y) in enumerate(self.trail[:-1]):
            r = 1 + i / 2
            self.c.create_oval(x - r, y - r, x + r, y + r, width=0,
                               fill=colors[i % 4], tags="live")
        x, y = self.mouse
        self.star(x, y, 17 if hover else 13, 6,
                  self.frame / (4 if hover else 10), 5, "#ffc928", "white")
