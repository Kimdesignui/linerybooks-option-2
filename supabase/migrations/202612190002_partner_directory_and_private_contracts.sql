begin;

create table if not exists public.partners (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  partner_type text not null check (partner_type in ('publisher', 'distributor', 'other')),
  address text not null default '',
  hotline text not null default '',
  contact_name text not null default '',
  contact_phone text not null default '',
  logo_path text not null default '',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Preserve the existing publisher directory when moving it from taxonomy terms.
insert into public.partners (id, name, slug, partner_type, is_active, created_at)
select id, name, slug, 'publisher', is_active, created_at
from public.taxonomy_terms
where kind = 'publisher'
on conflict (slug) do nothing;

create table if not exists public.partner_contracts (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.partners(id) on delete cascade,
  file_name text not null,
  storage_path text not null unique,
  mime_type text not null,
  size_bytes bigint not null default 0,
  uploaded_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);

alter table public.partners enable row level security;
alter table public.partner_contracts enable row level security;

drop policy if exists "admins manage partner directory" on public.partners;
create policy "admins manage partner directory" on public.partners for all
  using (public.admin_has_permission('partners.manage'))
  with check (public.admin_has_permission('partners.manage'));

drop policy if exists "super admins view partner contracts" on public.partner_contracts;
create policy "super admins view partner contracts" on public.partner_contracts for select
  using (
    public.admin_has_permission('partners.contracts.view')
    and exists (select 1 from public.admin_users au where au.user_id = auth.uid() and au.role = 'super_admin')
  );

drop policy if exists "partner managers upload contract records" on public.partner_contracts;
create policy "partner managers upload contract records" on public.partner_contracts for insert
  with check (public.admin_has_permission('partners.manage') and uploaded_by = auth.uid());

drop policy if exists "super admins remove partner contracts" on public.partner_contracts;
create policy "super admins remove partner contracts" on public.partner_contracts for delete
  using (
    public.admin_has_permission('partners.contracts.view')
    and exists (select 1 from public.admin_users au where au.user_id = auth.uid() and au.role = 'super_admin')
  );

insert into public.admin_permissions (permission_key, name, group_name, description, sort_order)
values
  ('partners.manage', 'Quản lý nhà cung cấp', 'Nội dung', 'Quản lý hồ sơ nhà xuất bản, nhà phát hành và đối tác cung cấp khác.', 25),
  ('partners.contracts.view', 'Xem hợp đồng đối tác', 'Đặc biệt', 'Quyền riêng dành cho tài khoản Super Admin được chỉ định để xem và tải hồ sơ hợp đồng đối tác.', 51)
on conflict (permission_key) do update set name = excluded.name, group_name = excluded.group_name, description = excluded.description, sort_order = excluded.sort_order;

insert into public.admin_role_permissions (role_key, permission_key)
values ('system_admin', 'partners.manage')
on conflict do nothing;

create or replace function public.admin_set_role_permission(p_role text, p_permission_key text, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  normalized_role text := lower(trim(coalesce(p_role, '')));
  normalized_permission text := lower(trim(coalesce(p_permission_key, '')));
begin
  if not public.admin_has_permission('admin_users.manage') then
    raise exception 'PERMISSION_REQUIRED:admin_users.manage';
  end if;
  if normalized_role = 'super_admin' then
    raise exception 'SUPER_ADMIN_MATRIX_LOCKED';
  end if;
  if normalized_permission = 'partners.contracts.view' then
    raise exception 'SUPER_ADMIN_ONLY_PERMISSION';
  end if;
  if not exists (select 1 from public.admin_roles where role_key = normalized_role) then
    raise exception 'INVALID_ADMIN_ROLE';
  end if;
  if not exists (select 1 from public.admin_permissions where permission_key = normalized_permission) then
    raise exception 'INVALID_ADMIN_PERMISSION';
  end if;
  if p_enabled then
    insert into public.admin_role_permissions (role_key, permission_key) values (normalized_role, normalized_permission) on conflict do nothing;
  else
    delete from public.admin_role_permissions where role_key = normalized_role and permission_key = normalized_permission;
  end if;
end;
$$;

revoke all on function public.admin_set_role_permission(text, text, boolean) from public;
grant execute on function public.admin_set_role_permission(text, text, boolean) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('partner-contracts', 'partner-contracts', false, 20971520, array['application/pdf','image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "partners upload private contracts" on storage.objects;
create policy "partners upload private contracts" on storage.objects for insert to authenticated
  with check (bucket_id = 'partner-contracts' and public.admin_has_permission('partners.manage'));

drop policy if exists "super admins access private contracts" on storage.objects;
create policy "super admins access private contracts" on storage.objects for select to authenticated
  using (
    bucket_id = 'partner-contracts'
    and public.admin_has_permission('partners.contracts.view')
    and exists (select 1 from public.admin_users au where au.user_id = auth.uid() and au.role = 'super_admin')
  );

drop policy if exists "super admins delete private contracts" on storage.objects;
create policy "super admins delete private contracts" on storage.objects for delete to authenticated
  using (
    bucket_id = 'partner-contracts'
    and public.admin_has_permission('partners.contracts.view')
    and exists (select 1 from public.admin_users au where au.user_id = auth.uid() and au.role = 'super_admin')
  );

commit;
