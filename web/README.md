# Lucky Number Arcade

A free neon arcade of number games. Play it in your browser or download the Windows app.

**Play online:** https://lucky-game-web.vercel.app

## Games
- **Sneaky Number** - guess a number that moves after every 3 wrong guesses
- **Number Snake** - eat the numbers in order
- **Vanishing Tic-Tac-Toe** - each player keeps only 3 marks. Play the computer, a friend on one device, a friend with a room code, or ranked online matches
- **Memory Match**, **Brick Breaker**, **Whack-a-Mole**, **Reaction Rush**
- **2048** - classic and a hard mode with stone blocks
- **Shadow Walk** - a quiet black-and-white puzzle platformer in 5 levels
- **Sky Hop**, **Moon Runner** and **Star Defender** - quick one-more-try arcade games with leaderboards (web only). The database checks the time and score of every run
- **Neon Rush**: a pseudo-3D neon endless runner with a start menu, interactive tutorial, pause/resume (button, P or Esc, auto-pause when you switch tabs), Easy/Normal/Hard, an animated runner character, near-miss effects and sound effects. Swipe or A/D to change lane, tap or Space to jump. Score is distance in metres.
- **Word Hunt** - a themed word search with a new daily puzzle (the same for every player) and unlimited practice puzzles (web only)
- **Box Pusher** - a lantern-lit crate-pushing puzzle with 20 levels, undo and stars (web only). The database replays your moves to check each solution
- **Number Quest** - a funny number-guessing adventure, chapter 1
- **Number Boss** - unlocked after winning the first three games

## Website features
- Daily challenges, streaks and achievements
- Global leaderboard and a separate ranked Tic-Tac-Toe rating
- Weekly tournament with weekly challenges, champions and badges
- Player of the Day, trending games and event banners
- Shop with avatars, 12 themes, 7 backgrounds, 5 music tracks, titles and effects
- Settings: sound, music, light or dark theme, reduced animations and a keyboard guide
- Server-held points: once you join the leaderboard, the database decides your points. It judges Sneaky Number, the Number Boss, Reaction Rush and Memory Match itself, replays every 2048 game to check the score, pays ranked Tic-Tac-Toe wins only for real finished games, times every other game itself and refuses results faster than a person could play

## Project layout
- `web/` - the website (one `index.html`, plus `config.js` and the Supabase SQL files)
- `main.py` and the other `.py` files - the Windows desktop app (Python and Tkinter)

## Run the website yourself
1. Create a free Supabase project and turn on anonymous sign-ins (Authentication > Sign In / Providers).
2. In the SQL Editor, run `web/supabase_all.sql`. It is safe to run again after updates, and you must run it before you deploy a matching `index.html`.
3. Put your project URL and publishable key in `web/config.js`.
4. Deploy the `web` folder (for example on Vercel with Root Directory `web`).

`web/supabase_cleanup.sql` helps you remove test accounts before launch, and `web/supabase_review.sql` lists suspicious players.

## Run the desktop app
You need Python 3 with Tkinter. No other packages are required.

    python main.py

To build a Windows exe, double-click `build.bat`. The game appears in the `dist` folder.

## License
See the `LICENSE` file. The game may not be sold or redistributed for payment.

## Credits
Built with help from Claude (AI).

- **Full screen**: every canvas game (Snake, Brick Breaker, Box Pusher, Shadow Walk, Neon Rush, Sky Hop, Moon Runner, Star Defender) has a full-screen button in the corner. It uses the browser's fullscreen mode, or a full-window layer on iPhone. Messages and touch buttons move inside the screen while it is open.

- **Neon Rush obstacles**: orange = jump, red = wall, cyan = gate that sinks (follow the green floor arrows). A row of three becomes one low block between two walls. Harder rows unlock as you run further (sooner on Hard). Normal is slightly faster than before.

- **Penalty Shootout** (3D football): flick toward the corner you want. Fast flick = power but less accuracy. Top corners count 2. Three misses end the match; the keeper gets smarter with every goal. Has pause, full screen, sounds, leaderboard and challenge links.
- **Derp Mart** (3D comedy horror, Horror category): the standalone game `derp-mart-game.html` runs inside the arcade in an iframe. Find the fuse, collect 3 keycards, escape a store with a not-very-bright monster; 4 stun weapons, difficulty levels, full screen. The arcade records the run via `onDerpMartFinished`, pays min(score/2000, 40) coins plus 10 for 20000+ points, and the server refuses runs under 20 s or implausibly fast scores. Touch layout: fixed stick bottom-left (Run, Duck, Light around it), Use, Grab, Switch, Pause on the right, landscape lock in full screen, rotate prompt in portrait. Desktop shows a key list (H hides it). Two floors joined by stairs (south-west corner): ten rooms upstairs (manager, security, break room, server room, archive, lost and found, lockers, storage, toy showroom, janitor), items on stands with OBJ models (keycard, fuse, battery), first-person hands with torch and weapon models. Models are .obj files generated by derp-mart-models/gen_obj.py and embedded in derp-mart-game.html (re-embed with the embed script in the work folder if you change them). No stamina; push the stick fully or hold Shift to run.
- **Street Brawl** (2D arcade fighter vs the computer, Action category): pick REX, NOVA or BRUNO, choose Easy, Normal or Hard, and beat a ladder of opponents in best-of-three rounds. Score goes to the leaderboard (`fight_best`).
- **World Clash** (fighting game with six skeleton-animated fighters, Action category): the standalone game `world-clash-game.html` runs inside the arcade in an iframe. Each fighter has a theme song, voice and special moves; duck, sweep, launch and juggle; an announcer calls the rounds. Score = round wins x100 + match win 300 + perfect rounds x100 + health left, max 900 (`clash_best`).
