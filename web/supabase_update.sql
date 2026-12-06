-- Run ONCE in Supabase (SQL Editor -> New query -> paste -> Run), BEFORE publishing the new website.
-- Adds columns for Brick Breaker, Whack-a-Mole and Reaction Rush. Safe to run twice.
alter table public.players
  add column if not exists brick_best int not null default 0 check (brick_best between 0 and 320),
  add column if not exists mole_best int not null default 0 check (mole_best between 0 and 200),
  add column if not exists reaction_best int check (reaction_best between 1 and 10000);
