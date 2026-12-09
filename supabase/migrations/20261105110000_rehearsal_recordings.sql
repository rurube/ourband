begin;

create table public.rehearsal_recordings (
  id uuid primary key default gen_random_uuid(),
  band_id uuid not null references public.bands(id) on delete cascade,
  rehearsal_date date not null check (rehearsal_date between date '1900-01-01' and date '2100-12-31'),
  title text not null default '' check (char_length(title) <= 120),
  youtube_url text not null check (
    char_length(youtube_url) <= 2048
    and youtube_url ~ '^https://www[.]youtube[.]com/watch[?]v=[A-Za-z0-9_-]{11}(&t=([0-9]+h)?([0-9]+m)?[0-9]+s?)?$'
  ),
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (band_id, id)
);

create index rehearsal_recordings_timeline_idx
  on public.rehearsal_recordings (band_id, rehearsal_date desc, created_at desc, id desc);

create table public.rehearsal_recording_comments (
  id uuid primary key default gen_random_uuid(),
  band_id uuid not null,
  recording_id uuid not null,
  content text not null check (content ~ '[^[:space:]]' and char_length(content) <= 300),
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (band_id, recording_id) references public.rehearsal_recordings (band_id, id) on delete cascade
);

create index rehearsal_recording_comments_list_idx
  on public.rehearsal_recording_comments (band_id, recording_id, created_at desc, id desc);

alter table public.rehearsal_recordings enable row level security;
alter table public.rehearsal_recording_comments enable row level security;

revoke all on public.rehearsal_recordings, public.rehearsal_recording_comments from public, anon, authenticated;
grant select (id, band_id, rehearsal_date, title, youtube_url, created_at),
      insert (id, band_id, rehearsal_date, title, youtube_url)
  on public.rehearsal_recordings to authenticated;
grant select (id, band_id, recording_id, content, created_at),
      insert (id, band_id, recording_id, content)
  on public.rehearsal_recording_comments to authenticated;
grant all on public.rehearsal_recordings, public.rehearsal_recording_comments to service_role;

create policy members_read_recordings on public.rehearsal_recordings
  for select to authenticated using (band_id = (select private.current_band_id()));
create policy members_add_recordings on public.rehearsal_recordings
  for insert to authenticated with check (band_id = (select private.current_band_id()));
create policy members_read_recording_comments on public.rehearsal_recording_comments
  for select to authenticated using (band_id = (select private.current_band_id()));
create policy members_add_recording_comments on public.rehearsal_recording_comments
  for insert to authenticated with check (band_id = (select private.current_band_id()));

commit;
