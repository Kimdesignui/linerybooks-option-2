update public.admin_sidebar_menu_items
set icon = 'bi-bookmark'
where menu_key = 'books-tags'
  and icon is distinct from 'bi-bookmark';
