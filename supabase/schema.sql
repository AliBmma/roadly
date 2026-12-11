-- Roadly community reports. Run this once in Supabase: SQL Editor -> New query -> Run.

create table if not exists public.reports (
  id          uuid primary key default gen_random_uuid(),
  type        text not null check (type in ('traffic','police','accident','hazard','closure','camera')),
  lat         double precision not null check (lat between -90 and 90),
  lng         double precision not null check (lng between -180 and 180),
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  upvotes     int not null default 0,
  downvotes   int not null default 0
);

create index if not exists reports_expires_idx on public.reports (expires_at);
create index if not exists reports_latlng_idx  on public.reports (lat, lng);

alter table public.reports enable row level security;

-- Anyone with the app can see active reports...
drop policy if exists "read active reports" on public.reports;
create policy "read active reports" on public.reports
  for select using (expires_at > now());

-- ...and add new ones (no faking votes, max lifetime 31 days).
drop policy if exists "anyone can report" on public.reports;
create policy "anyone can report" on public.reports
  for insert with check (
    upvotes = 0 and downvotes = 0
    and expires_at > now()
    and expires_at <= now() + interval '31 days'
  );

-- Thumbs up extends a report, thumbs down removes it once
-- "not there" votes outnumber "still there" votes by 2.
create or replace function public.vote_report(report_id uuid, still_there boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if still_there then
    update reports
       set upvotes = upvotes + 1,
           expires_at = greatest(expires_at, now() + interval '20 minutes')
     where id = report_id and expires_at > now();
  else
    update reports
       set downvotes = downvotes + 1,
           expires_at = case when downvotes + 1 >= upvotes + 2 then now() else expires_at end
     where id = report_id and expires_at > now();
  end if;
end;
$$;

grant execute on function public.vote_report(uuid, boolean) to anon, authenticated;

-- Live updates to every driver.
do $$
begin
  alter publication supabase_realtime add table public.reports;
exception when duplicate_object then null;
end $$;
