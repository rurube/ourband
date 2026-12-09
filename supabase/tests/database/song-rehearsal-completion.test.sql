\set ON_ERROR_STOP on
begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions;
select plan(1);
\ir ../../test-support/song-rehearsal-completion.sql
select pass('Song rehearsal completion state, catalog, and band permissions verified');
select * from finish();
rollback;
