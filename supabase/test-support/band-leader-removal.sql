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

insert into auth.users(id) values ('93000000-0000-0000-0000-000000000001'), ('93000000-0000-0000-0000-000000000002');
set local role service_role;
select set_config('qa.remove_a', public.auth_signup('93000000-0000-0000-0000-000000000001','removea@invalid','remove_a','리더','Removal A',null,repeat('a',64),repeat('b',64))::text,true);
select set_config('qa.remove_b', public.auth_signup('93000000-0000-0000-0000-000000000002','removeb@invalid','remove_b','다른 밴드 리더','Removal B',null,repeat('c',64),repeat('d',64))::text,true);
select public.auth_add_membership('93000000-0000-0000-0000-000000000002','기타 멤버',null,repeat('b',64),null);
select set_config('qa.remove_joined', created_at::text, true) from public.band_memberships
where band_id=current_setting('qa.remove_a')::uuid and user_id='93000000-0000-0000-0000-000000000002';
insert into public.songs(id,band_id,title,artist,vocal_type,created_by)
values ('removal-song',current_setting('qa.remove_a')::uuid,'합주곡','가수','mixed','93000000-0000-0000-0000-000000000002'),
  ('retained-song',current_setting('qa.remove_b')::uuid,'다른 합주곡','가수','mixed','93000000-0000-0000-0000-000000000002');
insert into private.votes(song_id,user_id,vote_type) values('removal-song','93000000-0000-0000-0000-000000000002',1);
insert into public.band_announcements(band_id,title,content)
values(current_setting('qa.remove_a')::uuid,'지울 공지','내용'),(current_setting('qa.remove_b')::uuid,'남길 공지','내용');
insert into public.rehearsal_recordings(id,band_id,rehearsal_date,youtube_url)
values('93000000-0000-0000-0000-000000000003',current_setting('qa.remove_a')::uuid,'2026-11-01','https://www.youtube.com/watch?v=abcdefghijk');
insert into public.rehearsal_recording_comments(band_id,recording_id,content)
values(current_setting('qa.remove_a')::uuid,'93000000-0000-0000-0000-000000000003','녹음 댓글');
reset role;

set local request.jwt.claim.sub='93000000-0000-0000-0000-000000000002';
set local role authenticated;
select set_config('request.headers',json_build_object('x-band-id',current_setting('qa.remove_a'))::text,true);
select set_config('qa.remove_rehearsal', public.save_rehearsal('2026-11-01',
  '[{"song_id":"removal-song","sessions":[{"session_type":"guitar","member_id":"93000000-0000-0000-0000-000000000002"}]}]')::text, true);
select set_config('qa.remove_version', (select updated_at::text from public.rehearsals where id=current_setting('qa.remove_rehearsal')::uuid),true);
select public.request_member_pin_reset(current_setting('qa.remove_a')::uuid);
select pg_temp.expect_error($s$select public.remove_band_member(current_setting('qa.remove_a')::uuid,'93000000-0000-0000-0000-000000000001',now())$s$,
  '42501','member cannot remove another member even as leader of a different band') as assertion;
select pg_temp.expect_error($s$select public.delete_band(current_setting('qa.remove_a')::uuid,'Removal A')$s$,
  '42501','member cannot delete their band') as assertion;
reset role;

set local request.jwt.claim.sub='93000000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.expect_error($s$select public.remove_band_member(current_setting('qa.remove_a')::uuid,auth.uid(),now())$s$,
  '22023','leader cannot remove themself') as assertion;
select pg_temp.expect_error($s$select public.delete_band(current_setting('qa.remove_b')::uuid,'Removal B')$s$,
  '42501','leader cannot delete another band') as assertion;
select pg_temp.expect_error($s$select public.delete_band(current_setting('qa.remove_a')::uuid,'Wrong name')$s$,
  '22023','deletion requires the exact current band name') as assertion;
select pg_temp.assert_true(public.remove_band_member(current_setting('qa.remove_a')::uuid,'93000000-0000-0000-0000-000000000002',current_setting('qa.remove_joined')::timestamptz),
  'leader removes the selected membership') as assertion;
select pg_temp.assert_true(not public.remove_band_member(current_setting('qa.remove_a')::uuid,'93000000-0000-0000-0000-000000000002',current_setting('qa.remove_joined')::timestamptz),
  'repeated removal makes no additional changes') as assertion;
