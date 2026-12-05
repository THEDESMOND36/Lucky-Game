"""Things every game shares: themes, saved data, coins, achievements."""
import datetime
import json
import os
import random
import sys
import tkinter as tk

HERE = os.path.dirname(os.path.abspath(__file__))
# inside an exe, bundled files are unpacked into a temporary folder
FILES = getattr(sys, "_MEIPASS", HERE)


def save_folder():
    """The exe saves in AppData so progress survives closing the game."""
    if not getattr(sys, "frozen", False):
        return HERE
    base = os.environ.get("APPDATA", os.path.expanduser("~"))
    folder = os.path.join(base, "LuckyNumberArcade")
    os.makedirs(folder, exist_ok=True)
    return folder


SAVE_FILE = os.path.join(save_folder(), "arcade_save.json")

THEMES = {
    "Pixel Night": dict(
        bg="#140f38", card="#2c2466", text="#ffffff", a="#42e66c",
        b="#4db4ff", c="#ff5ca8", d="#ffc928", sky="#060624",
        horizon="#35148c", cloud="#6a2fd0", grass="#4cc93f", soil="#5a2d3c",
        particle="sparkle",),
    "Classic": dict(
        bg="#1e1e2e", card="#313244", text="#ffffff", a="#a6e3a1",
        b="#89b4fa", c="#f38ba8", d="#f9e2af", sky="#11111b",
        horizon="#3b3b5c", cloud="#585b86", grass="#7fbf7a", soil="#45354a",
        particle="sparkle",),
    "Neon": dict(
        bg="#0b0014", card="#25103d", text="#ffffff", a="#39ff14",
        b="#00e5ff", c="#ff2fd0", d="#faff00", sky="#05000a",
        horizon="#3d0066", cloud="#8a00c2", grass="#39ff14", soil="#1b0730",
        particle="sparkle",),
    "Retro": dict(
        bg="#2b1d0e", card="#4a3419", text="#ffe9c2", a="#b5c95a",
        b="#7fc8c0", c="#f07c4a", d="#f2c14e", sky="#2a1208",
        horizon="#b4532a", cloud="#e08a3c", grass="#8f9e3a", soil="#4a2c14",
        particle="sparkle",),
    "Space": dict(
        bg="#050a1f", card="#16224a", text="#e8eeff", a="#7dffcf",
        b="#8fb4ff", c="#ff8fa3", d="#ffd97d", sky="#01030d",
        horizon="#132766", cloud="#2a4a9e", grass="#8a93b8", soil="#2c3050",
        particle="sparkle",),
    "Candy Land": dict(
        bg="#3a1840", card="#6a2f6e", text="#fff4fb", a="#8dffc4",
        b="#8fd8ff", c="#ff7ab8", d="#ffe66d", sky="#43206b",
        horizon="#ff8fc7", cloud="#ffc2e0", grass="#ff6fae", soil="#8a4b32",
        particle="candy",),
    "Jungle": dict(
        bg="#0d2418", card="#1d4a2e", text="#f0ffe8", a="#9be84a",
        b="#5fd6c4", c="#ff8a5c", d="#ffd447", sky="#06180f",
        horizon="#1f7a4a", cloud="#35a85a", grass="#7ed63c", soil="#5b3a1e",
        particle="leaf",),
    "Ocean": dict(
        bg="#06233f", card="#0f4570", text="#eafaff", a="#6ff2c1",
        b="#6cc8ff", c="#ff8f8f", d="#ffe08a", sky="#031428",
        horizon="#0a7fa8", cloud="#19a9c4", grass="#f0d58c", soil="#b08a52",
        particle="bubble",),
    "Lava": dict(
        bg="#2a0a0a", card="#561a14", text="#fff0e6", a="#ffb347",
        b="#ff9ecb", c="#ff5a3c", d="#ffe14d", sky="#120303",
        horizon="#9e1f0a", cloud="#d9480f", grass="#ff7a1a", soil="#2b1512",
        particle="ember",),
}
THEME_PRICE = 50

ACHIEVEMENTS = {
    "first_win": "First Victory: win any game",
    "sharp": "Sharp Shooter: guess the number in 3 tries",
    "muncher": "Number Muncher: score 10 in Number Snake",
    "tactician": "Tactician: beat the computer at Tic-Tac-Toe",
    "elephant": "Great Memory: clear Memory Match in 12 moves",
    "boss": "Boss Slayer: defeat the Number Boss",
    "collector": "Collector: own every theme",
}

DEFAULTS = {"coins": 20, "theme": "Pixel Night",
            "owned": ["Pixel Night", "Classic"],
            "achievements": [], "wins": [], "best": {}, "daily": ""}


def load():
    data = json.loads(json.dumps(DEFAULTS))  # fresh copy
    try:
        with open(SAVE_FILE) as f:
            data.update(json.load(f))
    except (OSError, ValueError):
        pass  # no save yet, or the file is damaged
    if "Pixel Night" not in data["owned"]:  # free for older saves too
        data["owned"].append("Pixel Night")
        data["theme"] = "Pixel Night"
    return data


data = load()


def save():
    try:
        with open(SAVE_FILE, "w") as f:
            json.dump(data, f, indent=2)
    except OSError:
        print("Could not save progress.")


def color(name):
    return THEMES.get(data["theme"], THEMES["Pixel Night"])[name]


def lucky_today():
    day = datetime.date.today().toordinal()
    return random.Random(day).randint(3, 12)


def add_coins(amount):
    data["coins"] += amount
    save()


def spend(amount):
    if data["coins"] < amount:
        return False
    data["coins"] -= amount
    save()
    return True


def record_best(key, value, lower_is_better=False):
    old = data["best"].get(key)
    if old is None or (value < old if lower_is_better else value > old):
        data["best"][key] = value
        save()


def button(parent, text, shade, command, width=16, size=12):
    fill = color(shade)
    b = tk.Label(parent, text=text, font=("Arial", size, "bold"), bg=fill,
                 fg=color("bg"), width=width, pady=4, cursor="hand2",
                 relief="raised", bd=4)
    b.bind("<Button-1>", lambda e: command())
    b.bind("<Enter>", lambda e: b.config(bg=color("text")))
    b.bind("<Leave>", lambda e: b.config(bg=fill))
    return b


def label(parent, text="", size=11, shade="text", bold=False):
    font = ("Arial", size, "bold") if bold else ("Arial", size)
    return tk.Label(parent, text=text, font=font, bg=color("bg"),
                    fg=color(shade), wraplength=480)


class Page(tk.Frame):
    """Base class for every screen. It cleans up its own timers."""

    def __init__(self, app, title):
        super().__init__(app.body, bg=color("bg"))
        self.app = app
        self.jobs = []
        if title:
            label(self, title, 20, "d", True).pack(pady=4)

    def later(self, ms, action):
        job = self.after(ms, action)
        self.jobs.append(job)
        return job

    def stop(self):
        for job in self.jobs:
            self.after_cancel(job)
        self.jobs = []

    def start(self):
        pass

    def key(self, event):
        pass
