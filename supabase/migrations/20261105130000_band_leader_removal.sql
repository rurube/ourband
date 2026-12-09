begin;

-- Share the band lock with leadership transfers and recheck the caller afterwards.
create function private.lock_band_for_leader(p_band_id uuid) returns text
language plpgsql set search_path = '' as $$
declare
  actor uuid := auth.uid();
  band_name text;
begin
  if actor is null or p_band_id is null or private.current_band_id() is distinct from p_band_id then
    raise exception 'Band leadership required' using errcode = '42501';
  end if;

  select name into band_name from public.bands where id = p_band_id for no key update;
  if not found or not exists (
    select 1 from public.band_memberships where band_id = p_band_id and user_id = actor and band_role = 'leader'
  ) then
    raise exception 'Band leadership required' using errcode = '42501';
  end if;
  return band_name;
end;
$$;
revoke all on function private.lock_band_for_leader(uuid) from public, anon, authenticated;

-- A concurrent session write must finish before membership is deleted, or fail
-- its membership check after deletion. Unchanged historical rows keep their name.
create or replace function private.capture_session_nickname() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if new.member_id is not distinct from old.member_id
      and new.nickname_snapshot is not distinct from old.nickname_snapshot then
      return new;
    end if;
  end if;
  if new.member_id is not null then
    select m.nickname into new.nickname_snapshot
    from public.band_memberships m
    join public.rehearsals r on r.band_id = m.band_id
    join public.rehearsal_songs rs on rs.rehearsal_id = r.id
    where m.user_id = new.member_id and rs.id = new.rehearsal_song_id
    for key share of m;
    if not found then raise exception 'Invalid band relation' using errcode = '23514'; end if;
  end if;
  return new;
end;
$$;

create function public.remove_band_member(p_band_id uuid, p_target uuid, p_joined_at timestamptz)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform private.lock_band_for_leader(p_band_id);
  if p_target is null or p_target = auth.uid() or p_joined_at is null then
    raise exception 'Choose a member of this band' using errcode = '22023';
  end if;

  -- Fence new rehearsal inserts, then wait for active aggregate saves before
  -- detaching this member from existing assignments.
  perform 1 from public.bands where id = p_band_id for update;
  perform r.id from public.rehearsals r where r.band_id = p_band_id order by r.id for update;

  delete from public.band_memberships
  where band_id = p_band_id and user_id = p_target and band_role = 'member' and created_at = p_joined_at;
  if not found then return false; end if;

  with detached as (
    update public.rehearsal_sessions s set member_id = null
    from public.rehearsal_songs rs, public.rehearsals r
    where s.rehearsal_song_id = rs.id and rs.rehearsal_id = r.id and r.band_id = p_band_id and s.member_id = p_target
    returning rs.rehearsal_id
  )
  update public.rehearsals set updated_at = clock_timestamp()
  where id in (select rehearsal_id from detached);
  return true;
end;
$$;

create function public.delete_band(p_band_id uuid, p_confirmation text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  band_name text := private.lock_band_for_leader(p_band_id);
begin
  if p_confirmation is distinct from band_name then
    raise exception 'Band name confirmation does not match' using errcode = '22023';
  end if;

  -- Joining locks the invitation before inserting a membership. Let any such
  -- transaction finish before upgrading the parent lock to fence new writes.
  perform 1 from private.band_invites where band_id = p_band_id for update;
  perform 1 from public.bands where id = p_band_id for update;

  -- The schema deliberately restricts deleting bands with songs or schedules.
  -- Remove this band's schedules before its songs, then let the remaining
  -- band-owned relations cascade from the band row.
  delete from public.rehearsals where band_id = p_band_id;
  delete from public.songs where band_id = p_band_id;
  delete from public.bands where id = p_band_id;
end;
$$;

revoke all on function public.remove_band_member(uuid, uuid, timestamptz), public.delete_band(uuid, text) from public, anon, authenticated;
grant execute on function public.remove_band_member(uuid, uuid, timestamptz), public.delete_band(uuid, text) to authenticated;

commit;
