"""Vanishing Tic-Tac-Toe: each player keeps only 3 marks."""
import random
import tkinter as tk

import common

UNDO_PRICE = 10
LINES = [(0, 1, 2), (3, 4, 5), (6, 7, 8), (0, 3, 6),
         (1, 4, 7), (2, 5, 8), (0, 4, 8), (2, 4, 6)]


def place(moves, mark, cell):
    """Return new move lists after mark plays cell."""
    new = {k: v[:] for k, v in moves.items()}
    new[mark].append(cell)
    if len(new[mark]) > 3:
        new[mark].pop(0)  # the oldest mark vanishes
    return new


def winning_line(cells):
    for line in LINES:
        if all(i in cells for i in line):
            return line
    return None


class TicTacToe(common.Page):
    def __init__(self, app):
        super().__init__(app, "Vanishing Tic-Tac-Toe")
        common.label(self, "Only 3 marks each. The faded one vanishes next.",
                     10).pack()
        self.status = common.label(self, size=13, bold=True)
        self.status.pack(pady=4)
        grid = tk.Frame(self, bg=common.color("bg"))
        grid.pack()
        self.cells = []
        for i in range(9):
            c = tk.Label(grid, font=("Arial", 28, "bold"), width=3, pady=8,
                         bg=common.color("card"), cursor="hand2")
            c.grid(row=i // 3, column=i % 3, padx=4, pady=4)
            c.bind("<Button-1>", lambda e, i=i: self.click(i))
            self.cells.append(c)
        self.vs_computer = True
        self.mode = common.label(self, size=10)
        self.mode.pack(pady=4)
        row = tk.Frame(self, bg=common.color("bg"))
        row.pack()
        for text, shade, action in [
                ("New Round", "a", self.new_game),
                (f"Undo ({UNDO_PRICE})", "d", self.undo),
                ("Switch Mode", "b", self.switch)]:
            common.button(row, text, shade, action, 11, 10).pack(
                side="left", padx=4)
        self.new_game()

    def switch(self):
        self.vs_computer = not self.vs_computer
        self.new_game()

    def new_game(self):
        self.stop()
        self.moves = {"X": [], "O": []}
        self.turn = "X"
        self.over = False
        self.history = []
        self.status.config(text="X's turn")
        self.mode.config(text="You (X) vs Computer (O)" if self.vs_computer
                         else "2 Players")
        self.draw()

    def draw(self, line=()):
        for i, c in enumerate(self.cells):
            c.config(text="", bg=common.color("card"))
            for mark, shade in (("X", "c"), ("O", "b")):
                if i in self.moves[mark]:
                    fading = (not self.over and mark == self.turn
                              and len(self.moves[mark]) == 3
                              and self.moves[mark][0] == i)
                    c.config(text=mark,
                             fg="#777777" if fading else common.color(shade))
            if i in line:
                c.config(bg=common.color("a"), fg=common.color("bg"))

    def click(self, i):
        if self.over or (self.vs_computer and self.turn == "O"):
            return
        if i in self.moves["X"] + self.moves["O"]:
            return
        if self.vs_computer:
            self.history.append({k: v[:] for k, v in self.moves.items()})
        self.play(i)
        if self.vs_computer and not self.over:
            self.later(450, self.computer_move)

    def play(self, i):
        mark = self.turn
        self.moves = place(self.moves, mark, i)
        line = winning_line(self.moves[mark])
        if line:
            self.over = True
            self.status.config(text=f"{mark} wins!")
            if self.vs_computer and mark == "X":
                self.app.unlock("tactician")
                self.app.win("ttt", 20)
            elif self.vs_computer:
                self.app.mascot.tease("The computer got you!")
            else:
                self.app.mascot.cheer(f"Player {mark} wins!")
        else:
            self.turn = "O" if mark == "X" else "X"
            self.status.config(text=f"{self.turn}'s turn")
        self.draw(line or ())

    def computer_move(self):
        self.jobs = []
        taken = self.moves["X"] + self.moves["O"]
        free = [i for i in range(9) if i not in taken]
        # win if possible, otherwise block, otherwise centre or random
        for mark in ("O", "X"):
            for i in free:
                if winning_line(place(self.moves, mark, i)[mark]):
                    self.play(i)
                    return
        self.play(4 if 4 in free else random.choice(free))

    def undo(self):
        """Take back your last move and the computer's reply."""
        if not (self.vs_computer and self.history and not self.over
                and self.turn == "X"):
            self.status.config(text="Nothing to undo right now.")
            return
        if not common.spend(UNDO_PRICE):
            self.status.config(text="Not enough coins.")
            return
        self.moves = self.history.pop()
        self.status.config(text="Move undone. X's turn")
        self.app.refresh()
        self.draw()
