# Plan: Ingresos y Proyectos (Metas de ahorro)

> **Estado:** propuesta para revisión (no ejecutada) · **Fecha:** 2026-12-12 · **Base:** código auditado y gate-clean (analyze 0 · 601/601 tests · verify-skills 5/5 PASS)
> **Objetivo del pedido:** (1) registro y seguimiento de **ingresos**, espejo de gastos; (2) módulo de **proyectos/metas de ahorro** (cuánto ahorro por proyecto, metas a alcanzar, progreso).

---

## 1. Contexto y principios de diseño

App de uso personal con soporte de *household* (todo el dato se scopea por `household_id` vía RLS en Supabase). Este plan:

- **Reutiliza** la plantilla de features ya auditada (`expenses` como molde exacto): mismas capas, mismos patrones de failure tipada, Result, sync outbox y controllers con `RequestGuard`.
- **Minimiza el riesgo** sobre lo existente: los ingresos van a **tabla propia** (nada de contaminar los totales de gastos); lo compartido se extiende por adición.
- **YAGNI**: sin multi-moneda (ARS única asumida), sin inversiones, sin integraciones bancarias, sin motor de recurrencia en F1/F2 (ver Apéndice).
- Cada fase cierra con los mismos gates ya usados: `dart format` → `flutter analyze` 0 → suite verde → `verify-skills` PASS → auditoría sherlock.

---

## 2. Estado actual relevante (mapa verificado)

| Área | Hoy |
|---|---|
| Persistencia | Supabase PostgreSQL + RLS (`get_my_household_id()`), migraciones en `supabase/migrations/` (última: `20260925130000_add_category_is_expense.sql`) |
| Movimientos | **Única tabla `expenses`** (id, amount, date, description, household_id, category_id, user_uuid, client_id, created_at, last_modified_at). Sin diferenciación ingreso/gasto |
| Categorías | `categories` con `is_expense bool DEFAULT true`. `isExpense=false` hoy = "no gasto" y se usa como **Ahorro** |
| Totales | `lib/src/features/expenses/domain/expense_totals.dart` → `excludedCategoryIds()` / `sumCountableExpenses()` |
| Savings | `SavingsReport` (meta automática = 3× gasto mensual, no configurable) — `report_repository_impl.getSavingsReport()` usa categorías `isExpense=false` como entradas de ahorro |
| Budgets | `Category.budgetAmount` + `BudgetProgressSection` |
| Sync | Outbox: `PendingExpenseStore` (SharedPreferences) + `ExpenseSyncService.flush()` con retry al recuperar conectividad (`isOnlineProvider`); `clientId` uuid para idempotencia |
| Navegación | `AppRoute` enum + `StatefulShellRoute` con **4 branches** (Home, Expenses, Reports, Profile) + `kTabDestinations`; MainShell adaptativa (Bar <600 / Rail 600–840 / Drawer ≥840) |
| Home | `homeDerivedProvider`: monthlyTotal (gastos countables), top5, duplicates, proyección |
| Tests | 601/601 verdes; plantilla de tests por capa (controller/repo/view/widget) para clonar |
| Docs | `docs/` con screenshots + WIDGET.md; sin ADRs previos (este plan inaugura `docs/plans/`) |

---

## 3. Decisiones propuestas (recomendación + alternativas)

### D1 — Modelo de ingresos: **tabla `incomes` espejo (recomendada)**
- **Recomendada (C):** tabla `incomes` espejo de `expenses` + `categories.kind` para distinguir tipos. Semántica limpia, `neto = ingresos − gastos` directo, cero riesgo de contaminación de totales, clon máximo de plantilla/sync.
- Alternativa A (reusar `expenses` con categoría `isExpense=false`): cero migraciones, pero el flag ya está semánticamente tomado por "Ahorro" → mezclaría ingresos con ahorro y rompe `SavingsReport`.
- Alternativa B (consolidar todo en `transactions` con `type: credit|debit`): la más limpia a largo plazo; refactor profundo (toca expenses, sync, reportes, widget Android, 601 tests). **Queda como fase futura opcional (F4)**, no ahora.