select pg_temp.assert_true((
  select s.member_id is null and s.nickname_snapshot='기타 멤버' and r.updated_at>current_setting('qa.remove_version')::timestamptz
  from public.rehearsals r join public.rehearsal_songs rs on rs.rehearsal_id=r.id join public.rehearsal_sessions s on s.rehearsal_song_id=rs.id
  where r.id=current_setting('qa.remove_rehearsal')::uuid), 'session nickname remains editable and stale rehearsal versions are invalidated') as assertion;
select pg_temp.assert_true((select count(*)=0 from public.get_member_reset_requests(current_setting('qa.remove_a')::uuid)),
  'removal clears pending PIN reset consent for that membership') as assertion;
select pg_temp.assert_true((select likes=1 from public.get_song_stats(array['removal-song'])),
  'removal preserves prior band contributions') as assertion;
reset role;

set local request.jwt.claim.sub='93000000-0000-0000-0000-000000000002';
set local role authenticated;
select pg_temp.assert_true((select count(*)=0 from public.band_announcements),
  'removed member immediately loses access with the old band header') as assertion;
select set_config('request.headers',json_build_object('x-band-id',current_setting('qa.remove_b'))::text,true);
select pg_temp.assert_true((select login_id='remove_b' from public.profiles where id=auth.uid())
  and exists(select 1 from public.songs where id='retained-song'), 'removed member keeps their account and other bands') as assertion;
reset role;

set local role service_role;
select public.auth_add_membership('93000000-0000-0000-0000-000000000002','다시 참여',null,repeat('b',64),null);
update public.band_memberships set created_at=clock_timestamp() where user_id='93000000-0000-0000-0000-000000000002' and band_id=current_setting('qa.remove_a')::uuid;
reset role;

set local request.jwt.claim.sub='93000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.headers',json_build_object('x-band-id',current_setting('qa.remove_a'))::text,true);
select pg_temp.assert_true(not public.remove_band_member(current_setting('qa.remove_a')::uuid,'93000000-0000-0000-0000-000000000002',current_setting('qa.remove_joined')::timestamptz),
  'stale confirmation cannot remove a rejoined membership') as assertion;
select public.transfer_band_leader(current_setting('qa.remove_a')::uuid,'93000000-0000-0000-0000-000000000002');
select pg_temp.expect_error($s$select public.delete_band(current_setting('qa.remove_a')::uuid,'Removal A')$s$,
  '42501','previous leader cannot delete after handing over leadership') as assertion;
reset role;

set local request.jwt.claim.sub='93000000-0000-0000-0000-000000000002';
set local role authenticated;
select public.delete_band(current_setting('qa.remove_a')::uuid,'Removal A');
reset role;

select pg_temp.assert_true(not exists(select 1 from public.bands where id=current_setting('qa.remove_a')::uuid)
  and not exists(select 1 from public.band_memberships where band_id=current_setting('qa.remove_a')::uuid)
  and not exists(select 1 from private.band_invites where band_id=current_setting('qa.remove_a')::uuid)
  and not exists(select 1 from public.songs where id='removal-song')
  and not exists(select 1 from private.votes where song_id='removal-song')
  and not exists(select 1 from public.rehearsals where id=current_setting('qa.remove_rehearsal')::uuid)
  and not exists(select 1 from public.rehearsal_recordings where band_id=current_setting('qa.remove_a')::uuid)
  and not exists(select 1 from public.rehearsal_recording_comments where band_id=current_setting('qa.remove_a')::uuid)
  and not exists(select 1 from public.band_announcements where band_id=current_setting('qa.remove_a')::uuid),
  'current leader deletes band relationships, invite, songs, history, recordings and notices atomically') as assertion;
select pg_temp.assert_true((select count(*)=2 from public.profiles where login_id in ('remove_a','remove_b'))
  and exists(select 1 from public.songs where id='retained-song')
  and exists(select 1 from public.band_announcements where band_id=current_setting('qa.remove_b')::uuid),
  'band deletion preserves both accounts and all data in other bands') as assertion;

set local role anon;
select pg_temp.expect_error($s$select public.delete_band(current_setting('qa.remove_b')::uuid,'Removal B')$s$,
  '42501','anonymous users cannot execute band deletion') as assertion;
reset role;
