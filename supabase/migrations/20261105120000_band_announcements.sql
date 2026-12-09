begin;

create table public.band_announcements (
  id uuid primary key default gen_random_uuid(),
  band_id uuid not null references public.bands(id) on delete cascade,
  title text not null check (title ~ '[^[:space:]]' and char_length(title) <= 100),
  content text not null check (content ~ '[^[:space:]]' and char_length(content) <= 4000),
  is_pinned boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index band_announcements_list_idx
  on public.band_announcements (band_id, is_pinned desc, created_at desc, id desc);

create trigger touch_updated_at before update on public.band_announcements
  for each row execute function private.touch_updated_at();

alter table public.band_announcements enable row level security;
revoke all on public.band_announcements from public, anon, authenticated;
grant select, delete, insert (id, band_id, title, content, is_pinned), update (title, content, is_pinned)
  on public.band_announcements to authenticated;
grant all on public.band_announcements to service_role;

create policy members_read_announcements on public.band_announcements
  for select to authenticated using (band_id = (select private.current_band_id()));

create policy leaders_manage_announcements on public.band_announcements
  for all to authenticated
  using (band_id = (select private.current_band_id()) and exists (
    select 1 from public.band_memberships m
    where m.band_id = band_announcements.band_id and m.user_id = (select auth.uid()) and m.band_role = 'leader'
  ))
  with check (band_id = (select private.current_band_id()) and exists (
    select 1 from public.band_memberships m
    where m.band_id = band_announcements.band_id and m.user_id = (select auth.uid()) and m.band_role = 'leader'
  ));

commit;
