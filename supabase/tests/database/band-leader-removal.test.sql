\set ON_ERROR_STOP on
begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions;
select plan(1);
\ir ../../test-support/band-leader-removal.sql
select pass('Band removal scopes, leader authority, confirmation and data integrity verified');
select * from finish();
rollback;
