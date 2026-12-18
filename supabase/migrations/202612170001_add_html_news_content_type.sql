alter table public.news_posts
  drop constraint if exists news_posts_content_type_check;

alter table public.news_posts
  add constraint news_posts_content_type_check
  check (content_type in ('news', 'emagazine', 'html'));
