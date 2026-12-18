alter table public.news_post_blocks
  drop constraint if exists news_post_blocks_block_type_check;

alter table public.news_post_blocks
  add constraint news_post_blocks_block_type_check
  check (block_type in ('paragraph', 'heading', 'image', 'quote', 'list'));