### D2 — Categorías con `kind`: **`expense | income | savings`** (recomendada)
- Migración aditiva con backfill: `is_expense=false` existente → `savings`. `is_expense` queda **legacy read-only** (nada lo escribe nuevo) hasta una limpieza posterior.
- Nuevas categorías de ingreso: `kind='income'`. Defaults sugeridos: Sueldo, Freelance, Ventas, Reembolsos, Otros ingresos.

### D3 — Navegación: **5 tabs — [Inicio, Movimientos, Metas, Reportes, Perfil]** (recomendada)
- **Movimientos** reemplaza al tab Gastos con un *segmented control* **Gastos | Ingresos** (una sola entrada, dos listas; las subrutas `/expenses/*` e `/incomes/*` siguen existiendo y funcionan por deep-link).
- **Metas** (Proyectos) como tab propio: es un lugar de consulta frecuente.
- Alternativa: tabs separados Gastos/Ingresos (6 tabs aprieta en compact) o Metas como sección de Reportes (menos discoverable).
- Impacto técnico: agregar branches nuevos al `StatefulShellRoute` y entradas a `kTabDestinations`; el branch "Movimientos" contiene las rutas de ambos features; deep-links intactos (`pendingDeepLinkProvider`).
- **Decisión abierta para el usuario** (A3) — si prefiere, tabs separados son soportados por el mismo diseño.

### D4 — Proyectos como entidad propia (no categorías)
- `Project` + `ProjectContribution` (ledger de movimientos con signo). Un proyecto es un contenedor de ahorro con ciclo de vida propio (activo/completado/archivado), no una categoría.

### D5 — Aportes: movimiento con signo + vínculo opcional a ingreso
- `amount > 0` = aporte; `amount < 0` = retiro. `income_id` opcional vincula el aporte al ingreso que lo fondeó (flujo: "asignar a meta" desde un ingreso).

### D6 — Meta: monto objetivo **opcional** + deadline **opcional**; ETA calculada
- Proyecto con `target_amount` = meta clásica. Sin monto = "fondo libre" (ej: fondo de emergencia sin techo). ETA = proyección por ritmo promedio de aportes (puro, testeable).

---

## 4. Modelo de datos (borrador de migraciones)

> Convención: clonar **exactamente** el formato de las tablas/policies existentes en `supabase/migrations/20260918203245_remote_schema.sql` (tipos, defaults, `last_modified_at`, triggers de update, y policies RLS de `expenses`). Los nombres de archivo de migración deben seguir el patrón timestamp existente.

### 4.1 `categories.kind`
```sql
ALTER TABLE categories
  ADD COLUMN kind text NOT NULL DEFAULT 'expense'
  CHECK (kind IN ('expense', 'income', 'savings'));

UPDATE categories SET kind = 'savings' WHERE is_expense = false;
-- is_expense queda legacy (D2); nada nuevo lo escribe.
```

### 4.2 `incomes` (espejo de `expenses`)
```sql
CREATE TABLE incomes (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  amount        numeric NOT NULL CHECK (amount > 0),
  date          timestamptz NOT NULL,
  description   text,
  household_id  bigint NOT NULL REFERENCES households(id),
  category_id   bigint NOT NULL REFERENCES categories(id),  -- categorías kind='income'
  user_uuid     uuid  REFERENCES profiles(id),
  client_id     uuid  UNIQUE,          -- idempotencia de sync
  created_at    timestamptz NOT NULL DEFAULT now(),
  last_modified_at timestamptz
);
CREATE INDEX incomes_household_date_idx ON incomes (household_id, date);
-- + ENABLE RLS + policies calcadas de expenses (SELECT/INSERT/UPDATE/DELETE con get_my_household_id())
```

### 4.3 `projects` + `project_contributions`
```sql
CREATE TABLE projects (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  household_id  bigint NOT NULL REFERENCES households(id),
  name          text NOT NULL,
  icon          text,
  color         text,
  target_amount numeric CHECK (target_amount > 0),   -- NULL = fondo libre (D6)
  deadline      date,                                 -- NULL = sin fecha
  status        text NOT NULL DEFAULT 'active' CHECK (status IN ('active','completed','archived')),
  description   text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  last_modified_at timestamptz
);

CREATE TABLE project_contributions (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  household_id  bigint NOT NULL REFERENCES households(id),
  project_id    bigint NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  amount        numeric NOT NULL CHECK (amount <> 0), -- + aporte / − retiro (D5)
  date          timestamptz NOT NULL,
  description   text,
  income_id     bigint REFERENCES incomes(id) ON DELETE SET NULL, -- vínculo opcional
  user_uuid     uuid REFERENCES profiles(id),
  client_id     uuid UNIQUE,
  created_at    timestamptz NOT NULL DEFAULT now(),
  last_modified_at timestamptz
);
CREATE INDEX contributions_project_date_idx ON project_contributions (project_id, date);
-- + RLS idem.
```

