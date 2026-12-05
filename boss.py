"""The final challenge: beat the Number Boss."""
import random
import tkinter as tk

import common

TRIES = 7


class BossGame(common.Page):
    def __init__(self, app):
        super().__init__(app, "The Number Boss")
        common.label(self, f"Find my number from 1 to 100 in {TRIES} tries. "
                           "Each miss costs you a heart!").pack(pady=6)
        self.hearts = common.label(self, size=24, shade="c", bold=True)
        self.hearts.pack(pady=10)
        self.entry = tk.Entry(self, font=("Arial", 22), width=5,
                              justify="center")
        self.entry.pack(pady=8)
        self.entry.bind("<Return>", lambda e: self.attack())
        common.button(self, "Attack!", "c", self.attack).pack(pady=4)
        self.result = common.label(self, size=13, bold=True)
        self.result.pack(pady=12)
        common.button(self, "Rematch", "b", self.new_game).pack()
        self.new_game()

    def start(self):
        self.new_game()
        self.entry.focus_set()

    def new_game(self):
        self.number = random.randint(1, 100)
        self.left = TRIES
        self.over = False
        self.entry.delete(0, tk.END)
        self.result.config(text="You dare challenge me?")
        self.hearts.config(text="♥ " * self.left)

    def attack(self):
        if self.over:
            return
        text = self.entry.get()
        self.entry.delete(0, tk.END)
        try:
            guess = int(text)
        except ValueError:
            guess = 0
        if not 1 <= guess <= 100:
            self.result.config(text="Type a number from 1 to 100.")
            return
        if guess == self.number:
            self.over = True
            self.result.config(text="NOOO! You defeated me! +100 coins")
            self.app.unlock("boss")
            self.app.win("boss", 100)
            return
        self.left -= 1
        self.hearts.config(text="♥ " * self.left)
        if self.left == 0:
            self.over = True
            self.result.config(text=f"I win! My number was {self.number}.")
            self.app.mascot.tease("The Boss laughs at us!")
        else:
            way = "higher" if guess < self.number else "lower"
            self.result.config(text=f"Wrong! Go {way}.")
