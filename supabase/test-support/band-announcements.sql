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
  ('91000000-0000-0000-0000-000000000001'),
  ('91000000-0000-0000-0000-000000000002'),
  ('91000000-0000-0000-0000-000000000003');
set local role service_role;
select public.auth_signup('91000000-0000-0000-0000-000000000001','noticea@invalid','notice_a','리더','Notice A',null,repeat('a',64),repeat('b',64));
select public.auth_signup('91000000-0000-0000-0000-000000000002','noticeb@invalid','notice_b','멤버',null,repeat('b',64),repeat('c',64),null);
select public.auth_signup('91000000-0000-0000-0000-000000000003','noticec@invalid','notice_c','외부','Notice B',null,repeat('d',64),repeat('e',64));
select set_config('qa.notice_a',band_id::text,true) from public.band_memberships where user_id='91000000-0000-0000-0000-000000000001';
select set_config('qa.notice_b',band_id::text,true) from public.band_memberships where user_id='91000000-0000-0000-0000-000000000003';
select public.auth_add_membership('91000000-0000-0000-0000-000000000001','두 번째 밴드 멤버',null,repeat('e',64),null);
insert into public.band_announcements(band_id,title,content)
  values(current_setting('qa.notice_b')::uuid,'다른 밴드 공지','다른 밴드의 공지 본문');
reset role;

set local request.jwt.claim.sub='91000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.headers',json_build_object('x-band-id',current_setting('qa.notice_a'))::text,true);
insert into public.band_announcements(id,band_id,title,content,is_pinned) values
  ('92000000-0000-0000-0000-000000000001',current_setting('qa.notice_a')::uuid,'합주 장소',E'지하 2층\n저녁 7시',true),
  ('92000000-0000-0000-0000-000000000002',current_setting('qa.notice_a')::uuid,'이번 주 취소','일정을 확인해주세요.',false);
insert into public.band_announcements(id,band_id,title,content)
  values('92000000-0000-0000-0000-000000000002',current_setting('qa.notice_a')::uuid,'이번 주 취소','일정을 확인해주세요.')
  on conflict (id) do nothing;
select pg_temp.assert_true((select count(*)=2 from public.band_announcements),'leader saves notices only for the selected band and retries do not duplicate') as assertion;
select pg_temp.assert_true((select title='합주 장소' from public.band_announcements order by is_pinned desc,created_at desc,id desc limit 1),
  'pinned notice is displayed first') as assertion;
select set_config('qa.notice_original',(select updated_at::text from public.band_announcements where id='92000000-0000-0000-0000-000000000001'),true);
update public.band_announcements set content=E'지하 2층\n저녁 8시',is_pinned=false
  where id='92000000-0000-0000-0000-000000000001' and updated_at=current_setting('qa.notice_original')::timestamptz;
select pg_temp.assert_true((select not is_pinned and content=E'지하 2층\n저녁 8시' and updated_at>current_setting('qa.notice_original')::timestamptz
  from public.band_announcements where id='92000000-0000-0000-0000-000000000001'),'leader can edit or unpin and gets a new version') as assertion;
with removed as (
  delete from public.band_announcements where id='92000000-0000-0000-0000-000000000001'
    and updated_at=current_setting('qa.notice_original')::timestamptz returning id
) select pg_temp.assert_true((select count(*)=0 from removed),'version check prevents deleting a changed notice') as assertion;
select pg_temp.expect_error($s$insert into public.band_announcements(band_id,title,content)
  values(current_setting('qa.notice_a')::uuid,E'   \n','공지 내용')$s$,
  '23514','blank title rejected by database') as assertion;
select pg_temp.expect_error($s$insert into public.band_announcements(band_id,title,content)
  values(current_setting('qa.notice_a')::uuid,'긴 공지',repeat('가',4001))$s$,
  '23514','overlong content rejected by database') as assertion;
select set_config('request.headers',json_build_object('x-band-id',current_setting('qa.notice_b'))::text,true);
select pg_temp.assert_true((select count(*)=1 and min(title)='다른 밴드 공지' from public.band_announcements),
  'selecting another joined band shows only its notices') as assertion;
select pg_temp.expect_error($s$insert into public.band_announcements(band_id,title,content)
  values(current_setting('qa.notice_a')::uuid,'잘못된 밴드','공지 내용')$s$,
  '42501','leader cannot post to a different band than the selected band') as assertion;
select pg_temp.expect_error($s$insert into public.band_announcements(band_id,title,content)
  values(current_setting('qa.notice_b')::uuid,'다른 밴드 공지','공지 내용')$s$,
  '42501','leadership in one band does not grant writing in another') as assertion;
reset role;

set local request.jwt.claim.sub='91000000-0000-0000-0000-000000000002';
set local role authenticated;
select set_config('request.headers',json_build_object('x-band-id',current_setting('qa.notice_a'))::text,true);
select pg_temp.assert_true((select count(*)=2 from public.band_announcements),'ordinary member can read all notices in their band') as assertion;
with changed as (update public.band_announcements set is_pinned=true returning id)
select pg_temp.assert_true((select count(*)=0 from changed),'ordinary member cannot edit or pin notices') as assertion;
with removed as (delete from public.band_announcements returning id)
select pg_temp.assert_true((select count(*)=0 from removed),'ordinary member cannot delete notices') as assertion;
select set_config('request.headers',json_build_object('x-band-id',current_setting('qa.notice_b'))::text,true);
select pg_temp.assert_true((select count(*)=0 from public.band_announcements),'outsider cannot read announcements using a forged header') as assertion;
reset role;

set local request.jwt.claim.sub='91000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.headers',json_build_object('x-band-id',current_setting('qa.notice_a'))::text,true);
select public.transfer_band_leader(current_setting('qa.notice_a')::uuid,'91000000-0000-0000-0000-000000000002');
select pg_temp.expect_error($s$insert into public.band_announcements(band_id,title,content)
  values(current_setting('qa.notice_a')::uuid,'이전 리더','공지 내용')$s$,
  '42501','former leader loses notice write access after handoff') as assertion;
reset role;

set local request.jwt.claim.sub='91000000-0000-0000-0000-000000000002';
set local role authenticated;
with removed as (delete from public.band_announcements where id='92000000-0000-0000-0000-000000000002' returning id)
select pg_temp.assert_true((select count(*)=1 from removed),'new leader can delete an existing notice') as assertion;
reset role;

set local role anon;
select pg_temp.expect_error($s$select id from public.band_announcements$s$,'42501','anonymous visitor cannot read notices') as assertion;
reset role;
