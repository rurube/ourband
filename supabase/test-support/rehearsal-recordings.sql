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
  ('81000000-0000-0000-0000-000000000001'),
  ('81000000-0000-0000-0000-000000000002'),
  ('81000000-0000-0000-0000-000000000003');
set local role service_role;
select public.auth_signup('81000000-0000-0000-0000-000000000001','recorda@invalid','record_a','리더','Recording A',null,repeat('a',64),repeat('b',64));
select public.auth_signup('81000000-0000-0000-0000-000000000002','recordb@invalid','record_b','멤버',null,repeat('b',64),repeat('c',64),null);
select public.auth_signup('81000000-0000-0000-0000-000000000003','recordc@invalid','record_c','외부','Recording B',null,repeat('d',64),repeat('e',64));
select set_config('qa.record_a',band_id::text,true) from public.band_memberships where user_id='81000000-0000-0000-0000-000000000001';
select set_config('qa.record_b',band_id::text,true) from public.band_memberships where user_id='81000000-0000-0000-0000-000000000003';
reset role;

set local request.jwt.claim.sub='81000000-0000-0000-0000-000000000002';
set local role authenticated;
insert into public.rehearsal_recordings(id, band_id, rehearsal_date, title, youtube_url) values
  ('82000000-0000-0000-0000-000000000001', current_setting('qa.record_a')::uuid,'2020-12-02','첫 테이크','https://www.youtube.com/watch?v=abcdefghijk'),
  ('82000000-0000-0000-0000-000000000002', current_setting('qa.record_a')::uuid,'2020-12-02','두 번째 테이크','https://www.youtube.com/watch?v=zyxwvutsrqp&t=25s'),
  ('82000000-0000-0000-0000-000000000003', current_setting('qa.record_a')::uuid,'2020-11-02','','https://www.youtube.com/watch?v=abcdefghijk');
select pg_temp.assert_true(
  (select count(id)=2 from public.rehearsal_recordings where rehearsal_date='2020-12-02'),
  'ordinary member can register multiple recordings on a date without a schedule') as assertion;
insert into public.rehearsal_recordings(id, band_id, rehearsal_date, youtube_url)
  values ('82000000-0000-0000-0000-000000000001',current_setting('qa.record_a')::uuid,'2020-12-02','https://www.youtube.com/watch?v=abcdefghijk')
  on conflict (id) do nothing;
select pg_temp.assert_true(
  (select count(id)=3 from public.rehearsal_recordings),
  'retrying a recording request keeps a single copy') as assertion;
select pg_temp.expect_error($s$insert into public.rehearsal_recordings(band_id,rehearsal_date,youtube_url)
  values(current_setting('qa.record_a')::uuid,'2020-12-02','https://www.youtube.com.example.com/watch?v=abcdefghijk')$s$,
  '23514','database rejects a non-YouTube URL') as assertion;
select pg_temp.expect_error($s$insert into public.rehearsal_recordings(band_id,rehearsal_date,youtube_url)
  values(current_setting('qa.record_b')::uuid,'2020-12-02','https://www.youtube.com/watch?v=abcdefghijk')$s$,
  '42501','member cannot post recordings to another band') as assertion;
reset role;

set local request.jwt.claim.sub='81000000-0000-0000-0000-000000000001';
set local role authenticated;
insert into public.rehearsal_recording_comments(id,band_id,recording_id,content)
  values('83000000-0000-0000-0000-000000000001',current_setting('qa.record_a')::uuid,'82000000-0000-0000-0000-000000000002','두 번째 테이크에 대한 댓글')
  on conflict (id) do nothing;
insert into public.rehearsal_recording_comments(id,band_id,recording_id,content)
  values('83000000-0000-0000-0000-000000000001',current_setting('qa.record_a')::uuid,'82000000-0000-0000-0000-000000000002','두 번째 테이크에 대한 댓글')
  on conflict (id) do nothing;
select pg_temp.assert_true(
  (select count(id)=1 and count(id) filter(where recording_id='82000000-0000-0000-0000-000000000002')=1 from public.rehearsal_recording_comments),
  'comment retry keeps one copy and attaches only to its own recording') as assertion;
select pg_temp.expect_error($s$select created_by from public.rehearsal_recording_comments$s$,
  '42501','band members cannot read comment author identities') as assertion;
select pg_temp.expect_error($s$insert into public.rehearsal_recording_comments(band_id,recording_id,content)
  values(current_setting('qa.record_a')::uuid,'82000000-0000-0000-0000-000000000002',repeat('가',301))$s$,
  '23514','database enforces the comment length') as assertion;
reset role;

set local request.jwt.claim.sub='81000000-0000-0000-0000-000000000003';
set local role authenticated;
select pg_temp.assert_true(
  (select count(id)=0 from public.rehearsal_recordings) and (select count(id)=0 from public.rehearsal_recording_comments),
  'another band cannot read recordings or comments') as assertion;
select pg_temp.expect_error($s$insert into public.rehearsal_recording_comments(band_id,recording_id,content)
  values(current_setting('qa.record_a')::uuid,'82000000-0000-0000-0000-000000000002','다른 밴드')$s$,
  '42501','another band cannot post comments to the recording band') as assertion;
select pg_temp.expect_error($s$insert into public.rehearsal_recording_comments(band_id,recording_id,content)
  values(current_setting('qa.record_b')::uuid,'82000000-0000-0000-0000-000000000002','다른 밴드')$s$,
  '23503','forged comment band cannot link to a foreign recording') as assertion;
reset role;

set local role anon;
select pg_temp.expect_error($s$select id from public.rehearsal_recordings$s$,
  '42501','anonymous visitors cannot read recordings') as assertion;
reset role;