### 4.4 Categorías de ingreso por defecto
- Extender el seed del RPC `create_household` con las 5 categorías de ingreso sugeridas.
- Para hogares existentes: acción idempotente en la vista de Categorías ("Agregar categorías de ingreso sugeridas"). Sin inserts cross-household desde SQL.

---

## 5. Módulo Ingresos — `features/incomes/` (clon de la plantilla)

Estructura espejo exacta de `features/expenses/`:

```
lib/src/features/incomes/
  domain/entities/income.dart                 # Equatable + Income.pending() (clon)
  domain/models/income_model.dart             # fromJson/toJson
  domain/repositories/income_repository_base.dart   # Result<T, IncomeFailure>
  domain/income_totals.dart                   # sumIncomeBy(...) (espejo de expense_totals)
  data/repositories/income_repository_impl.dart     # Supabase, filtra household_id
  provider/income_repository_provider.dart
  provider/income_sync_providers.dart         # PendingIncomeStore + IncomeSyncService
  provider/income_by_id_provider.dart         # family (clon expense_by_id)
  provider/incomes_by_month_provider.dart     # family (clon expenses_by_month)
  presentation/controllers/income_controller.dart   # RequestGuard (clon)
  presentation/controllers/income_list_controller.dart
  presentation/views/income_list_view.dart
  presentation/views/income_form_view.dart
  presentation/views/income_detail_view.dart
  presentation/widgets/…                      # dumb widgets (clases, no _buildX)
  incomes.dart                                # barrel
```

- **Failure:** `IncomeFailure` (tipada, `implements Failure`) — nunca `Exception` genérica.
- **Sync:** `PendingIncomeStore` (SharedPreferences) + `IncomeSyncService` con el mismo contrato que `ExpenseSyncService` + retry al volver online. `client_id` en cada pending.
- **UI/espejo:** list (filtros por mes/categoría), form (monto/esquema de validators existentes, fecha, categoría de ingreso, descripción), detalle. Deep-links `/incomes`, `/incomes/new`, `/incomes/:id`, `/incomes/:id/edit` (helpers estáticos en `AppRoute`, clon exacto).
- **Neto:** `MonthlyReport` + `incomeTotal` y `net`; `HomeDerived` + `monthlyIncome` / `monthlyNet`; `_BalanceCard` pasa a balance dual (Ingresos vs Gastos) y la proyección de fin de mes usa el neto.
- **Reportes:** sección nueva "Ingresos" en `ReportView` (total + desglose por categoría de ingreso, mismos widgets de breakdown).
- **Tests (clon):** repo/controller/form/list/detail + sync service + `income_totals` unit. Regresión clave: los totales de gastos NO cambian (suite existente 100% verde).

---

## 6. Módulo Proyectos/Metas — `features/projects/`

### 6.1 Entidad y cálculos (puros, unit-testables)
- `Project` (equatable; clon de estilo) + `ProjectContribution`.
- `ProjectProgress` (calculado, no persistido): `total`, `progressPct` (null si sin meta), `monthlyAvgRate`, `etaDate` (por ritmo), `monthsLeft`, `isCompleted`, `sinceLastContribution`.
- Reglas: `total = Σ contributions`; si `total < 0` → mostrar deuda/aviso; `status='completed'` sugerido (no automático) cuando `total ≥ target_amount`.

### 6.2 Estructura
```
lib/src/features/projects/
  domain/entities/project.dart · project_contribution.dart · project_progress.dart
  domain/models/project_model.dart · project_contribution_model.dart
  domain/repositories/project_repository_base.dart        # ProjectFailure
  domain/utils/project_math.dart                          # ETA, ritmo, hitos (puro)
  data/repositories/project_repository_impl.dart
  provider/project_repository_provider.dart · project_sync_providers.dart
  provider/project_by_id_provider.dart · project_contributions_provider.dart
  presentation/controllers/project_controller.dart · contributions_controller.dart
  presentation/views/project_list_view.dart · project_detail_view.dart · project_form_view.dart
  presentation/widgets/…  # ProjectCard, ProgressBar, ContributionTile, EtaChip, ContributionSheet
  projects.dart
```

