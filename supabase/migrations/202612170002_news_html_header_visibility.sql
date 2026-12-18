begin;

alter table public.news_posts
  add column if not exists show_html_header boolean not null default true;

commit;
