create function pg_temp.assert_true(value boolean, label text) returns text language plpgsql as $$
begin
  if value is distinct from true then raise exception 'FAIL: %', label; end if;
  return label;
end; $$;

create function pg_temp.expect_error(statement text, expected_state text, label text) returns text language plpgsql as $$
begin
  begin execute statement;
  exception when others then
    if sqlstate = expected_state then return label; end if;
    raise exception 'FAIL: %, expected %, got % (%)', label, expected_state, sqlstate, sqlerrm;
  end;
  raise exception 'FAIL: %, unexpectedly succeeded', label;
end; $$;

insert into auth.users(id) values
  ('94000000-0000-0000-0000-000000000001'),
  ('94000000-0000-0000-0000-000000000002'),
  ('94000000-0000-0000-0000-000000000003');
set local role service_role;
select set_config('qa.completed_band',public.auth_signup('94000000-0000-0000-0000-000000000001',
  'completea@invalid','complete_a','리더','Completion A',null,repeat('a',64),repeat('b',64))::text,true);
select public.auth_signup('94000000-0000-0000-0000-000000000002','completeb@invalid','complete_b','멤버',null,repeat('b',64),repeat('c',64),null);
select set_config('qa.completed_other',public.auth_signup('94000000-0000-0000-0000-000000000003',
  'completec@invalid','complete_c','다른 리더','Completion B',null,repeat('d',64),repeat('e',64))::text,true);

insert into public.songs(id,band_id,title,artist,vocal_type,is_confirmed) values
  ('complete-confirmed',current_setting('qa.completed_band')::uuid,'확정곡','가수','mixed',true),
  ('complete-ready',current_setting('qa.completed_band')::uuid,'다음 확정곡','가수','mixed',true),
  ('complete-candidate',current_setting('qa.completed_band')::uuid,'희망곡','가수','mixed',false),
  ('complete-foreign',current_setting('qa.completed_other')::uuid,'다른 밴드 곡','가수','mixed',true);
update public.songs set is_rehearsal_completed=true where id='complete-foreign';
reset role;

set local request.jwt.claim.sub='94000000-0000-0000-0000-000000000002';
set local role authenticated;
select pg_temp.assert_true((select not is_rehearsal_completed from public.songs where id='complete-confirmed'),
  'confirmed songs default to incomplete') as assertion;
select set_config('qa.completed_version',(select updated_at::text from public.songs where id='complete-confirmed'),true);
update public.songs set is_rehearsal_completed=true
  where id='complete-confirmed' and updated_at=current_setting('qa.completed_version')::timestamptz;
select pg_temp.assert_true((select is_confirmed and is_rehearsal_completed from public.songs where id='complete-confirmed'),
  'a band member can complete a confirmed song while preserving its confirmation state') as assertion;
select pg_temp.assert_true(public.list_song_catalog(p_confirmed=>true,p_limit=>1)->'songs'->0->>'id'='complete-ready'
  and public.list_song_catalog(p_confirmed=>true)->>'total'='1'
  and public.list_song_catalog()->>'confirmed_total'='1',
  'confirmed catalog excludes completed songs before pagination and in the count') as assertion;
select pg_temp.assert_true(public.list_completed_song_catalog()->'songs'->0->>'id'='complete-confirmed'
  and public.list_completed_song_catalog()->>'total'='1'
  and public.list_song_catalog()->>'completed_total'='1',
  'completed catalog and count include only completed songs from the active band') as assertion;
select pg_temp.assert_true(public.list_completed_song_catalog(p_limit=>1,p_offset=>1)->'songs'='[]'::jsonb
  and public.list_completed_song_catalog(p_limit=>1,p_offset=>1)->>'total'='1',
  'completed catalog paginates with a stable total') as assertion;
select pg_temp.expect_error($s$update public.songs set is_rehearsal_completed=true where id='complete-candidate'$s$,
  '23514','database rejects completion for an unconfirmed song') as assertion;
with changed as (
  update public.songs set is_rehearsal_completed=false
  where id='complete-confirmed' and updated_at=current_setting('qa.completed_version')::timestamptz returning id
) select pg_temp.assert_true((select count(*)=0 from changed), 'completion updates invalidate a stale editor version') as assertion;
with changed as (
  update public.songs set is_rehearsal_completed=true where id='complete-foreign' returning id
) select pg_temp.assert_true((select count(*)=0 from changed), 'member cannot mark another band song as completed') as assertion;
update public.songs set is_rehearsal_completed=false where id='complete-confirmed';
select pg_temp.assert_true((select is_confirmed and not is_rehearsal_completed from public.songs where id='complete-confirmed'),
  'completion can be undone independently of confirmation') as assertion;
select pg_temp.assert_true(public.list_song_catalog(p_confirmed=>true)->>'total'='2'
  and public.list_completed_song_catalog()->>'total'='0',
  'undoing completion moves the song back into the confirmed catalog') as assertion;
update public.songs set is_rehearsal_completed=true where id='complete-confirmed';
update public.songs set is_confirmed=false where id='complete-confirmed';
select pg_temp.assert_true((select not is_confirmed and not is_rehearsal_completed from public.songs where id='complete-confirmed'),
  'existing unconfirm requests clear completion atomically') as assertion;
update public.songs set is_confirmed=true where id='complete-confirmed';
select pg_temp.assert_true((select is_confirmed and not is_rehearsal_completed from public.songs where id='complete-confirmed'),
  'reconfirming does not restore a previous completion') as assertion;
reset role;
