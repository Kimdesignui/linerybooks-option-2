alter table public.creators
  add column if not exists awards_vi text,
  add column if not exists academic_title_vi text,
  add column if not exists bio_html_vi text;

comment on column public.creators.awards_vi is 'Vietnamese translation of creator awards; one item per line or semicolon-delimited.';
comment on column public.creators.academic_title_vi is 'Vietnamese translation of creator academic titles; one item per line or semicolon-delimited.';
comment on column public.creators.bio_html_vi is 'Vietnamese translation of creator biography.';
