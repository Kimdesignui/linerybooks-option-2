alter table public.site_banners
  add column if not exists caption_en text not null default '',
  add column if not exists caption_vi text not null default '';

insert into public.site_banner_positions (code, name, sort_order)
values ('WELCOME_SCREEN', 'Màn chào mừng người dùng', 0)
on conflict (code) do update
set name = excluded.name,
    status = 'published',
    updated_at = now();
