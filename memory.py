"""Memory Match with one peek per round."""
import random
import tkinter as tk

import common


class MemoryGame(common.Page):
    def __init__(self, app):
        super().__init__(app, "Memory Match")
        self.info = common.label(self, size=12, bold=True)
        self.info.pack(pady=4)
        grid = tk.Frame(self, bg=common.color("bg"))
        grid.pack()
        self.cards = []
        for i in range(16):
            c = tk.Label(grid, font=("Arial", 22, "bold"), width=3, pady=10,
                         cursor="hand2")
            c.grid(row=i // 4, column=i % 4, padx=4, pady=4)
            c.bind("<Button-1>", lambda e, i=i: self.flip(i))
            self.cards.append(c)
        row = tk.Frame(self, bg=common.color("bg"))
        row.pack(pady=8)
        common.button(row, "Peek (once)", "d", self.peek, 12, 11).pack(
            side="left", padx=5)
        common.button(row, "New Game", "b", self.new_game, 12, 11).pack(
            side="left", padx=5)
        self.new_game()

    def new_game(self):
        self.stop()
        self.values = list(range(1, 9)) * 2
        random.shuffle(self.values)
        self.open, self.done = [], set()
        self.moves = 0
        self.peeked = self.busy = False
        self.draw()

    def start(self):
        self.new_game()

    def draw(self, show_all=False):
        for i, c in enumerate(self.cards):
            if i in self.done:
                c.config(text=self.values[i], bg=common.color("a"),
                         fg=common.color("bg"))
            elif show_all or i in self.open:
                c.config(text=self.values[i], bg=common.color("d"),
                         fg=common.color("bg"))
            else:
                c.config(text="?", bg=common.color("card"),
                         fg=common.color("text"))
        best = common.data["best"].get("memory", "-")
        self.info.config(text=f"Moves: {self.moves}    Best: {best}")

    def peek(self):
        if self.peeked or self.busy or len(self.done) == 16:
            return
        self.peeked = self.busy = True
        self.draw(show_all=True)
        self.later(1500, self.hide)

    def hide(self):
        self.busy = False
        self.draw()

    def flip(self, i):
        if self.busy or i in self.done or i in self.open:
            return
        self.open.append(i)
        if len(self.open) == 2:
            self.moves += 1
            first, second = self.open
            if self.values[first] == self.values[second]:
                self.done.update(self.open)
                self.open = []
                if len(self.done) == 16:
                    common.record_best("memory", self.moves, True)
                    if self.moves <= 12:
                        self.app.unlock("elephant")
                    self.app.win("memory", max(10, 40 - self.moves))
            else:
                self.busy = True
                self.later(800, self.close)
        self.draw()

    def close(self):
        self.open = []
        self.hide()
