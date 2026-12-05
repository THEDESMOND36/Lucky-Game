"""Lucky Number Arcade. Run this file."""
import tkinter as tk

import common
from boss import BossGame
from guessing import GuessingGame
from mascot import Mascot
from memory import MemoryGame
from menu import Menu
from scene import Scene, landscape
from snake import SnakeGame
from tictactoe import TicTacToe

class Themes(common.Page):
    def __init__(self, app):
        super().__init__(app, "Themes")
        grid = tk.Frame(self, bg=common.color("bg"))
        grid.pack()
        for i, name in enumerate(common.THEMES):
            cell = tk.Frame(grid, bg=common.color("bg"))
            cell.grid(row=i // 3, column=i % 3, padx=7, pady=5)
            preview = tk.Canvas(cell, width=140, height=76, cursor="hand2",
                                highlightthickness=3,
                                highlightbackground=common.color("card"))
            preview.pack()
            landscape(preview, name, 146, 82)
            preview.bind("<Button-1>", lambda e, n=name: self.choose(n))
            if name == common.data["theme"]:
                preview.config(highlightbackground=common.color("d"))
                text = "In use"
            elif name in common.data["owned"]:
                text = "Use"
            else:
                text = f"Buy ({common.THEME_PRICE})"
            common.label(cell, name, 10, bold=True).pack()
            common.button(cell, text, "b",
                          lambda n=name: self.choose(n), 12, 9).pack()

    def choose(self, name):
        if name not in common.data["owned"]:
            if not common.spend(common.THEME_PRICE):
                self.app.mascot.tease("Not enough coins. Go play!")
                return
            common.data["owned"].append(name)
        common.data["theme"] = name
        common.save()
        # rebuild after this click has finished
        self.app.after(10, self.app.apply_theme)


class Awards(common.Page):
    def __init__(self, app):
        super().__init__(app, "Achievements")
        self.rows = {}
        for key in common.ACHIEVEMENTS:
            self.rows[key] = common.label(self)
            self.rows[key].pack(pady=7)

    def start(self):
        for key, text in common.ACHIEVEMENTS.items():
            got = key in common.data["achievements"]
            self.rows[key].config(
                text=("[DONE] " if got else "[locked] ") + text,
                fg=common.color("a" if got else "text"))


class Arcade(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Lucky Number Arcade")
        self.geometry("1120x630")
        self.resizable(False, False)
        self.bind("<Key>", self.on_key)
        self.root_frame = None
        self.build()
        self.show("menu")

    def build(self):
        self.config(bg=common.color("bg"))
        self.root_frame = tk.Frame(self, bg=common.color("bg"))
        self.root_frame.pack(fill="both", expand=True)
        self.body = tk.Frame(self.root_frame, bg=common.color("bg"))
        self.body.pack(fill="both", expand=True)
        # the scene is created first so everything else sits on top of it
        self.scene = Scene(self.body)
        self.back = common.button(self.body, "Menu", "d",
                                  lambda: self.show("menu"), 8, 12)
        self.coins = tk.Label(self.body, font=("Arial", 14, "bold"), padx=14,
                              pady=5, bd=4, relief="ridge",
                              bg=common.color("bg"), fg=common.color("d"))
        self.mascot = Mascot(self.body)
        classes = {"menu": Menu, "guess": GuessingGame, "snake": SnakeGame,
                   "ttt": TicTacToe, "memory": MemoryGame, "boss": BossGame,
                   "themes": Themes, "awards": Awards}
        self.pages = {name: cls(self) for name, cls in classes.items()}
        # a different mouse cursor for each screen
        cursors = {"guess": "question_arrow", "snake": "dotbox",
                   "ttt": "pencil", "memory": "target", "boss": "pirate",
                   "themes": "spraycan", "awards": "star"}
        for name, cursor in cursors.items():
            # each game sits in a framed panel in front of the scene
            self.pages[name].config(
                cursor=cursor, padx=10, pady=8, highlightthickness=4,
                highlightbackground=common.color("d"),
                highlightcolor=common.color("d"))
        self.current = None
        self.refresh()

    def apply_theme(self):
        self.leave()
        self.mascot.cancel()
        self.scene.stop()
        self.root_frame.destroy()
        self.build()
        self.show("themes")
        if len(common.data["owned"]) == len(common.THEMES):
            self.unlock("collector")
        else:
            self.mascot.cheer("Looking good!")

    def leave(self):
        if self.current:
            self.current.stop()
            self.current.place_forget()
            self.current = None

    def show(self, name):
        self.leave()
        self.current = self.pages[name]
        extras = (self.scene, self.back, self.coins, self.mascot)
        if name == "menu":  # the picture menu fills the whole window
            self.scene.stop()
            self.mascot.cancel()
            for widget in extras:
                widget.place_forget()
            self.current.place(x=0, y=0, relwidth=1, relheight=1)
        else:
            self.scene.place(x=0, y=0, relwidth=1, relheight=1)
            self.scene.set(name)
            self.back.place(x=20, y=18)
            self.coins.place(relx=1, x=-20, y=18, anchor="ne")
            self.mascot.place(x=15, rely=1, y=-15, anchor="sw")
            self.current.place(relx=0.5, rely=0.5, anchor="center",
                               width=540)
        self.current.start()
        self.refresh()

    def refresh(self):
        self.coins.config(text=f"Coins: {common.data['coins']}")

    def win(self, game, reward):
        if game not in common.data["wins"]:
            common.data["wins"].append(game)
        common.add_coins(reward)
        self.refresh()
        self.mascot.cheer()
        self.unlock("first_win")

    def unlock(self, key):
        if key not in common.data["achievements"]:
            common.data["achievements"].append(key)
            common.save()
            title = common.ACHIEVEMENTS[key].split(":")[0]
            # shown a moment later so other messages don't cover it
            self.after(1200, lambda: self.mascot.cheer(
                f"Achievement unlocked: {title}!"))

    def on_key(self, event):
        if self.current:
            self.current.key(event)


if __name__ == "__main__":
    Arcade().mainloop()
