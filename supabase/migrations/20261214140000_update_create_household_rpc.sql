-- Estado intermedio, superseded: `security invoker` y sin `role = 'owner'`.
-- Lo reemplaza 20261214160000_migrate_savings_to_projects.sql (restaura
-- definer + owner). NO aplicar esta migración aislada.
--
-- Actualiza create_household para escribir kind en categorías.
-- La app envía kind en el JSON de p_categories; deja de escribir is_expense.
-- Es backward-compatible: si no viene kind, usa is_expense del payload o default.

create or replace function public.create_household(
  p_name text,
  p_categories jsonb default '[]'::jsonb
)
returns public.households
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_household public.households;
begin
  if auth.uid() is null then
    raise exception 'create_household: no authenticated user';
  end if;

  if p_name is null or btrim(p_name) = '' then
    raise exception 'create_household: name is required';
  end if;

  insert into public.households (name)
  values (btrim(p_name))
  returning * into v_household;

  update public.profiles
     set household_id = v_household.id
   where id = auth.uid();

  insert into public.categories (name, color, icon, household_id, kind)
  select
    c->>'name',
    c->>'color',
    c->>'icon',
    v_household.id,
    -- Prefer explicit kind, fallback to is_expense, then default 'expense'
    coalesce(
      c->>'kind',
      case coalesce(c->>'is_expense', 'true')
        when 'false' then 'savings'
        else 'expense'
      end
    )
  from jsonb_array_elements(coalesce(p_categories, '[]'::jsonb)) as c
  where coalesce(c->>'name', '') <> '';

  return v_household;
end;
$$;

revoke all on function public.create_household(text, jsonb) from public, anon;
grant execute on function public.create_household(text, jsonb) to authenticated;
