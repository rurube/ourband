begin;

create function private.song_catalog(
 p_search text,p_vocal text,p_sort text,p_confirmed boolean,p_completed boolean,p_limit integer,p_offset integer
) returns jsonb language plpgsql stable set search_path='' as $$
declare b uuid; pattern text; result jsonb;
begin
 perform private.require_band_member();
 b:=private.current_band_id();
 if char_length(coalesce(p_search,''))>200
 or (p_vocal is not null and p_vocal not in ('female','male','mixed','instrumental'))
 or p_completed is null
 or p_sort is null or p_sort not in ('likes','recent','net') or p_confirmed is null
 or p_limit is null or p_limit not between 1 and 100
 or p_offset is null or p_offset not between 0 and 100000 then
  raise exception 'Invalid catalog query' using errcode='22023';
 end if;
 -- Treat %, _ and ! as literal search text. Never interpolate PostgREST filters.
 pattern:='%'||replace(replace(replace(btrim(coalesce(p_search,'')),'!','!!'),'%','!%'),'_','!_')||'%';
 with eligible as materialized (
  select s.id,s.title,s.artist,s.bpm,s.vocal_type,s.youtube_url,s.notes,s.is_confirmed,s.is_rehearsal_completed,s.created_at,s.updated_at
  from public.songs s where s.band_id=b and s.is_confirmed=p_confirmed and s.is_rehearsal_completed=p_completed
   and (p_vocal is null or s.vocal_type=p_vocal)
   and (coalesce(btrim(p_search),'')='' or s.title ilike pattern escape '!' or s.artist ilike pattern escape '!')
 ), totals as (
  select count(*) filter (where not s.is_rehearsal_completed) as confirmed,
   count(*) filter (where s.is_rehearsal_completed) as completed
  from public.songs s where s.band_id=b and s.is_confirmed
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
  'confirmed_total',(select confirmed from totals),
  'completed_total',(select completed from totals),
  'legacy_vote_total',(select coalesce(sum(l.likes+l.dislikes),0) from private.legacy_song_votes l join public.songs s on s.id=l.song_id where s.band_id=b)
 ) into result;
 return result;
end; $$;

revoke all on function private.song_catalog(text,text,text,boolean,boolean,integer,integer) from public,anon,authenticated;

create or replace function public.list_song_catalog(
 p_search text default '',p_vocal text default null,p_sort text default 'likes',
 p_confirmed boolean default false,p_limit integer default 20,p_offset integer default 0
) returns jsonb language sql stable security definer set search_path='' as $$
 select private.song_catalog(p_search,p_vocal,p_sort,p_confirmed,false,p_limit,p_offset);
$$;

create function public.list_completed_song_catalog(p_limit integer default 20,p_offset integer default 0)
returns jsonb language sql stable security definer set search_path='' as $$
 select private.song_catalog('',null,'recent',true,true,p_limit,p_offset);
$$;
revoke all on function public.list_completed_song_catalog(integer,integer) from public,anon,authenticated;
grant execute on function public.list_completed_song_catalog(integer,integer) to authenticated;

commit;
