create or replace function public.record_admin_activity()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  snapshot jsonb;
  before_snapshot jsonb := '{}'::jsonb;
  changes jsonb := '{}'::jsonb;
  resource_id text;
begin
  if auth.uid() is null or not coalesce(public.is_admin(), false) then
    return coalesce(new, old);
  end if;

  if tg_op = 'DELETE' then
    snapshot := to_jsonb(old);
  else
    snapshot := to_jsonb(new);
  end if;

  if tg_op = 'UPDATE' then
    before_snapshot := to_jsonb(old);
  end if;

  snapshot := snapshot - array['password', 'encrypted_password', 'secret', 'api_key', 'token', 'access_token', 'refresh_token'];
  before_snapshot := before_snapshot - array['password', 'encrypted_password', 'secret', 'api_key', 'token', 'access_token', 'refresh_token'];

  if tg_op = 'UPDATE' then
    select coalesce(jsonb_object_agg(fields.key, jsonb_build_object('before', before_snapshot -> fields.key, 'after', snapshot -> fields.key)), '{}'::jsonb)
      into changes
      from (
        select jsonb_object_keys(before_snapshot) as key
        union
        select jsonb_object_keys(snapshot) as key
      ) as fields
     where before_snapshot -> fields.key is distinct from snapshot -> fields.key;
  end if;

  resource_id := coalesce(snapshot ->> 'id', snapshot ->> 'user_id', snapshot ->> 'slug', before_snapshot ->> 'id', before_snapshot ->> 'user_id', before_snapshot ->> 'slug');

  insert into public.admin_activity_logs (actor_id, actor_email, action, resource_type, resource_id, summary)
  values (
    auth.uid(),
    (select email from auth.users where id = auth.uid()),
    lower(tg_op),
    tg_table_name,
    resource_id,
    jsonb_build_object('table', tg_table_name, 'operation', lower(tg_op), 'snapshot', snapshot, 'changes', changes)
  );

  return coalesce(new, old);
end;
$$;

revoke all on function public.record_admin_activity() from public;
