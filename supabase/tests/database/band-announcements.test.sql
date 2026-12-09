\set ON_ERROR_STOP on
begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions;
select plan(1);
\ir ../../test-support/band-announcements.sql
select pass('Band announcement reads, leader writes, pinning and band isolation verified');
select * from finish();
rollback;