### 6.3 Vistas (outline UX)
- **Lista de metas:** cards con nombre, ícono/color, barra de progreso, monto/objetivo, % , ETA chip. Orden: activas (por cercanía de meta), luego completadas, archivadas plegadas.
- **Detalle:** resumen (total, meta, %, ETA, ritmo mensual), timeline/chart de aportes, botón "Aportar" (sheet con monto ± , fecha, nota, vínculo opcional a un ingreso), historial con editar/borrar aporte, menú completar/archivar/editar.
- **Form crear/editar meta:** nombre, ícono/color (reusar `color_picker_row`), meta opcional, deadline opcional, descripción.
- **A11y/adaptive:** reusar patrones auditados (Semantics, 48dp, breakpoints del shell, textScaler, cacheWidth).

### 6.4 Integraciones
- **Home:** card "Mis metas" (top 2-3 por progreso) + quick action "Aportar a meta".
- **Reportes:** sección "Metas" con progreso del mes (aportes del mes por proyecto).
- **Ingresos:** acción "Asignar a meta" en ingreso (crea contribution con `income_id`).
- **Savings:** F3 — la `SavingsSection` migra de la meta automática 3× a mostrar metas reales cuando existan (fallback al cálculo actual si no hay proyectos).

### 6.5 Mejoras propuestas para este tipo de módulo (más allá del pedido literal)
1. **Hitos celebratorios** 25/50/75/100% (feedback visual sutil, sin gamificación pesada).
2. **Chip "sin aporte este mes"** por meta activa (recordatorio pasivo, sin notificaciones en F1/F2).
3. **Sugerencia de aporte** en el detalle: "para llegar en tu deadline faltan X/mes" (derivado del target + deadline + ritmo).
4. **Aporte desde ingreso** (ya en 6.4) + **aporte rápido** desde home (2 taps).
5. **Comparación entre metas** (vista compacta de todas las barras).
6. **Archivado + historial** al completar (sin perder los aportes).
7. **Futuro (F4):** aportes recurrentes sugeridos, % automático del sueldo al registrarlo, outbox genérico `Outbox<T>` compartido entre expenses/incomes/contributions.

---

## 7. Fases de implementación

> Cada fase es un ciclo completo del pipeline (exploración → implementación → tests → auditoría). Criterio de aceptación común: `dart format` limpio · `flutter analyze` 0 · suite completa verde (crece con cada fase) · `verify-skills` PASS · sherlock APPROVED.

### F1 — Ingresos (fundacional)
1. Migración `categories.kind` + `incomes` + RLS + índices + seed defaults (4.1–4.4).
2. Feature `incomes` completo (plantilla, sync, rutas, tests).
3. Net en `MonthlyReport`/`HomeDerived` + sección Ingresos en ReportView + balance dual en Home.
4. UI de categorías con `kind` (crear/editar categoría de ingreso) + acción "categorías de ingreso sugeridas".
5. Nav: tab Movimientos con segmented (D3) — o tabs separados según decisión A3.
- **Aceptación:** registrar ingreso offline → sync online; neto correcto en home/reportes; 0 regresiones en totales de gastos.

### F2 — Proyectos/Metas MVP
1. Migraciones `projects` + `project_contributions` + RLS.
2. Feature `projects` (entidad, math puro, repo+sync de contribuciones, controllers, vistas de 6.3).
3. Home card + quick action; entrada desde ingreso ("asignar a meta").
4. Tests: math (ETA/ritmo/hitos), controllers, vistas (cards, sheet de aporte), sync.
- **Aceptación:** crear meta → aportar/retirar → progreso/ETA correctos tras refresh y offline; detalle con historial editable.

### F3 — Integraciones y pulido
1. `SavingsSection` → metas reales (fallback 3× si no hay metas).
2. Sección Metas en ReportView; comparación de metas; hitos; chips de recordatorio.
3. Deep-links completos (`/projects/:id` desde widget Android si aplica en el futuro).
- **Aceptación:** reportes integrados (neto + metas) sin duplicar cálculos; a11y/adaptive auditados.

