begin;

-- Books without a verified positive retail price must stay unpublished.
update public.books
set status = 'draft',
    is_visible_website = false,
    updated_at = now()
where sale_price_vnd <= 0
  and (status = 'active' or is_visible_website = true);

do $$
begin
  alter table public.books
    add constraint books_published_price_positive
    check (sale_price_vnd > 0 or (status = 'draft' and is_visible_website is false));
exception
  when duplicate_object then null;
end;
$$;

-- Maintain each active homepage module without leaving hidden or zero-price
-- books linked to it. Existing eligible selections keep their relative order;
-- missing slots are filled with the module's established merchandising rules.
create or replace function public.admin_assign_homepage_module_books(p_limit integer default 24)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit integer := greatest(1, least(coalesce(p_limit, 24), 100));
  v_module record;
  v_existing integer;
  v_added integer;
  v_total_added integer := 0;
begin
  if not public.is_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  for v_module in
    select id, slug
    from public.homepage_modules
    where is_active = true
    order by sort_order, id
    for update
  loop
    delete from public.book_homepage_modules l
    where l.module_id = v_module.id
      and not exists (
        select 1
        from public.books b
        where b.id = l.book_id
          and b.status = 'active'
          and b.is_visible_website = true
          and b.sale_price_vnd > 0
      );

    with ranked_existing as (
      select l.ctid,
        row_number() over (order by l.sort_order, l.book_id) as position
      from public.book_homepage_modules l
      where l.module_id = v_module.id
    )
    delete from public.book_homepage_modules l
    using ranked_existing r
    where l.ctid = r.ctid
      and r.position > v_limit;

    -- Move current rows aside before inserting positions, avoiding collisions
    -- with the unique (module_id, sort_order) index.
    update public.book_homepage_modules
    set sort_order = sort_order + 1000000
    where module_id = v_module.id;

    select count(*)::integer into v_existing
    from public.book_homepage_modules
    where module_id = v_module.id;

    with ranked_candidates as (
      select b.id as book_id,
        row_number() over (
          order by
            case when v_module.slug = 'grab-save'
              then case when b.inventory_quantity > b.reserved_inventory_quantity then 0 else 1 end
              else 0
            end,
            case when v_module.slug = 'new-upcoming' then b.publication_date end desc nulls last,
            case when v_module.slug = 'grab-save' then b.sale_price_vnd end asc nulls last,
            b.created_at desc,
            b.id
        ) as position
      from public.books b
      where b.status = 'active'
        and b.is_visible_website = true
        and b.sale_price_vnd > 0
        and not exists (
          select 1 from public.book_homepage_modules l
          where l.book_id = b.id and l.module_id = v_module.id
        )
    ), inserted as (
      insert into public.book_homepage_modules (book_id, module_id, sort_order)
      select book_id, v_module.id, 2000000 + v_existing + position
      from ranked_candidates
      where position <= greatest(v_limit - v_existing, 0)
      on conflict (book_id, module_id) do nothing
      returning 1
    )
    select count(*)::integer into v_added from inserted;

    v_total_added := v_total_added + v_added;

    -- Compact to 1..N only after all old and new positions have been moved
    -- above the public range, so the unique-order constraint stays valid.
    update public.book_homepage_modules
    set sort_order = sort_order + 2000000
    where module_id = v_module.id;

    with ordered as (
      select ctid,
        row_number() over (order by sort_order, book_id)::integer as position
      from public.book_homepage_modules
      where module_id = v_module.id
    )
    update public.book_homepage_modules l
    set sort_order = o.position
    from ordered o
    where l.ctid = o.ctid;
  end loop;

  return v_total_added;
end;
$$;

revoke all on function public.admin_assign_homepage_module_books(integer) from public;
grant execute on function public.admin_assign_homepage_module_books(integer) to authenticated;

commit;
