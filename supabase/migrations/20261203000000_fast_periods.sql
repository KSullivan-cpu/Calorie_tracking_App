-- =====================================================================
-- Calorie Tracking App — Fast period (Slice 4 Stage 6b)
-- Source: Architecture & Schema v1.0.4 §1.4 Fast period, §2.5.3;
-- Slice 4 FSD §6.5. Additive: new table only, nothing existing touched.
-- Mirrors lib/data/tables.dart FastPeriods 1:1.
--
-- Run once: paste into Supabase Dashboard → SQL Editor → Run.
-- =====================================================================

create table public.fast_periods (
  id               uuid primary key,
  user_id          uuid not null,
  created_at       timestamptz not null,
  updated_at       timestamptz not null,
  deleted_at       timestamptz,
  version          integer not null default 1,
  entry_timestamp  timestamptz not null,   -- the fast's start
  end_timestamp    timestamptz,            -- null = running
  constraint fast_periods_end_after_start
    check (end_timestamp is null or end_timestamp > entry_timestamp)
);

-- Same minimal per-user RLS + least-privilege grants as the other tables.
alter table public.fast_periods enable row level security;

create policy "own rows" on public.fast_periods
  for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

revoke all on public.fast_periods from anon;
grant select, insert, update on public.fast_periods to authenticated;