### F4 — Futuro opcional (NO ahora)
- Recurrencia de ingresos (sueldo automático → sugerencia de aporte %).
- Unificación `transactions` (D1-B) — solo si el mantenimiento de espejos duele.
- Notificaciones/recordatorios locales; outbox genérico.

---

## 8. Riesgos y mitigaciones

| Riesgo | Mitigación |
|---|---|
| Migración en DB de uso real | Backup antes (Supabase dump); migraciones aditivas (nada destructivo); probar en rama/staging si existe |
| Contaminar totales de gastos | Tabla separada + regresión: suite de expenses intacta en F1 |
| Duplicación de boilerplate (espejo) | Aceptada a cambio de aislar riesgo; `Outbox<T>` genérico queda como F4 |
| 6 tabs si finalmente se separan Gastos/Ingresos | Decisión A3; segmented evita el crowding |
| Sync offline de nuevos tipos | Mismo patrón outbox probado; tests de sync service por feature |
| `SavingsSection` acoplada a la meta automática | F3 la desacopla con fallback; F1/F2 no la tocan |

## 9. Decisiones cerradas (2026-12-14)

| # | Asunto | Decisión | Detalle |
|---|--------|----------|---------|
| **A1** | Modelo de ingresos | ✅ C — Tabla `incomes` espejo | `incomes` clona la estructura de `expenses`. Semántica limpia, cero riesgo de contaminación de totales de gastos. |
| **A2** | Categorías con `kind` | ✅ `kind` {expense, income, savings} | `is_expense` queda legacy read-only (se retira con limpieza en F3). Backfill: `is_expense=false` → `kind='savings'`. |
| **A3** | Navegación (5 tabs) | ✅ [Inicio, Movimientos, Metas, Reportes, Perfil] | **F1:** entrega el tab "Movimientos" con segmented Gastos\|Ingresos; deep-links `/expenses/*` e `/incomes/*` intactos. **F2:** agrega tab "Metas" cuando exista la feature (sin tabs muertos). |
| **A4** | Vínculo ingreso↔aporte | ✅ `income_id ON DELETE SET NULL` | Columna opcional en `project_contributions`; se implementa en **F2**. |
| **A5** | Retiros en metas | ✅ Permitidos (`amount` con signo, CHECK `amount <> 0`) | Se implementa en **F2**. |
| **A6** | Moneda | ✅ ARS única | Sin multi-moneda. Confirmed YAGNI. |

### Ahorro (acuerdo explícito del usuario)

**End-state:** ahorro = aportes a **Metas** (otro tipo de movimiento), NO categoría.

**F3 — Migración Ahorro:**
1. Crear automáticamente un proyecto para cada categoría `kind='savings'` existente (nombre = nombre de la categoría).
2. Mover los movimientos de esas categorías a `project_contributions`.
3. Borrar los movimientos originales (dato preservado como aportes).
4. Borrar las categorías savings.
5. Quitar `'savings'` del CHECK de `categories.kind`.

**Protección pre-F3:** las categorías savings legacy no son convertibles por UI (protege los totales de ahorro actuales).

### Reglas de transición F1 (UI de categorías)

| Contexto | Dropdown de categorías |
|----------|----------------------|
| Formulario de **gastos** | `expense` + `savings` legacy (NUNCA `income`) |
| Formulario de **ingresos** | Solo `income` |
| Formulario de **nueva/editar categoría** | No ofrece más `savings` para nuevas; las existentes quedan read-only |

### Secuencia por fases

| Fase | Contenido |
|------|-----------|
| **F1** | Ingresos (`incomes`) + `kind` en categorías + nav "Movimientos" (segmented) |
| **F2** | Proyectos/metas + vínculo `income_id` + retiros + tab "Metas" |
| **F3** | Migración Ahorro (categorías → proyectos reales) + `SavingsSection` sobre metas + pulido final |

---

## 10. Decisiones abiertas (para el usuario)

*(Sin pendientes — todas las A1–A6 se resolvieron en esta sesión.)*

## 11. Apéndice — qué NO haremos (YAGNI)

Multi-moneda · inversiones/interés compuesto · conexiones bancarias · motor de recurrencia en F1/F2 · notificaciones push · gamificación pesada · migración total a `transactions` ahora · sincronización de categorías local-first.


