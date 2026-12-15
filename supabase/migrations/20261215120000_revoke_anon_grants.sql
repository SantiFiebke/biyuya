-- Least-privilege: las migraciones de incomes/projects heredaron
-- `grant all ... to anon` en tablas y secuencias. Inerte mientras RLS esté
-- activo, pero anon no debe tener privilegios sobre datos de un household.
-- Se revoca solo a anon; authenticated y service_role conservan los suyos.

revoke all on table public.incomes from anon;
revoke all on sequence public.incomes_id_seq from anon;

revoke all on table public.projects from anon;
revoke all on sequence public.projects_id_seq from anon;

revoke all on table public.project_contributions from anon;
revoke all on sequence public.project_contributions_id_seq from anon;
