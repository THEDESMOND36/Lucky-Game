-- Lets the Trending list count the new games. Run once in Supabase SQL Editor. Re-run it whenever a new game is added.
alter table public.game_plays drop constraint if exists game_plays_game_check;
alter table public.game_plays add constraint game_plays_game_check
  check (game in ('guess', 'snake', 'ttt', 'memory', 'breaker', 'whack', 'reaction', '2048', 'quest', 'shadow', 'box', 'words', 'hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash', 'traffic'));

create or replace function public.count_play(p_game text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_game not in ('guess', 'snake', 'ttt', 'memory', 'breaker', 'whack', 'reaction', '2048', 'quest', 'shadow', 'box', 'words', 'hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash', 'traffic') then return; end if;
  insert into public.game_plays (day, game, plays) values ((now() at time zone 'utc')::date, p_game, 1)
    on conflict (day, game) do update set plays = public.game_plays.plays + 1;
end $$;
