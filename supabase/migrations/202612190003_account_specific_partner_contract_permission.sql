begin;

create table if not exists public.admin_user_permissions (
  user_id uuid not null references public.admin_users(user_id) on delete cascade,
  permission_key text not null references public.admin_permissions(permission_key) on delete cascade
    check (permission_key in ('partners.manage', 'partners.contracts.view')),
  granted_by uuid references public.admin_users(user_id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (user_id, permission_key)
);

alter table public.admin_user_permissions enable row level security;
revoke all on public.admin_user_permissions from public, anon, authenticated;

insert into public.admin_permissions (permission_key, name, group_name, description, sort_order)
  values ('partners.contracts.view', 'Xem hợp đồng đối tác', 'Đặc biệt', 'Quyền riêng được cấp cho tài khoản Super Admin được chỉ định để xem và tải hồ sơ hợp đồng đối tác.', 51)
on conflict (permission_key) do update
set name = excluded.name, group_name = excluded.group_name, description = excluded.description, sort_order = excluded.sort_order;

-- Keep the new partner permissions account-scoped for Super Admins.
delete from public.admin_role_permissions
where role_key = 'super_admin'
  and permission_key in ('partners.manage', 'partners.contracts.view');

do $$
declare
  target_user_id uuid;
begin
  select au.user_id into target_user_id
  from public.admin_users au
  join auth.users u on u.id = au.user_id
  where lower(u.email) = 'pt.thietke@gmail.com'
    and au.role = 'super_admin'
  limit 1;

  if target_user_id is null then
    raise exception 'TARGET_SUPER_ADMIN_NOT_FOUND:pt.thietke@gmail.com';
  end if;

  insert into public.admin_user_permissions (user_id, permission_key)
  values
    (target_user_id, 'partners.manage'),
    (target_user_id, 'partners.contracts.view')
  on conflict (user_id, permission_key) do nothing;
end;
$$;

create or replace function public.admin_has_permission(p_permission_key text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.admin_users au
    join public.admin_role_permissions arp on arp.role_key = au.role
    where au.user_id = auth.uid()
      and arp.permission_key = lower(trim(coalesce(p_permission_key, '')))
  ) or (
    lower(trim(coalesce(p_permission_key, ''))) in ('partners.manage', 'partners.contracts.view')
    and exists (
      select 1
      from public.admin_users au
      join public.admin_user_permissions aup on aup.user_id = au.user_id
      where au.user_id = auth.uid()
        and au.role = 'super_admin'
        and aup.permission_key = lower(trim(coalesce(p_permission_key, '')))
    )
  );
$$;

create or replace function public.admin_get_my_access()
returns table(role_key text, role_name text, permissions text[])
language sql
stable
security definer
set search_path = public
as $$
  with effective_permissions as (
    select au.user_id, au.role, arp.permission_key
    from public.admin_users au
    join public.admin_role_permissions arp on arp.role_key = au.role
    union
    select au.user_id, au.role, aup.permission_key
    from public.admin_users au
    join public.admin_user_permissions aup on aup.user_id = au.user_id
    where au.role = 'super_admin'
  )
  select au.role, ar.name,
    coalesce(array_agg(ep.permission_key order by ap.sort_order) filter (where ep.permission_key is not null), '{}'::text[])
  from public.admin_users au
  join public.admin_roles ar on ar.role_key = au.role
  left join effective_permissions ep on ep.user_id = au.user_id
  left join public.admin_permissions ap on ap.permission_key = ep.permission_key
  where au.user_id = auth.uid()
  group by au.role, ar.name;
$$;

commit;
