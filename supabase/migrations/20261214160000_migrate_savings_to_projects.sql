-- F3: retira el kind 'savings' de categories.
-- Destructiva A PROPÓSITO, pero sin pérdida de datos: cada categoría de ahorro
-- se convierte en un project (fondo libre: target_amount/deadline null) del
-- mismo household y cada expense de esa categoría se copia 1:1 como
-- project_contributions (monto positivo = aporte). Recién después se borran
-- los expenses (que ahora viven como aportes) y la categoría.
-- Idempotente: si no quedan filas con kind = 'savings', no hace nada.
-- Orden obligatorio: primero migrar datos, luego endurecer el CHECK.

do $$
declare
  v_cat record;
  v_project_id bigint;
  v_contributions bigint;
  v_categories bigint := 0;
  v_total_contributions bigint := 0;
begin
  for v_cat in
    select id, household_id, name, icon, color
      from public.categories
     where kind = 'savings'
     order by id
  loop
    -- 1. La categoría de ahorro se vuelve una meta/fondo libre:
    --    sin target, sin deadline, sin descripción, activa.
    insert into public.projects (
      household_id, name, icon, color, target_amount, deadline, status, description
    )
    values (
      v_cat.household_id, v_cat.name, v_cat.icon, v_cat.color, null, null, 'active', null
    )
    returning id into v_project_id;

    -- 2. Cada expense de la categoría es un aporte al proyecto.
    --    income_id queda null (no vienen de incomes).
    --    El filtro amount <> 0 respeta project_contributions_amount_check
    --    (en expenses la constraint expenses_amount_positive ya lo garantiza).
    insert into public.project_contributions (
      household_id, project_id, amount, date, description, income_id,
      user_uuid, client_id, created_at
    )
    select
      e.household_id, v_project_id, e.amount, e.date, e.description, null,
      e.user_uuid, e.client_id, e.created_at
      from public.expenses e
     where e.category_id = v_cat.id
       and e.amount <> 0;
    get diagnostics v_contributions = row_count;

    -- client_id se copia tal cual (1:1). expenses_client_id_key ya garantiza
    -- unicidad en origen y project_contributions es una tabla nueva, así que
    -- no puede colisionar. Deliberadamente sin ON CONFLICT DO NOTHING: si
    -- alguna vez colisiona preferimos que la migración falle y haga rollback
    -- antes que borrar el expense y perder el aporte.

    -- 3. Borrar TODOS los expenses de la categoría (también los amount = 0,
    --    que no se copiaron). El FK expenses_category_id_fkey es ON DELETE
    --    RESTRICT, por eso los expenses se borran antes que la categoría.
    delete from public.expenses where category_id = v_cat.id;

    -- 4. Borrar la categoría de ahorro.
    delete from public.categories where id = v_cat.id;

    v_categories := v_categories + 1;
    v_total_contributions := v_total_contributions + v_contributions;
  end loop;

  raise notice 'migrate_savings_to_projects: % categorías ahorro -> projects, % aportes copiados',
    v_categories, v_total_contributions;
end;
$$;

-- 'savings' deja de existir como kind: ahorro ahora es un project.
alter table public.categories
  drop constraint if exists categories_kind_check;

alter table public.categories
  add constraint categories_kind_check check (kind in ('expense', 'income'));

-- is_expense quedó obsoleto: kind es la única fuente de verdad.
alter table public.categories
  drop column if exists is_expense;

-- RPC: create_household ya no necesita el fallback is_expense -> savings.
-- Inserta sólo kind (default 'expense' cuando el payload no lo trae).
-- security definer es obligatorio (ver 20260929000000): con la policy
-- "Households - Select" (id = get_my_household_id()), el `insert ... returning *`
-- corre como invoker con profiles.household_id todavía null -> RETURNING no
-- devuelve fila -> v_household null -> insert de categories con household_id
-- null -> viola NOT NULL. Como definer el insert/returning y las escrituras
-- sobre el perfil propio y el household recién creado funcionan.
create or replace function public.create_household(
  p_name text,
  p_categories jsonb default '[]'::jsonb
)
returns public.households
language plpgsql
security definer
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
     set household_id = v_household.id,
         role = 'owner'
   where id = auth.uid();

  insert into public.categories (name, color, icon, household_id, kind)
  select
    c->>'name',
    c->>'color',
    c->>'icon',
    v_household.id,
    coalesce(c->>'kind', 'expense')
  from jsonb_array_elements(coalesce(p_categories, '[]'::jsonb)) as c
  where coalesce(c->>'name', '') <> '';

  return v_household;
end;
$$;

revoke all on function public.create_household(text, jsonb) from public, anon;
grant execute on function public.create_household(text, jsonb) to authenticated;
