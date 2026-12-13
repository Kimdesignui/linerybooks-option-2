begin;

alter table public.promotions
  add column if not exists promotion_type text not null default 'systemwide';

alter table public.promotions alter column code drop not null;
alter table public.promotions drop constraint if exists promotions_promotion_type_check;
alter table public.promotions add constraint promotions_promotion_type_check
  check (promotion_type in ('systemwide', 'product'));
alter table public.promotions drop constraint if exists promotions_scope_code_check;
alter table public.promotions add constraint promotions_scope_code_check
  check ((promotion_type = 'systemwide' and nullif(trim(code), '') is not null)
      or (promotion_type = 'product' and code is null));

create table if not exists public.promotion_products (
  promotion_id uuid not null references public.promotions(id) on delete cascade,
  book_id uuid not null references public.books(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (promotion_id, book_id)
);
create index if not exists promotion_products_book_idx on public.promotion_products(book_id);
alter table public.promotion_products enable row level security;

drop policy if exists "public reads active promotion products" on public.promotion_products;
create policy "public reads active promotion products" on public.promotion_products
  for select using (exists (
    select 1 from public.promotions p
    where p.id = promotion_id and p.promotion_type = 'product' and p.is_active
      and (p.starts_at is null or p.starts_at <= now())
      and (p.ends_at is null or p.ends_at >= now())
  ));
drop policy if exists "admins manage promotion products" on public.promotion_products;
create policy "admins manage promotion products" on public.promotion_products
  for all using (public.is_admin()) with check (public.is_admin());

create or replace function public.admin_set_promotion_products(p_promotion_id uuid, p_book_ids uuid[])
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if not exists (select 1 from public.promotions where id = p_promotion_id and promotion_type = 'product') then
    raise exception 'PRODUCT_PROMOTION_NOT_FOUND';
  end if;
  delete from public.promotion_products where promotion_id = p_promotion_id;
  insert into public.promotion_products (promotion_id, book_id)
  select p_promotion_id, selected.book_id
  from (select distinct unnest(coalesce(p_book_ids, '{}'::uuid[])) as book_id) selected;
end;
$$;
revoke all on function public.admin_set_promotion_products(uuid, uuid[]) from public;
grant execute on function public.admin_set_promotion_products(uuid, uuid[]) to authenticated;

-- Product reductions are fixed into each order line at checkout. Systemwide
-- voucher reductions remain order-level reductions and are checked in SQL.
create or replace function public.create_order_from_cart(
  p_fulfillment_method text,
  p_payment_method text,
  p_shipping_address jsonb default '{}'::jsonb,
  p_delivery_notes text default '',
  p_guest_email text default null,
  p_promotion_code text default null
)
returns table(order_id uuid, order_number text)
language plpgsql security definer set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_cart_id uuid;
  v_order_id uuid;
  v_order_number text;
  v_subtotal numeric(12,0) := 0;
  v_discount numeric(12,0) := 0;
  v_delivery_fee numeric(12,0) := 0;
  v_promotion public.promotions;
  v_line record;
  v_unit_price numeric(12,0);
begin
  if v_user_id is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_fulfillment_method not in ('pickup', 'delivery') then raise exception 'INVALID_FULFILLMENT_METHOD'; end if;

  if p_fulfillment_method = 'delivery' then
    select coalesce(dz.fee_vnd, 0) into v_delivery_fee
    from public.delivery_zones dz
    where dz.is_active = true and lower(trim(dz.name)) = lower(trim(coalesce(p_shipping_address ->> 'city', '')))
    order by dz.sort_order asc limit 1;
  end if;
  select id into v_cart_id from public.carts where user_id = v_user_id for update;
  if v_cart_id is null or not exists (select 1 from public.cart_items where cart_id = v_cart_id) then raise exception 'CART_EMPTY'; end if;

  if nullif(trim(p_promotion_code), '') is not null then
    select * into v_promotion from public.promotions
    where upper(code) = upper(trim(p_promotion_code)) and promotion_type = 'systemwide'
      and is_active = true and (starts_at is null or starts_at <= now())
      and (ends_at is null or ends_at >= now()) and (usage_limit is null or usage_count < usage_limit)
    for update;
    if not found then raise exception 'PROMOTION_INVALID'; end if;
  end if;

  v_order_number := 'LINERY-' || to_char(clock_timestamp(), 'YYYYMMDDHH24MISSMS');
  insert into public.orders (order_number, user_id, guest_email, status, payment_status, fulfillment_method, payment_method, shipping_address, delivery_notes, promotion_id)
  values (v_order_number, v_user_id, nullif(trim(p_guest_email), ''), 'pending', 'pending', p_fulfillment_method, nullif(trim(p_payment_method), ''), coalesce(p_shipping_address, '{}'::jsonb), nullif(trim(p_delivery_notes), ''), v_promotion.id)
  returning id into v_order_id;

  for v_line in
    select ci.book_id, ci.quantity, b.isbn, b.title, b.sale_price_vnd,
      greatest(coalesce(b.inventory_quantity, 0) - coalesce(b.reserved_inventory_quantity, 0), 0) as available_quantity,
      promo.discount_type as product_discount_type, promo.discount_value as product_discount_value
    from public.cart_items ci join public.books b on b.id = ci.book_id
    left join lateral (
      select p.discount_type, p.discount_value
      from public.promotion_products pp join public.promotions p on p.id = pp.promotion_id
      where pp.book_id = b.id and p.promotion_type = 'product' and p.is_active
        and (p.starts_at is null or p.starts_at <= now()) and (p.ends_at is null or p.ends_at >= now())
      order by case when p.discount_type = 'percent' then b.sale_price_vnd * p.discount_value / 100 else p.discount_value end desc
      limit 1
    ) promo on true
    where ci.cart_id = v_cart_id for update of b
  loop
    if v_line.available_quantity < v_line.quantity then raise exception 'INSUFFICIENT_STOCK:%', v_line.title; end if;
    v_unit_price := coalesce(v_line.sale_price_vnd, 0);
    if v_line.product_discount_type = 'percent' then
      v_unit_price := greatest(1, v_unit_price - round(v_unit_price * v_line.product_discount_value / 100));
    elsif v_line.product_discount_type = 'fixed' then
      v_unit_price := greatest(1, v_unit_price - least(v_unit_price - 1, v_line.product_discount_value));
    end if;
    v_subtotal := v_subtotal + (v_unit_price * v_line.quantity);
    insert into public.order_items (order_id, book_id, isbn, title_snapshot, unit_price_vnd, quantity, line_total_vnd)
    values (v_order_id, v_line.book_id, v_line.isbn, v_line.title, v_unit_price, v_line.quantity, v_unit_price * v_line.quantity);
    update public.books set reserved_inventory_quantity = coalesce(reserved_inventory_quantity, 0) + v_line.quantity, updated_at = now() where id = v_line.book_id;
    insert into public.inventory_transactions (book_id, order_id, transaction_type, quantity_delta, note, created_by)
    values (v_line.book_id, v_order_id, 'reservation', v_line.quantity, 'Giữ hàng khi tạo đơn', v_user_id);
  end loop;

  if v_promotion.id is not null then
    if v_subtotal < v_promotion.minimum_order_value then raise exception 'PROMOTION_MINIMUM_NOT_MET'; end if;
    v_discount := case when v_promotion.discount_type = 'percent' then round(v_subtotal * v_promotion.discount_value / 100) else least(v_subtotal, v_promotion.discount_value) end;
    update public.promotions set usage_count = usage_count + 1, updated_at = now() where id = v_promotion.id;
  end if;
  update public.orders set subtotal_vnd = v_subtotal, discount_vnd = v_discount, delivery_fee_vnd = v_delivery_fee, total_vnd = greatest(v_subtotal - v_discount, 0) + v_delivery_fee, updated_at = now() where id = v_order_id;
  insert into public.order_payments (order_id, provider, amount_vnd, status)
  values (v_order_id, coalesce(nullif(trim(p_payment_method), ''), 'manual'), greatest(v_subtotal - v_discount, 0) + v_delivery_fee, 'pending');
  insert into public.order_status_history (order_id, to_status, note, changed_by) values (v_order_id, 'pending', 'Tạo đơn từ giỏ hàng', v_user_id);
  delete from public.cart_items where cart_id = v_cart_id;
  return query select v_order_id, v_order_number;
end;
$$;
revoke all on function public.create_order_from_cart(text, text, jsonb, text, text, text) from public;
grant execute on function public.create_order_from_cart(text, text, jsonb, text, text, text) to authenticated;

insert into public.admin_sidebar_menu_items (menu_key, label, href, icon, section, parent_key, sort_order, is_group)
values ('books-tags', 'Tag sách', '/admin/books/tags', 'bi-bookmark', 'Quản lý sách', null, 23, false)
on conflict (menu_key) do nothing;

commit;
