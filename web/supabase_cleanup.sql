-- REMOVE TEST DATA before you promote the site. Run each step on its own in the Supabase SQL Editor.

-- Step 1: look at who is on the leaderboard and decide which rows are yours or test accounts.
select id, name, points, achievements from public.players order by points desc;

-- Step 2: delete the test rows. Replace the names with the ones you want to remove, then run.
-- delete from public.players where name in ('Test', 'Owner');

-- Step 3 (optional): wipe all online Tic-Tac-Toe, weekly, daily and trending data.
-- Only do this if every row in these tables is test data.
-- truncate public.ttt_games, public.ttt_stats, public.weekly_scores, public.daily_scores, public.game_plays;
