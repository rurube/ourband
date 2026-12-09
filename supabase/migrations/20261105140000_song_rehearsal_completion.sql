begin;

alter table public.songs
  add column is_rehearsal_completed boolean not null default false,
  add constraint songs_rehearsal_completion_requires_confirmation check (is_confirmed or not is_rehearsal_completed);

grant update (is_rehearsal_completed) on public.songs to authenticated;

-- Existing clients can continue to unconfirm a song through is_confirmed alone.
create function private.clear_song_rehearsal_completion() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.is_rehearsal_completed := false;
  return new;
end;
$$;
revoke all on function private.clear_song_rehearsal_completion() from public, anon, authenticated;

create trigger clear_song_rehearsal_completion
  before update of is_confirmed on public.songs
  for each row when (old.is_confirmed and not new.is_confirmed)
  execute function private.clear_song_rehearsal_completion();

create or replace function public.list_song_catalog(
 p_search text default '',p_vocal text default null,p_sort text default 'likes',
 p_confirmed boolean default false,p_limit integer default 20,p_offset integer default 0
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare b uuid; pattern text; result jsonb;
begin
 perform private.require_band_member();
 b:=private.current_band_id();
 if char_length(coalesce(p_search,''))>200
 or (p_vocal is not null and p_vocal not in ('female','male','mixed','instrumental'))
 or p_sort is null or p_sort not in ('likes','recent','net') or p_confirmed is null
 or p_limit is null or p_limit not between 1 and 100
 or p_offset is null or p_offset not between 0 and 100000 then
  raise exception 'Invalid catalog query' using errcode='22023';
 end if;
 -- Treat %, _ and ! as literal search text. Never interpolate PostgREST filters.
 pattern:='%'||replace(replace(replace(btrim(coalesce(p_search,'')),'!','!!'),'%','!%'),'_','!_')||'%';
 with eligible as materialized (
  select s.id,s.title,s.artist,s.bpm,s.vocal_type,s.youtube_url,s.notes,s.is_confirmed,s.is_rehearsal_completed,s.created_at,s.updated_at
  from public.songs s where s.band_id=b and s.is_confirmed=p_confirmed
   and (p_vocal is null or s.vocal_type=p_vocal)
   and (coalesce(btrim(p_search),'')='' or s.title ilike pattern escape '!' or s.artist ilike pattern escape '!')
 ), scored as (
  select e.*,
   (select count(*) from private.votes v where v.song_id=e.id and v.vote_type=1) + coalesce((select l.likes from private.legacy_song_votes l where l.song_id=e.id),0) as likes,
   (select count(*) from private.votes v where v.song_id=e.id and v.vote_type=-1) + coalesce((select l.dislikes from private.legacy_song_votes l where l.song_id=e.id),0) as dislikes
  from eligible e
 ), page as (
  select s.*,row_number() over(order by
   case when p_sort='likes' then s.likes when p_sort='net' then s.likes-s.dislikes else 0 end desc,
   s.created_at desc,s.id) as position from scored s order by position limit p_limit offset p_offset
 )
 select jsonb_build_object(
  'songs',coalesce((select jsonb_agg(to_jsonb(p)-'position' order by p.position) from page p),'[]'::jsonb),
  'total',(select count(*) from eligible),
  'confirmed_total',(select count(*) from public.songs s where s.band_id=b and s.is_confirmed),
  'legacy_vote_total',(select coalesce(sum(l.likes+l.dislikes),0) from private.legacy_song_votes l join public.songs s on s.id=l.song_id where s.band_id=b)
 ) into result;
 return result;
end; $$;

commit;
