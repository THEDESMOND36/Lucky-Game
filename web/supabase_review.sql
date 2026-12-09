-- WHO IS EARNING SUSPICIOUSLY? Run each query on its own in the Supabase SQL Editor. These only read data.

-- 1. Biggest earners in the last 24 hours (a normal active player earns a few hundred; the daily cap is 800)
select p.name, sum(l.amount) as points_24h, count(*) as awards, min(l.at) as first_award, max(l.at) as last_award
from public.point_log l join public.players p on p.id = l.user_id
where l.at > now() - interval '24 hours'
group by p.name order by points_24h desc limit 20;

-- 2. Players the database keeps refusing (results faster than a person could play)
select p.name, r.game, r.reason, count(*) as times, max(r.at) as last_time
from public.reject_log r join public.players p on p.id = r.user_id
where r.at > now() - interval '7 days'
group by p.name, r.game, r.reason order by times desc limit 20;

-- 3. Players who hit the daily cap on several days (grinding or scripting)
select p.name, count(*) as days_at_cap
from (select user_id, at::date as day, sum(amount) as pts from public.point_log group by 1, 2 having sum(amount) >= 750) d
join public.players p on p.id = d.user_id
group by p.name order by days_at_cap desc limit 20;

-- 4. Reaction times under 130 ms or Memory Match finished in under 10 moves (very rare for a person)
select name, reaction_best, memory_best from public.players
where reaction_best < 130 or memory_best < 10 order by reaction_best nulls last limit 20;

-- To remove a cheater: replace NAME, then run these three lines.
-- delete from public.balances where user_id in (select id from public.players where name = 'NAME');
-- delete from public.point_log where user_id in (select id from public.players where name = 'NAME');
-- delete from public.players where name = 'NAME';
