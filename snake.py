"""Number Snake: eat the numbers in the right order."""
import datetime
import random
import tkinter as tk

import common

SIZE = 18
CELLS = 20
MOVES = {"up": (0, -1), "w": (0, -1), "down": (0, 1), "s": (0, 1),
         "left": (-1, 0), "a": (-1, 0), "right": (1, 0), "d": (1, 0)}


class SnakeGame(common.Page):
    def __init__(self, app):
        super().__init__(app, "Number Snake")
        self.info = common.label(self, size=12, bold=True)
        self.info.pack()
        self.canvas = tk.Canvas(self, width=SIZE * CELLS, height=SIZE * CELLS,
                                bg=common.color("card"), highlightthickness=2,
                                highlightbackground=common.color("a"))
        self.canvas.pack(pady=6)
        common.label(self, "Eat numbers in order. Arrows/WASD move, "
                           "Space pauses.", 10).pack()
        common.button(self, "Restart", "b", self.new_game, 12, 11).pack(pady=4)

    def start(self):
        self.focus_set()
        self.new_game()

    def new_game(self):
        self.stop()
        self.snake = [(5, 10), (4, 10), (3, 10)]
        self.direction = self.next_direction = (1, 0)
        self.score = 0
        self.target = 1
        self.over = self.paused = False
        self.foods = {}
        self.fill_food()
        self.draw()
        self.later(700, self.tick)

    def fill_food(self):
        """Keep the next three numbers on the board."""
        for n in range(self.target, self.target + 3):
            if n in self.foods.values():
                continue
            free = [(x, y) for x in range(CELLS) for y in range(CELLS)
                    if (x, y) not in self.snake and (x, y) not in self.foods]
            if free:
                self.foods[random.choice(free)] = n

    def key(self, event):
        key = event.keysym.lower()
        if key == "space" and not self.over:
            self.paused = not self.paused
            self.draw()
        elif key in MOVES and not self.paused:
            dx, dy = MOVES[key]
            if (dx, dy) != (-self.direction[0], -self.direction[1]):
                self.next_direction = (dx, dy)

    def move(self):
        self.direction = self.next_direction
        head = (self.snake[0][0] + self.direction[0],
                self.snake[0][1] + self.direction[1])
        eating = self.foods.get(head) == self.target
        body = self.snake if eating else self.snake[:-1]
        inside = 0 <= head[0] < CELLS and 0 <= head[1] < CELLS
        if not inside or head in body:
            self.finish()
            return
        self.snake = [head] + body
        if eating:
            del self.foods[head]
            self.score += 1
            self.target += 1
            self.fill_food()
            common.add_coins(2)
            self.app.refresh()
            if self.score == 5:
                self.app.win("snake", 10)
            if self.score == 10:
                self.app.unlock("muncher")
        elif head in self.foods:
            # wrong number: lose 3 coins and move that number elsewhere
            wrong = self.foods.pop(head)
            common.data["coins"] = max(0, common.data["coins"] - 3)
            common.save()
            self.fill_food()
            self.app.refresh()
            self.app.mascot.tease(f"That was {wrong}, not {self.target}!")

    def finish(self):
        self.over = True
        common.record_best("snake", self.score)
        today = datetime.date.today().isoformat()
        if (self.score == common.lucky_today()
                and common.data["daily"] != today):
            common.data["daily"] = today
            common.add_coins(30)
            self.app.refresh()
            self.app.mascot.cheer("Daily lucky number! +30 coins")
        else:
            self.app.mascot.tease("Crunch! Try again.")

    def tick(self):
        self.jobs = []
        if not self.paused:
            self.move()
            self.draw()
        if not self.over:
            self.later(max(80, 180 - self.score * 5), self.tick)

    def draw(self):
        self.canvas.delete("all")
        for (x, y), n in self.foods.items():
            self.canvas.create_oval(x * SIZE, y * SIZE, (x + 1) * SIZE,
                                    (y + 1) * SIZE, width=0,
                                    fill=common.color("c"))
            self.canvas.create_text((x + .5) * SIZE, (y + .5) * SIZE,
                                    text=str(n), fill=common.color("bg"),
                                    font=("Arial", 9, "bold"))
        for i, (x, y) in enumerate(self.snake):
            self.canvas.create_rectangle(
                x * SIZE + 1, y * SIZE + 1, (x + 1) * SIZE - 1,
                (y + 1) * SIZE - 1, width=0,
                fill=common.color("d" if i == 0 else "a"))
        best = common.data["best"].get("snake", 0)
        self.info.config(text=f"Eat: {self.target}   Score: {self.score}   "
                              f"Best: {best}   Lucky: {common.lucky_today()}")
        message = "GAME OVER" if self.over else \
            "PAUSED" if self.paused else ""
        if message:
            self.canvas.create_text(SIZE * CELLS / 2, SIZE * CELLS / 2,
                                    text=message, fill=common.color("text"),
                                    font=("Arial", 24, "bold"))
