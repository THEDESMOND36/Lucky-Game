"""Guess the Number, but the secret number sneaks around."""
import random
import tkinter as tk

import common

HINT_PRICE = 10


class GuessingGame(common.Page):
    def __init__(self, app):
        super().__init__(app, "Sneaky Number")
        common.label(self, "Guess 1 to 50. After every 3 wrong guesses "
                           "the number moves by 1 or 2!").pack()
        self.entry = tk.Entry(self, font=("Arial", 22), width=5,
                              justify="center")
        self.entry.pack(pady=12)
        self.entry.bind("<Return>", lambda e: self.check())
        common.button(self, "Guess", "a", self.check).pack()
        self.result = common.label(self, size=13, bold=True)
        self.result.pack(pady=10)
        self.bar = tk.Canvas(self, width=400, height=40, highlightthickness=0,
                             bg=common.color("bg"))
        self.bar.pack()
        self.info = common.label(self)
        self.info.pack(pady=6)
        common.button(self, f"Hint ({HINT_PRICE} coins)", "d",
                      self.hint).pack(pady=4)
        common.button(self, "New Game", "b", self.new_game).pack(pady=4)
        self.new_game()

    def start(self):
        self.entry.focus_set()

    def new_game(self):
        self.number = random.randint(1, 50)
        self.attempts = 0
        self.low, self.high = 1, 50
        self.won = False
        self.entry.delete(0, tk.END)
        self.result.config(text="Make your first guess!")
        self.refresh()

    def refresh(self):
        best = common.data["best"].get("guess", "-")
        self.info.config(text=f"Attempts: {self.attempts}    Best: {best}")
        self.bar.delete("all")
        self.bar.create_rectangle(0, 5, 400, 20, width=0,
                                  fill=common.color("card"))
        self.bar.create_rectangle((self.low - 1) * 8, 5, self.high * 8, 20,
                                  width=0, fill=common.color("c"))
        self.bar.create_text(200, 32, fill=common.color("text"),
                             text=f"Possible range: {self.low} to {self.high}")

    def hint(self):
        if self.won or self.high - self.low <= 4:
            self.result.config(text="No hint needed right now.")
            return
        if not common.spend(HINT_PRICE):
            self.result.config(text="Not enough coins.")
            return
        quarter = (self.high - self.low) // 4
        self.low = max(self.low, self.number - quarter)
        self.high = min(self.high, self.number + quarter)
        self.result.config(text="The range just got smaller.")
        self.app.refresh()
        self.refresh()

    def check(self):
        if self.won:
            return
        text = self.entry.get()
        self.entry.delete(0, tk.END)
        try:
            guess = int(text)
        except ValueError:
            self.result.config(text="Please type a whole number.")
            return
        if not 1 <= guess <= 50:
            self.result.config(text="Stay between 1 and 50.")
            return
        self.attempts += 1
        if guess == self.number:
            self.won = True
            self.low = self.high = guess
            reward = max(5, 30 - 3 * self.attempts)
            self.result.config(text=f"Correct! +{reward} coins")
            common.record_best("guess", self.attempts, lower_is_better=True)
            if self.attempts <= 3:
                self.app.unlock("sharp")
            self.app.win("guess", reward)
        else:
            if guess < self.number:
                self.low = max(self.low, guess + 1)
                message = "Too low!"
            else:
                self.high = min(self.high, guess - 1)
                message = "Too high!"
            if abs(guess - self.number) <= 3:
                message += " Very close!"
            if self.attempts % 3 == 0:
                self.sneak()
                message += " The number moved!"
                self.app.mascot.tease("Hehe, it moved!")
            self.result.config(text=message)
        self.refresh()

    def sneak(self):
        choices = [n for n in range(self.number - 2, self.number + 3)
                   if 1 <= n <= 50 and n != self.number]
        self.number = random.choice(choices)
        # widen the range so it still contains the number
        self.low = max(1, self.low - 2)
        self.high = min(50, self.high + 2)
