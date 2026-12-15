-- Categories transición a kind: {expense, income, savings}.
-- is_expense se queda legacy y se retira en fase posterior.
-- Global (no por household): la seed RPC inserta con kind explícito.

alter table public.categories
  add column kind text not null default 'expense';

alter table public.categories
  add constraint categories_kind_check check (kind in ('expense', 'income', 'savings'));

-- Backfill global: rows existentes usan is_expense para determinar el kind.
update public.categories
  set kind = case
    when is_expense = false then 'savings'
    else 'expense'
  end,
  last_modified_at = now();
