-- REMOVE TEST DATA before you promote the site. Run each step on its own in the Supabase SQL Editor.

-- Step 1: look at who is on the leaderboard and decide which rows are yours or test accounts.
select id, name, points, achievements from public.players order by points desc;

-- Step 2: delete the test rows. Replace the names with the ones you want to remove, then run this whole step.
-- Points are now kept in a separate table, so remove those first or the player's points come back if they rejoin.
-- delete from public.box_clears where user_id in (select id from public.players where name in ('Test', 'Owner'));
-- delete from public.balances where user_id in (select id from public.players where name in ('Test', 'Owner'));
-- delete from public.point_log where user_id in (select id from public.players where name in ('Test', 'Owner'));
-- delete from public.players where name in ('Test', 'Owner');

-- Step 3 (optional): wipe all online Tic-Tac-Toe, weekly, daily, trending and points data.
-- Only do this if every row in these tables is test data.
-- truncate public.ttt_games, public.ttt_stats, public.weekly_scores, public.daily_scores, public.game_plays,
--          public.balances, public.point_log, public.game_sessions, public.game_buckets, public.reject_log, public.box_clears;  -- (keep public.box_levels: it holds the level list)
-- update public.players set points = 0, guess_best = null, reaction_best = null;
