begin;

alter table public.partners
  add column if not exists email text not null default '';

commit;
