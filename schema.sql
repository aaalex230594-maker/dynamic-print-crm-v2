-- ============================================================
-- Dynamic Print CRM — структура базы данных Supabase
-- Снимок структуры актуален на 18.12.2026.
-- Включает этапы: общие настройки расчёта тиража (print_calc_settings),
-- цена листа у материала (materials.price_per_sheet) и базы автоматического
-- количества услуг (services.calc_basis, чистовые листы order_items.run_sheets).
-- Также включает снимок расчёта позиции order_items.calc_snapshot.
-- Для уже работающей базы новые объекты добавляются отдельными миграциями:
-- calc_settings.sql, material_prices.sql, service_calc_basis.sql, run_sheets.sql,
-- calc_snapshot.sql.
--
-- Только структура и одна служебная строка настроек по умолчанию (id = 1).
-- Пользовательских данных, пользователей и паролей Supabase Auth
-- в этот файл не входят: это отдельный слой Supabase Auth.
--
-- Как использовать (только для восстановления в новый пустой проект):
--   1) создать проект Supabase;
--   2) SQL Editor -> вставить этот файл -> Run;
--   3) залить данные из JSON-бэкапа через restore.html;
--   4) при необходимости создать сотрудников заново в Auth.
--
-- Требования: схема auth (Supabase Auth) и расширение pgcrypto.
-- На рабочей базе этот файл выполнять не нужно.
--
-- Примечание: функция public.log_changes() не используется: она ссылается
-- на отсутствующую таблицу history, и триггеров, вызывающих её, нет.
-- Функции сохранены как есть, чтобы схема совпадала с рабочей.
--
-- Включена защита: управление сотрудниками — только admin/boss; доступ
-- к данным для вошедших — только при наличии записи в public.staff.
-- Анонимный доступ к таблицам отключён; вход и трекинг — через RPC.
-- Роли: production — статусы/печать/склад; manager+ — заказы, клиенты,
-- услуги и шаблоны; журнал заказов читают только admin/boss.
-- ============================================================

begin;

-- Расширение нужно для crypt()/gen_salt() в create_employee().
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- ============================================================
-- Таблицы
-- ============================================================

create table public."clients" (
  "id" uuid default gen_random_uuid() not null,
  "name" text not null,
  "phone" text,
  "email" text,
  "note" text,
  "created_at" timestamp with time zone default now(),
  "legacy_id" text,
  "manager_id" uuid
);

create table public."counter_readings" (
  "id" uuid default gen_random_uuid() not null,
  "read_at" date default CURRENT_DATE not null,
  "total" numeric not null,
  "color" numeric default 0 not null,
  "bw" numeric default 0 not null,
  "note" text,
  "author_name" text not null,
  "created_at" timestamp with time zone default now() not null
);

create table public."journal_logs" (
  "id" uuid default gen_random_uuid() not null,
  "created_at" timestamp with time zone default timezone('utc'::text, now()),
  "log_text" text,
  "author_name" text
);

create table public."logs" (
  "id" uuid default gen_random_uuid() not null,
  "date" timestamp with time zone default now(),
  "staff" text,
  "material_name" text,
  "delta" numeric,
  "note" text,
  "order_id" uuid,
  "item_id" uuid,
  "legacy_id" text
);

create table public."materials" (
  "id" uuid default gen_random_uuid() not null,
  "name" text not null,
  "qty" numeric default 0 not null,
  "min_qty" numeric default 0 not null,
  "category" text default 'Бумага и картон'::text not null,
  "created_at" timestamp with time zone default now(),
  "legacy_id" text,
  "unit" text default 'лист'::text,
  "grammage" text,
  "price_per_sheet" numeric
);

create table public."order_items" (
  "id" uuid default gen_random_uuid() not null,
  "order_id" uuid not null,
  "seq" integer default 1 not null,
  "item_name" text not null,
  "format" text,
  "color" text,
  "material_id" uuid,
  "material_manual" text,
  "qty" integer default 0 not null,
  "price" numeric default 0 not null,
  "sum" numeric generated always as (((qty)::numeric * price)) stored,
  "spent_sheets" integer default 0 not null,
  "run_sheets" integer,
  "calc_snapshot" jsonb,
  "paper_deducted" boolean default false not null,
  "item_type" text default 'own'::text not null,
  "status" text default 'new'::text not null,
  "prev_status" text,
  "comment" text,
  "created_at" timestamp with time zone default now(),
  "legacy_id" text,
  "paper_qty" numeric default 0,
  "is_delivered" boolean default false,
  "price_override" numeric,
  "printer_name" text,
  "services" jsonb default '[]'::jsonb
);

create table public."order_templates" (
  "id" uuid default gen_random_uuid() not null,
  "name" text not null,
  "payload" jsonb not null,
  "created_at" timestamp with time zone default now()
);

create table public."orders" (
  "id" uuid default gen_random_uuid() not null,
  "number" text not null,
  "client_id" uuid,
  "manager" text not null,
  "created_at" timestamp with time zone default now(),
  "due_date" date,
  "status" text default 'new'::text not null,
  "is_paid" boolean default false not null,
  "comment" text,
  "order_type" text default 'own'::text not null,
  "due_time" time without time zone,
  "legacy_id" text,
  "prev_status" text,
  "services" jsonb default '[]'::jsonb
);

-- Общие настройки расчёта тиража (этап 18.12.2026).
-- paper_price оставлена для совместимости и с версии v40 не используется:
-- цена листа бумаги хранится в materials.price_per_sheet.
create table public."print_calc_settings" (
  "id" integer default 1 not null,
  "sheet" text default '320x450'::text not null,
  "gap" numeric default 2 not null,
  "setup" numeric default 3 not null,
  "paper_price" numeric default 0 not null,
  "click_price" numeric default 0 not null,
  "markup" numeric default 40 not null,
  "updated_at" timestamp with time zone default now() not null,
  "updated_by" text
);

create table public."services" (
  "id" uuid default gen_random_uuid() not null,
  "name" text not null,
  "price" numeric default 0,
  "unit" text default 'шт'::text,
  "created_at" timestamp with time zone default timezone('utc'::text, now()) not null,
  "calc_basis" text default 'manual'::text not null
);

create table public."staff" (
  "id" uuid default gen_random_uuid() not null,
  "name" text not null,
  "role" text not null,
  "email" text,
  "auth_user_id" uuid,
  "created_at" timestamp with time zone default now(),
  "legacy_id" text,
  "is_printer" boolean default false
);

create table public."stock_logs" (
  "id" uuid default gen_random_uuid() not null,
  "material_id" uuid,
  "material_name" text,
  "order_id" uuid,
  "order_number" text,
  "qty" numeric,
  "created_at" timestamp with time zone default timezone('utc'::text, now()),
  "author_name" text,
  "unit" text default 'лист'::text
);

-- ============================================================
-- Ключи, связи, проверки
-- ============================================================

alter table public."clients" add constraint "clients_legacy_id_key" UNIQUE (legacy_id);
alter table public."clients" add constraint "clients_pkey" PRIMARY KEY (id);
alter table public."counter_readings" add constraint "counter_readings_nonnegative" CHECK (((total >= (0)::numeric) AND (color >= (0)::numeric) AND (bw >= (0)::numeric)));
alter table public."counter_readings" add constraint "counter_readings_pkey" PRIMARY KEY (id);
alter table public."journal_logs" add constraint "journal_logs_pkey" PRIMARY KEY (id);
alter table public."logs" add constraint "logs_legacy_id_key" UNIQUE (legacy_id);
alter table public."logs" add constraint "logs_pkey" PRIMARY KEY (id);
alter table public."materials" add constraint "materials_legacy_id_key" UNIQUE (legacy_id);
alter table public."materials" add constraint "materials_pkey" PRIMARY KEY (id);
alter table public."materials" add constraint "materials_price_per_sheet_check" CHECK (((price_per_sheet IS NULL) OR (price_per_sheet >= (0)::numeric)));
alter table public."order_items" add constraint "order_items_legacy_id_key" UNIQUE (legacy_id);
alter table public."order_items" add constraint "order_items_pkey" PRIMARY KEY (id);
alter table public."order_items" add constraint "order_items_run_sheets_check" CHECK (((run_sheets IS NULL) OR (run_sheets >= 0)));
alter table public."order_templates" add constraint "order_templates_pkey" PRIMARY KEY (id);
alter table public."orders" add constraint "orders_legacy_id_key" UNIQUE (legacy_id);
alter table public."orders" add constraint "orders_pkey" PRIMARY KEY (id);
alter table public."print_calc_settings" add constraint "print_calc_settings_click_nonnegative" CHECK ((click_price >= (0)::numeric));
alter table public."print_calc_settings" add constraint "print_calc_settings_gap_nonnegative" CHECK ((gap >= 0));
alter table public."print_calc_settings" add constraint "print_calc_settings_markup_nonnegative" CHECK ((markup >= (0)::numeric));
alter table public."print_calc_settings" add constraint "print_calc_settings_paper_nonnegative" CHECK ((paper_price >= (0)::numeric));
alter table public."print_calc_settings" add constraint "print_calc_settings_pkey" PRIMARY KEY (id);
alter table public."print_calc_settings" add constraint "print_calc_settings_setup_nonnegative" CHECK ((setup >= (0)::numeric));
alter table public."print_calc_settings" add constraint "print_calc_settings_singleton" CHECK ((id = 1));
alter table public."services" add constraint "services_pkey" PRIMARY KEY (id);
alter table public."services" add constraint "services_calc_basis_check" CHECK ((calc_basis = ANY (ARRAY['manual'::text, 'per_item'::text, 'per_sheet'::text, 'per_click'::text])));
alter table public."staff" add constraint "staff_email_key" UNIQUE (email);
alter table public."staff" add constraint "staff_legacy_id_key" UNIQUE (legacy_id);
alter table public."staff" add constraint "staff_name_key" UNIQUE (name);
alter table public."staff" add constraint "staff_pkey" PRIMARY KEY (id);
alter table public."stock_logs" add constraint "stock_logs_pkey" PRIMARY KEY (id);

alter table public."clients" add constraint "clients_manager_id_fkey" FOREIGN KEY (manager_id) REFERENCES staff(id) ON DELETE SET NULL;
alter table public."logs" add constraint "logs_item_id_fkey" FOREIGN KEY (item_id) REFERENCES order_items(id) ON DELETE SET NULL;
alter table public."logs" add constraint "logs_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE SET NULL;
alter table public."order_items" add constraint "order_items_material_id_fkey" FOREIGN KEY (material_id) REFERENCES materials(id) ON DELETE SET NULL;
alter table public."order_items" add constraint "order_items_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE;
alter table public."orders" add constraint "orders_client_id_fkey" FOREIGN KEY (client_id) REFERENCES clients(id) ON DELETE SET NULL;
alter table public."staff" add constraint "staff_auth_user_id_fkey" FOREIGN KEY (auth_user_id) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."stock_logs" add constraint "stock_logs_material_id_fkey" FOREIGN KEY (material_id) REFERENCES materials(id);
alter table public."stock_logs" add constraint "stock_logs_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE SET NULL;

-- ============================================================
-- Индексы, не создаваемые ограничениями
-- ============================================================

CREATE INDEX idx_logs_date ON public.logs USING btree (date DESC);
CREATE INDEX idx_counter_readings_read_at ON public.counter_readings USING btree (read_at, created_at);
CREATE INDEX idx_items_order ON public.order_items USING btree (order_id);
CREATE INDEX idx_items_status ON public.order_items USING btree (status);
CREATE INDEX idx_orders_client ON public.orders USING btree (client_id);
CREATE INDEX idx_orders_due_date ON public.orders USING btree (due_date);
CREATE INDEX idx_orders_manager ON public.orders USING btree (manager);
CREATE INDEX idx_orders_status ON public.orders USING btree (status);
CREATE INDEX idx_orders_type ON public.orders USING btree (order_type);

-- ============================================================
-- Права на таблицы
-- ============================================================

grant usage on schema public to anon, authenticated, service_role;

grant delete, insert, references, select, trigger, truncate, update on table public."clients" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."clients" to "service_role";
revoke all privileges on table public."counter_readings" from anon, public, authenticated;
grant delete, insert, select on table public."counter_readings" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."counter_readings" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."journal_logs" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."journal_logs" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."logs" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."logs" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."materials" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."materials" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."order_items" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."order_items" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."order_templates" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."order_templates" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."orders" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."orders" to "service_role";
revoke all on table public."print_calc_settings" from public, anon;
grant select, insert, update on table public."print_calc_settings" to "authenticated";
grant all on table public."print_calc_settings" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."services" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."services" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."staff" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."staff" to "service_role";
grant delete, insert, references, select, trigger, truncate, update on table public."stock_logs" to "authenticated";
grant delete, insert, references, select, trigger, truncate, update on table public."stock_logs" to "service_role";

-- ============================================================
-- Функции
-- ============================================================

CREATE OR REPLACE FUNCTION public.create_employee(p_email text, p_password text, p_name text, p_role text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  new_user_id uuid;
begin
  if coalesce(public.current_staff_role(), '') not in ('admin', 'boss') then
    raise exception 'Недостаточно прав: создавать сотрудников могут только администратор и руководитель'
      using errcode = '42501';
  end if;

  -- Проверяем, не занят ли email
  if exists (select 1 from auth.users where email = p_email) then
    raise exception 'Пользователь с таким email уже существует';
  end if;

  -- Создаем пользователя в auth.users
  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at, confirmation_token, email_change, email_change_token_new, recovery_token
  ) values (
    '00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated', 'authenticated', p_email,
    crypt(p_password, gen_salt('bf')), now(), '{"provider":"email","providers":["email"]}',
    jsonb_build_object('name', p_name, 'role', p_role),
    now(), now(), '', '', '', ''
  ) returning id into new_user_id;

  -- Создаем запись в auth.identities (нужна для входа)
  insert into auth.identities (
    id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at
  ) values (
    gen_random_uuid(), new_user_id, new_user_id::text, 'email',
    jsonb_build_object('sub', new_user_id::text, 'email', p_email), now(), now(), now()
  );

  -- Создаем запись в public.staff; id совпадает с auth id,
  -- чтобы current_staff_role() находил сотрудника по auth.uid().
  insert into public.staff (id, email, name, role)
  values (new_user_id, p_email, p_name, p_role);

  return new_user_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.current_staff_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select s.role
  from public.staff s
  left join auth.users u on u.id = auth.uid()
  where s.id = auth.uid()
     or s.auth_user_id = auth.uid()
     or (u.email is not null and s.email is not null and lower(s.email) = lower(u.email))
  order by
    (u.email is not null and s.email is not null and lower(s.email) = lower(u.email)) desc,
    (s.id = auth.uid()) desc,
    (s.auth_user_id = auth.uid()) desc
  limit 1;
$function$;

CREATE OR REPLACE FUNCTION public.deduct_paper_on_print()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    -- Статус in_work (В печати), колонка spent_sheets
    IF (NEW.status = 'in_work' AND NEW.paper_deducted = false) THEN
        IF NEW.material_id IS NOT NULL THEN
            UPDATE public.materials
            SET qty = qty - NEW.spent_sheets
            WHERE id = NEW.material_id;
            
            INSERT INTO public.logs (order_id, material_name, delta, note, date)
            SELECT NEW.order_id, m.name, -NEW.spent_sheets, 'Автосписание в печать', NOW()
            FROM public.materials m WHERE m.id = NEW.material_id;
        END IF;
        NEW.paper_deducted = true;
    END IF;
    RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.delete_employee(p_user_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_auth_id uuid;
  v_email text;
begin
  if coalesce(public.current_staff_role(), '') not in ('admin', 'boss') then
    raise exception 'Недостаточно прав: удалять сотрудников могут только администратор и руководитель'
      using errcode = '42501';
  end if;

  select s.auth_user_id, s.email into v_auth_id, v_email
  from public.staff s
  where s.id = p_user_id;

  if not found then
    raise exception 'Сотрудник не найден';
  end if;

  if v_auth_id is null then
    select u.id into v_auth_id
    from auth.users u
    where lower(u.email) = lower(v_email)
    limit 1;
  end if;

  if v_auth_id is not null then
    delete from auth.users where id = v_auth_id;
  end if;

  delete from public.staff where id = p_user_id;
end;
$function$;

-- v53: безопасное переименование сотрудника администратором или руководителем.
-- Имя в staff — это также текущее имя менеджера в orders.manager, поэтому
-- меняем оба значения одной транзакцией. Исторические подписи в журналах,
-- движениях склада и показаниях счётчиков не переписываем: это архив.
CREATE OR REPLACE FUNCTION public.rename_employee(p_staff_id uuid, p_new_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text;
  v_actor text;
  v_staff public.staff%rowtype;
  v_new_name text;
  v_orders_updated integer := 0;
begin
  v_role := public.current_staff_role();
  if v_role is null or v_role not in ('admin', 'boss') then
    raise exception 'Недостаточно прав: изменять имена сотрудников могут только администратор и руководитель'
      using errcode = '42501';
  end if;
  if p_staff_id is null then
    raise exception 'Сотрудник не найден' using errcode = 'P0002';
  end if;

  v_new_name := regexp_replace(btrim(coalesce(p_new_name, '')), '\s+', ' ', 'g');
  if v_new_name = '' then
    raise exception 'Введите имя сотрудника' using errcode = '22023';
  end if;
  if char_length(v_new_name) > 80 then
    raise exception 'Имя сотрудника слишком длинное (максимум 80 символов)' using errcode = '22023';
  end if;

  select * into v_staff
  from public.staff
  where id = p_staff_id
  for update;
  if not found then
    raise exception 'Сотрудник не найден' using errcode = 'P0002';
  end if;
  if v_new_name = v_staff.name then
    return jsonb_build_object(
      'id', v_staff.id,
      'old_name', v_staff.name,
      'new_name', v_new_name,
      'orders_updated', 0,
      'changed', false
    );
  end if;
  if exists (
    select 1 from public.staff s
    where s.id <> p_staff_id and lower(btrim(s.name)) = lower(v_new_name)
  ) then
    raise exception 'Сотрудник с именем "%" уже существует', v_new_name using errcode = '23505';
  end if;

  select s.name into v_actor
  from public.staff s
  left join auth.users u on u.id = auth.uid()
  where s.id = auth.uid()
     or s.auth_user_id = auth.uid()
     or (u.email is not null and s.email is not null and lower(s.email) = lower(u.email))
  order by
    (u.email is not null and s.email is not null and lower(s.email) = lower(u.email)) desc,
    (s.id = auth.uid()) desc,
    (s.auth_user_id = auth.uid()) desc
  limit 1;
  v_actor := coalesce(nullif(btrim(v_actor), ''), v_role, 'Система');

  update public.orders
  set manager = v_new_name
  where manager = v_staff.name;
  get diagnostics v_orders_updated = row_count;

  update public.staff
  set name = v_new_name
  where id = p_staff_id;

  insert into public.journal_logs (log_text, author_name)
  values (
    'Изменено имя сотрудника: "' || v_staff.name || '" → "' || v_new_name || '"' ||
      case when v_orders_updated > 0 then ' (заказов обновлено: ' || v_orders_updated || ')' else '' end,
    v_actor
  );

  return jsonb_build_object(
    'id', v_staff.id,
    'old_name', v_staff.name,
    'new_name', v_new_name,
    'orders_updated', v_orders_updated,
    'changed', true
  );
exception
  when unique_violation then
    raise exception 'Сотрудник с именем "%" уже существует', v_new_name using errcode = '23505';
end;
$function$;

-- v55: атомарное удаление клиента администратором или руководителем.
-- Заказы удалённого клиента сохраняются: FK orders.client_id ON DELETE SET NULL
-- отвязывает их, затем в журнал одной транзакцией пишется запись об удалении.
CREATE OR REPLACE FUNCTION public.delete_client_atomic(p_client_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text;
  v_actor text;
  v_client public.clients%rowtype;
  v_orders_unlinked integer := 0;
begin
  v_role := public.current_staff_role();
  if v_role is null or v_role not in ('admin', 'boss') then
    raise exception 'Недостаточно прав: удалять клиентов могут только администратор и руководитель'
      using errcode = '42501';
  end if;
  if p_client_id is null then
    raise exception 'Клиент не найден' using errcode = 'P0002';
  end if;

  select * into v_client
  from public.clients
  where id = p_client_id
  for update;
  if not found then
    raise exception 'Клиент не найден' using errcode = 'P0002';
  end if;

  select s.name into v_actor
  from public.staff s
  left join auth.users u on u.id = auth.uid()
  where s.id = auth.uid()
     or s.auth_user_id = auth.uid()
     or (u.email is not null and s.email is not null and lower(s.email) = lower(u.email))
  order by
    (u.email is not null and s.email is not null and lower(s.email) = lower(u.email)) desc,
    (s.id = auth.uid()) desc,
    (s.auth_user_id = auth.uid()) desc
  limit 1;
  v_actor := coalesce(nullif(btrim(v_actor), ''), v_role, 'Система');

  select count(*) into v_orders_unlinked
  from public.orders
  where client_id = p_client_id;

  delete from public.clients where id = p_client_id;

  insert into public.journal_logs (log_text, author_name)
  values (
    'Удалён клиент: "' || v_client.name || '"' ||
      case when v_orders_unlinked > 0 then ' (отвязано заказов: ' || v_orders_unlinked || ')' else '' end,
    v_actor
  );

  return jsonb_build_object(
    'id', v_client.id,
    'name', v_client.name,
    'orders_unlinked', v_orders_unlinked
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_order_tracking(p_number text)
 RETURNS TABLE(status text, due_date date, due_time time without time zone, manager text, client_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select o.status, o.due_date, o.due_time, o.manager, c.name
  from public.orders o
  left join public.clients c on c.id = o.client_id
  where o.number = p_number
  limit 1;
$function$;

CREATE OR REPLACE FUNCTION public.get_staff_directory()
 RETURNS TABLE(name text, email text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select s.name, s.email
  from public.staff s
  order by s.name;
$function$;

CREATE OR REPLACE FUNCTION public.guard_production_order_item_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if public.current_staff_role() = 'production' then
    if new.id is distinct from old.id
       or new.order_id is distinct from old.order_id
       or new.seq is distinct from old.seq
       or new.item_name is distinct from old.item_name
       or new.format is distinct from old.format
       or new.color is distinct from old.color
       or new.material_id is distinct from old.material_id
       or new.material_manual is distinct from old.material_manual
       or new.qty is distinct from old.qty
       or new.price is distinct from old.price
       or new.item_type is distinct from old.item_type
       or new.comment is distinct from old.comment
       or new.created_at is distinct from old.created_at
       or new.legacy_id is distinct from old.legacy_id
       or new.paper_qty is distinct from old.paper_qty
       or new.price_override is distinct from old.price_override
       or new.services is distinct from old.services then
      raise exception 'Сотрудник производства не может менять реквизиты позиции (название, тираж, цену, материалы и т.п.)'
        using errcode = '42501';
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_production_order_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if public.current_staff_role() = 'production' then
    if new.id is distinct from old.id
       or new.number is distinct from old.number
       or new.client_id is distinct from old.client_id
       or new.manager is distinct from old.manager
       or new.created_at is distinct from old.created_at
       or new.due_date is distinct from old.due_date
       or new.is_paid is distinct from old.is_paid
       or new.comment is distinct from old.comment
       or new.order_type is distinct from old.order_type
       or new.due_time is distinct from old.due_time
       or new.legacy_id is distinct from old.legacy_id
       or new.services is distinct from old.services then
      raise exception 'Сотрудник производства может менять только статус заказа'
        using errcode = '42501';
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.log_changes()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
declare
  v_user_id uuid;
begin
  v_user_id := auth.uid();
  if (TG_OP = 'UPDATE') then
    insert into history(table_name, record_id, action, old_data, new_data, changed_by)
    values (TG_TABLE_NAME, NEW.id, 'UPDATE', to_jsonb(OLD), to_jsonb(NEW), v_user_id);
    return NEW;
  elsif (TG_OP = 'INSERT') then
    insert into history(table_name, record_id, action, old_data, new_data, changed_by)
    values (TG_TABLE_NAME, NEW.id, 'INSERT', null, to_jsonb(NEW), v_user_id);
    return NEW;
  elsif (TG_OP = 'DELETE') then
    insert into history(table_name, record_id, action, old_data, new_data, changed_by)
    values (TG_TABLE_NAME, OLD.id, 'DELETE', to_jsonb(OLD), null, v_user_id);
    return OLD;
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.recalc_order_status(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare
  v_total int;
  v_issued int;
  v_ready int;
  v_stop int;
  v_post int;
  v_work int;
  v_queue int;
  v_new_status text;
begin
  select
    count(*),
    count(*) filter (where status = 'issued'),
    count(*) filter (where status in ('ready','issued')),
    count(*) filter (where status = 'stop'),
    count(*) filter (where status = 'post'),
    count(*) filter (where status = 'in_work'),
    count(*) filter (where status in ('in_queue','in_work','post','ready','issued'))
  into v_total, v_issued, v_ready, v_stop, v_post, v_work, v_queue
  from order_items where order_id = p_order_id;

  if v_total = 0 then v_new_status := 'new';
  elsif v_issued = v_total then v_new_status := 'issued';
  elsif v_ready = v_total then v_new_status := 'ready';
  elsif v_stop > 0 then v_new_status := 'stop';
  elsif v_post > 0 then v_new_status := 'post';
  elsif v_work > 0 then v_new_status := 'in_work';
  elsif v_queue > 0 then v_new_status := 'in_queue';
  else v_new_status := 'new';
  end if;

  update orders set status = v_new_status where id = p_order_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.recalc_order_type(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare
  v_total int;
  v_own int;
  v_sub int;
  v_new_type text;
begin
  select
    count(*),
    count(*) filter (where item_type = 'own'),
    count(*) filter (where item_type = 'sub')
  into v_total, v_own, v_sub
  from order_items where order_id = p_order_id;

  if v_total = 0 then v_new_type := 'own';
  elsif v_own = v_total then v_new_type := 'own';
  elsif v_sub = v_total then v_new_type := 'sub';
  else v_new_type := 'mixed';
  end if;

  update orders set order_type = v_new_type where id = p_order_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.trg_recalc_order_status()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if (TG_OP = 'DELETE') then
    perform recalc_order_status(OLD.order_id);
    return OLD;
  else
    perform recalc_order_status(NEW.order_id);
    return NEW;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.trg_recalc_order_type()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if (TG_OP = 'DELETE') then
    perform recalc_order_type(OLD.order_id);
    return OLD;
  else
    perform recalc_order_type(NEW.order_id);
    return NEW;
  end if;
end;
$function$;

-- ============================================================
-- Права на функции
-- ============================================================

revoke execute on function public.create_employee(text,text,text,text) from public, "anon";
grant execute on function public.create_employee(text,text,text,text) to "authenticated", "service_role";
revoke execute on function public.current_staff_role() from public, "anon";
grant execute on function public.current_staff_role() to "authenticated", "service_role";
grant execute on function public.deduct_paper_on_print() to public, "anon", "authenticated", "service_role";
revoke execute on function public.delete_employee(uuid) from public, "anon";
grant execute on function public.delete_employee(uuid) to "authenticated", "service_role";
revoke execute on function public.rename_employee(uuid,text) from public, "anon";
grant execute on function public.rename_employee(uuid,text) to "authenticated", "service_role";
revoke execute on function public.delete_client_atomic(uuid) from public, "anon";
grant execute on function public.delete_client_atomic(uuid) to "authenticated", "service_role";
revoke execute on function public.get_order_tracking(text) from public;
grant execute on function public.get_order_tracking(text) to "anon", "authenticated", "service_role";
revoke execute on function public.get_staff_directory() from public;
grant execute on function public.get_staff_directory() to "anon", "authenticated", "service_role";
grant execute on function public.guard_production_order_item_update() to public;
grant execute on function public.guard_production_order_update() to public;
grant execute on function public.log_changes() to public, "anon", "authenticated", "service_role";
grant execute on function public.recalc_order_status(uuid) to public, "anon", "authenticated", "service_role";
grant execute on function public.recalc_order_type(uuid) to public, "anon", "authenticated", "service_role";
grant execute on function public.trg_recalc_order_status() to public, "anon", "authenticated", "service_role";
grant execute on function public.trg_recalc_order_type() to public, "anon", "authenticated", "service_role";

-- ============================================================
-- Row Level Security и политики
-- ============================================================

alter table public."clients" enable row level security;
alter table public."counter_readings" enable row level security;
alter table public."journal_logs" enable row level security;
alter table public."logs" enable row level security;
alter table public."materials" enable row level security;
alter table public."order_items" enable row level security;
alter table public."order_templates" enable row level security;
alter table public."orders" enable row level security;
alter table public."print_calc_settings" enable row level security;
alter table public."services" enable row level security;
alter table public."staff" enable row level security;
alter table public."stock_logs" enable row level security;

create policy "clients delete bosses" on public."clients" as permissive for delete to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text])));
create policy "clients insert manager+" on public."clients" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "clients update manager+" on public."clients" as permissive for update to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "read clients" on public."clients" as permissive for select to public using ((auth.uid() IS NOT NULL));
create policy "staff only" on public."clients" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "counter_readings delete bosses" on public."counter_readings" as permissive for delete to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text])));
create policy "counter_readings insert staff" on public."counter_readings" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "counter_readings select staff" on public."counter_readings" as permissive for select to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "staff only" on public."counter_readings" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "Allow insert for authenticated" on public."journal_logs" as permissive for insert to "authenticated" with check (true);
create policy "journal_logs select bosses" on public."journal_logs" as permissive for select to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text])));
create policy "staff only" on public."journal_logs" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "delete logs admin" on public."logs" as permissive for delete to public using ((EXISTS ( SELECT 1
   FROM staff
  WHERE ((staff.auth_user_id = auth.uid()) AND (staff.role = 'admin'::text)))));
create policy "read logs" on public."logs" as permissive for select to public using ((auth.uid() IS NOT NULL));
create policy "staff only" on public."logs" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "materials delete bosses" on public."materials" as permissive for delete to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text])));
create policy "materials insert staff" on public."materials" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "materials update staff" on public."materials" as permissive for update to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "read materials" on public."materials" as permissive for select to public using ((auth.uid() IS NOT NULL));
create policy "staff only" on public."materials" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "order_items delete manager+" on public."order_items" as permissive for delete to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "order_items insert manager+" on public."order_items" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "order_items update staff" on public."order_items" as permissive for update to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "read order_items" on public."order_items" as permissive for select to public using ((auth.uid() IS NOT NULL));
create policy "staff only" on public."order_items" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "staff only" on public."order_templates" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "templates delete manager+" on public."order_templates" as permissive for delete to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "templates insert manager+" on public."order_templates" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "templates select staff" on public."order_templates" as permissive for select to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "templates update manager+" on public."order_templates" as permissive for update to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "orders delete manager+" on public."orders" as permissive for delete to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "orders insert manager+" on public."orders" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "orders update staff" on public."orders" as permissive for update to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "read orders" on public."orders" as permissive for select to public using ((auth.uid() IS NOT NULL));
create policy "staff only" on public."orders" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "print_calc_settings insert bosses" on public."print_calc_settings" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text])));
create policy "print_calc_settings select staff" on public."print_calc_settings" as permissive for select to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "print_calc_settings update bosses" on public."print_calc_settings" as permissive for update to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text])));
create policy "services delete manager+" on public."services" as permissive for delete to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "services insert manager+" on public."services" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "services select staff" on public."services" as permissive for select to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text, 'production'::text])));
create policy "services update manager+" on public."services" as permissive for update to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text, 'manager'::text])));
create policy "staff only" on public."services" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "delete staff admin" on public."staff" as permissive for delete to public using ((EXISTS ( SELECT 1
   FROM staff staff_1
  WHERE ((staff_1.auth_user_id = auth.uid()) AND (staff_1.role = 'admin'::text)))));
create policy "staff insert bosses" on public."staff" as permissive for insert to "authenticated" with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text])));
create policy "staff only" on public."staff" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));
create policy "staff select authenticated" on public."staff" as permissive for select to "authenticated" using ((current_staff_role() IS NOT NULL));
create policy "staff update bosses" on public."staff" as permissive for update to "authenticated" using ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'boss'::text])));
create policy "Allow insert for authenticated users" on public."stock_logs" as permissive for insert to "authenticated" with check (true);
create policy "Allow select for authenticated users" on public."stock_logs" as permissive for select to "authenticated" using (true);
create policy "staff only" on public."stock_logs" as restrictive for all to "authenticated" using ((current_staff_role() IS NOT NULL)) with check ((current_staff_role() IS NOT NULL));

-- ============================================================
-- Триггеры
-- ============================================================

CREATE TRIGGER trg_guard_production_order_item_update BEFORE UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION guard_production_order_item_update();
CREATE TRIGGER trg_guard_production_order_update BEFORE UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION guard_production_order_update();

-- Служебная строка общих настроек расчёта тиража (значения по умолчанию).
insert into public."print_calc_settings" ("id") values (1) on conflict ("id") do nothing;

commit;

-- ============================================================
-- v48: упрощение публичного трекинга + роль бухгалтера
-- ============================================================

-- v48: упрощение публичного трекинга + роль бухгалтера
-- Идемпотентно: можно применять повторно. Схема данных/таблицы не меняются.

-- 1. Публичный трекинг показывает клиенту только три этапа:
--    В работе / Готов / Отдан. Внутренние статусы (new, in_work, post,
--    stop, а также смешанные заказы) нормализуются в 'in_queue'.
CREATE OR REPLACE FUNCTION public.get_order_tracking(p_number text)
 RETURNS TABLE(status text, due_date date, due_time time without time zone, manager text, client_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select
    case
      when o.status = 'issued' then 'issued'
      when o.status = 'ready' then 'ready'
      else 'in_queue'
    end as status,
    o.due_date,
    o.due_time,
    o.manager,
    c.name
  from public.orders o
  left join public.clients c on c.id = o.client_id
  where o.number = p_number
  limit 1;
$function$;

revoke execute on function public.get_order_tracking(text) from public;
grant execute on function public.get_order_tracking(text) to "anon", "authenticated", "service_role";

-- 2. Бухгалтеру нужно только чтение для загрузки интерфейса.
--    Записи/изменения в этих таблицах ему не разрешаются.
drop policy if exists "accountant read order_templates" on public.order_templates;
create policy "accountant read order_templates" on public.order_templates
  as permissive for select to "authenticated"
  using (public.current_staff_role() = 'accountant');

drop policy if exists "accountant read services" on public.services;
create policy "accountant read services" on public.services
  as permissive for select to "authenticated"
  using (public.current_staff_role() = 'accountant');

drop policy if exists "accountant read print_calc_settings" on public.print_calc_settings;
create policy "accountant read print_calc_settings" on public.print_calc_settings
  as permissive for select to "authenticated"
  using (public.current_staff_role() = 'accountant');

drop policy if exists "accountant read counter_readings" on public.counter_readings;
create policy "accountant read counter_readings" on public.counter_readings
  as permissive for select to "authenticated"
  using (public.current_staff_role() = 'accountant');

-- 3. Безопасная отметка оплаты. Меняет ТОЛЬКО orders.is_paid и пишет запись
--    в журнал. Не даёт бухгалтеру менять цены/состав/статусы и т.п.
CREATE OR REPLACE FUNCTION public.set_order_paid(p_order_id uuid, p_is_paid boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text;
  v_order public.orders%rowtype;
  v_author text;
begin
  v_role := public.current_staff_role();
  if v_role is null or v_role not in ('admin', 'boss', 'manager', 'accountant') then
    raise exception 'Недостаточно прав для изменения статуса оплаты'
      using errcode = '42501';
  end if;

  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Заказ не найден' using errcode = 'P0002';
  end if;

  if v_order.is_paid is not distinct from p_is_paid then
    return;
  end if;

  update public.orders
  set is_paid = p_is_paid
  where id = p_order_id;

  select s.name into v_author
  from public.staff s
  where s.id = auth.uid()
     or s.auth_user_id = auth.uid()
     or (auth.jwt() ->> 'email' is not null
         and s.email is not null
         and lower(s.email) = lower(auth.jwt() ->> 'email'))
  order by
    (auth.jwt() ->> 'email' is not null and s.email is not null
      and lower(s.email) = lower(auth.jwt() ->> 'email')) desc,
    (s.id = auth.uid()) desc,
    (s.auth_user_id = auth.uid()) desc
  limit 1;

  insert into public.journal_logs(log_text, author_name)
  values (
    'Заказ №' || v_order.number || ' отмечен как ' ||
      case when p_is_paid then 'ОПЛАЧЕН' else 'НЕ ОПЛАЧЕН' end,
    coalesce(v_author, v_role, 'Система')
  );
end;
$function$;

revoke execute on function public.set_order_paid(uuid, boolean) from public, "anon";
grant execute on function public.set_order_paid(uuid, boolean) to "authenticated", "service_role";


-- ============================================================
-- v50_atomic_orders_stock.sql
-- ============================================================
-- v50: атомарное сохранение заказа и складских операций.
-- Только функции/права, схема таблиц не меняется. Идемпотентно.

begin;

-- Статус заказа повторяет актуальную логику CRM (v45): частичный СТОП и
-- смешанные статусы дают in_queue; все готовы -> ready; все отданы -> issued;
-- все остановлены -> stop; все новые -> new.
CREATE OR REPLACE FUNCTION public.recalc_order_status(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_total int;
  v_issued int;
  v_ready int;
  v_stop int;
  v_new int;
  v_status text;
begin
  select
    count(*),
    count(*) filter (where status = 'issued'),
    count(*) filter (where status = 'ready'),
    count(*) filter (where status = 'stop'),
    count(*) filter (where status = 'new')
  into v_total, v_issued, v_ready, v_stop, v_new
  from public.order_items
  where order_id = p_order_id;

  if v_total = 0 then v_status := 'new';
  elsif v_stop = v_total then v_status := 'stop';
  elsif v_issued = v_total then v_status := 'issued';
  elsif v_ready = v_total then v_status := 'ready';
  elsif v_new = v_total then v_status := 'new';
  else v_status := 'in_queue';
  end if;

  update public.orders
  set status = v_status
  where id = p_order_id
    and status is distinct from v_status;
end;
$function$;

-- Атомарно сохранить заказ и полностью заменить его позиции.
-- При любой ошибке транзакция откатывается целиком: старые позиции остаются.
CREATE OR REPLACE FUNCTION public.save_order_atomic(
  p_order_id uuid,
  p_order jsonb,
  p_items jsonb,
  p_log text default null
)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text;
  v_author text;
  v_order_id uuid;
  v_old_status text;
  v_new_status text;
  v_number text;
  v_was_update boolean := p_order_id is not null;
  v_old_status_label text;
  v_new_status_label text;
begin
  v_role := public.current_staff_role();
  if v_role is null or v_role not in ('admin', 'boss', 'manager') then
    raise exception 'Недостаточно прав для сохранения заказа' using errcode = '42501';
  end if;
  if p_order is null or jsonb_typeof(p_order) <> 'object' then
    raise exception 'Некорректные данные заказа';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Заказ должен содержать хотя бы одну позицию';
  end if;
  v_number := nullif(btrim(coalesce(p_order->>'number', '')), '');
  if v_number is null then raise exception 'Введите номер заказа'; end if;
  if exists (select 1 from jsonb_array_elements(p_items) e where coalesce(btrim(e->>'item_name'), '') = '') then
    raise exception 'В одной из позиций не заполнено название изделия';
  end if;

  select s.name into v_author
  from public.staff s
  left join auth.users u on u.id = auth.uid()
  where s.id = auth.uid()
     or s.auth_user_id = auth.uid()
     or (u.email is not null and s.email is not null and lower(s.email) = lower(u.email))
  order by
    (u.email is not null and s.email is not null and lower(s.email) = lower(u.email)) desc,
    (s.id = auth.uid()) desc,
    (s.auth_user_id = auth.uid()) desc
  limit 1;
  v_author := coalesce(nullif(btrim(v_author), ''), v_role, 'Система');

  if v_was_update then
    select status into v_old_status
    from public.orders
    where id = p_order_id
    for update;
    if not found then raise exception 'Заказ не найден'; end if;
    update public.orders set
      number = v_number,
      client_id = nullif(p_order->>'client_id', '')::uuid,
      manager = p_order->>'manager',
      due_date = nullif(p_order->>'due_date', '')::date,
      due_time = nullif(p_order->>'due_time', '')::time,
      comment = nullif(p_order->>'comment', '')
    where id = p_order_id;
    v_order_id := p_order_id;
  else
    insert into public.orders (number, client_id, manager, due_date, due_time, comment, status)
    values (
      v_number,
      nullif(p_order->>'client_id', '')::uuid,
      p_order->>'manager',
      nullif(p_order->>'due_date', '')::date,
      nullif(p_order->>'due_time', '')::time,
      nullif(p_order->>'comment', ''),
      'new'
    )
    returning id, status into v_order_id, v_old_status;
  end if;

  delete from public.order_items where order_id = v_order_id;

  insert into public.order_items (
    order_id, seq, item_name, format, color, material_id, material_manual,
    qty, price, spent_sheets, run_sheets, calc_snapshot, paper_deducted,
    item_type, status, comment, is_delivered, price_override, printer_name, services
  )
  select
    v_order_id,
    x.ord::integer,
    btrim(x.j->>'item_name'),
    nullif(x.j->>'format', ''),
    nullif(x.j->>'color', ''),
    nullif(x.j->>'material_id', '')::uuid,
    nullif(x.j->>'material_manual', ''),
    greatest(0, coalesce((x.j->>'qty')::integer, 0)),
    greatest(0, coalesce((x.j->>'price')::numeric, 0)),
    greatest(0, coalesce((x.j->>'spent_sheets')::integer, 0)),
    greatest(0, coalesce((x.j->>'run_sheets')::integer, 0)),
    case when x.j ? 'calc_snapshot' then x.j->'calc_snapshot' else null end,
    coalesce((x.j->>'paper_deducted')::boolean, false),
    coalesce(nullif(x.j->>'item_type', ''), 'own'),
    coalesce(nullif(x.j->>'status', ''), 'new'),
    nullif(x.j->>'comment', ''),
    coalesce((x.j->>'is_delivered')::boolean, false),
    nullif(x.j->>'price_override', '')::numeric,
    nullif(x.j->>'printer_name', ''),
    case when jsonb_typeof(x.j->'services') = 'array' then x.j->'services' else '[]'::jsonb end
  from jsonb_array_elements(p_items) with ordinality as x(j, ord);

  if nullif(btrim(coalesce(p_log, '')), '') is not null then
    insert into public.journal_logs (log_text, author_name) values (p_log, v_author);
  end if;

  perform public.recalc_order_status(v_order_id);
  select status into v_new_status from public.orders where id = v_order_id;
  if v_was_update and v_new_status is distinct from v_old_status then
    v_old_status_label := case coalesce(v_old_status, '—')
      when 'new' then 'Согласование'
      when 'in_queue' then 'В работу'
      when 'in_work' then 'В печати'
      when 'post' then 'Постобработка'
      when 'ready' then 'Готов'
      when 'issued' then 'Отдан'
      when 'stop' then 'СТОП'
      else coalesce(v_old_status, '—')
    end;
    v_new_status_label := case coalesce(v_new_status, '—')
      when 'new' then 'Согласование'
      when 'in_queue' then 'В работу'
      when 'in_work' then 'В печати'
      when 'post' then 'Постобработка'
      when 'ready' then 'Готов'
      when 'issued' then 'Отдан'
      when 'stop' then 'СТОП'
      else coalesce(v_new_status, '—')
    end;
    insert into public.journal_logs (log_text, author_name)
    values (
      'Статус заказа №' || v_number || ': ' || v_old_status_label || ' → ' || v_new_status_label,
      v_author
    );
  end if;
  return v_order_id;
end;
$function$;

-- Смена статуса позиции + списание бумаги при печати + журнал + статус заказа.
CREATE OR REPLACE FUNCTION public.change_order_item_status_atomic(
  p_item_id uuid,
  p_new_status text,
  p_printer_name text default null,
  p_use_sheets boolean default false,
  p_sheets numeric default null
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text;
  v_author text;
  v_item public.order_items%rowtype;
  v_order public.orders%rowtype;
  v_mat public.materials%rowtype;
  v_sheets numeric;
  v_new_paper boolean;
  v_new_spent integer;
  v_old_order_status text;
  v_new_order_status text;
  v_from_label text;
  v_to_label text;
  v_old_order_status_label text;
  v_new_order_status_label text;
begin
  v_role := public.current_staff_role();
  if v_role is null or v_role not in ('admin', 'boss', 'manager', 'production') then
    raise exception 'Недостаточно прав для изменения статуса позиции' using errcode = '42501';
  end if;
  if p_new_status is null or p_new_status not in ('new', 'in_queue', 'in_work', 'post', 'ready', 'issued', 'stop') then
    raise exception 'Недопустимый статус позиции';
  end if;

  select * into v_item from public.order_items where id = p_item_id for update;
  if not found then raise exception 'Позиция заказа не найдена'; end if;
  select * into v_order from public.orders where id = v_item.order_id for update;
  if not found then raise exception 'Заказ не найден'; end if;
  if v_item.item_type = 'sub' and p_new_status = 'in_work' then
    raise exception 'Для переразмещения нет статуса "В печати"';
  end if;
  if v_item.item_type = 'sub' and not coalesce(v_item.is_delivered, false) and p_new_status in ('post', 'ready', 'issued') then
    raise exception 'Сначала отметьте "Привезли", чтобы сменить статус';
  end if;

  select s.name into v_author
  from public.staff s
  left join auth.users u on u.id = auth.uid()
  where s.id = auth.uid()
     or s.auth_user_id = auth.uid()
     or (u.email is not null and s.email is not null and lower(s.email) = lower(u.email))
  order by
    (u.email is not null and s.email is not null and lower(s.email) = lower(u.email)) desc,
    (s.id = auth.uid()) desc,
    (s.auth_user_id = auth.uid()) desc
  limit 1;
  v_author := coalesce(nullif(btrim(v_author), ''), v_role, 'Система');

  v_sheets := case when p_use_sheets then coalesce(p_sheets, 0) else coalesce(v_item.spent_sheets, 0) end;
  v_new_paper := v_item.paper_deducted;
  v_new_spent := coalesce(v_item.spent_sheets, 0);

  if p_new_status in ('in_work', 'post', 'ready', 'issued')
     and not v_item.paper_deducted
     and v_item.material_id is not null
     and (v_sheets > 0 or p_use_sheets) then
    v_new_spent := v_sheets::integer;
    if v_sheets > 0 then
      select * into v_mat from public.materials where id = v_item.material_id for update;
      if not found then raise exception 'Материал позиции не найден на складе'; end if;
      if coalesce(v_mat.qty, 0) < v_sheets then
        raise exception 'Недостаточно материала "%": в наличии %, требуется %', v_mat.name, v_mat.qty, v_sheets;
      end if;
      update public.materials set qty = qty - v_sheets where id = v_mat.id;
      insert into public.stock_logs (material_id, material_name, order_id, order_number, qty, author_name, unit)
      values (v_mat.id, v_mat.name, v_order.id, v_order.number, v_sheets, v_author, coalesce(v_mat.unit, 'лист'));
      v_new_paper := true;
    end if;
  end if;

  v_old_order_status := v_order.status;
  v_from_label := case p_new_status when 'new' then 'Согласование' when 'in_queue' then 'В работу' when 'in_work' then 'В печати' when 'post' then 'Постобработка' when 'ready' then 'Готов' when 'issued' then 'Отдан' when 'stop' then 'СТОП' else p_new_status end;
  -- label для прежнего статуса используем из исходной записи
  v_to_label := case v_item.status when 'new' then 'Согласование' when 'in_queue' then 'В работу' when 'in_work' then 'В печати' when 'post' then 'Постобработка' when 'ready' then 'Готов' when 'issued' then 'Отдан' when 'stop' then 'СТОП' else v_item.status end;

  update public.order_items set
    status = p_new_status,
    paper_deducted = v_new_paper,
    spent_sheets = v_new_spent,
    printer_name = case when p_new_status = 'in_work' and nullif(btrim(coalesce(p_printer_name, '')), '') is not null then p_printer_name else printer_name end
  where id = v_item.id;

  insert into public.journal_logs (log_text, author_name)
  values (
    'Заказ №' || v_order.number || ', позиция "' || v_item.item_name || '": ' || v_to_label || ' → ' || v_from_label ||
      case when p_new_status = 'in_work' and nullif(btrim(coalesce(p_printer_name, '')), '') is not null then ' (Печатник: ' || p_printer_name || ')' else '' end,
    v_author
  );

  perform public.recalc_order_status(v_item.order_id);
  select status into v_new_order_status from public.orders where id = v_item.order_id;
  if v_new_order_status is distinct from v_old_order_status then
    v_old_order_status_label := case coalesce(v_old_order_status, '—')
      when 'new' then 'Согласование'
      when 'in_queue' then 'В работу'
      when 'in_work' then 'В печати'
      when 'post' then 'Постобработка'
      when 'ready' then 'Готов'
      when 'issued' then 'Отдан'
      when 'stop' then 'СТОП'
      else coalesce(v_old_order_status, '—')
    end;
    v_new_order_status_label := case coalesce(v_new_order_status, '—')
      when 'new' then 'Согласование'
      when 'in_queue' then 'В работу'
      when 'in_work' then 'В печати'
      when 'post' then 'Постобработка'
      when 'ready' then 'Готов'
      when 'issued' then 'Отдан'
      when 'stop' then 'СТОП'
      else coalesce(v_new_order_status, '—')
    end;
    insert into public.journal_logs (log_text, author_name)
    values (
      'Статус заказа №' || v_order.number || ': ' || v_old_order_status_label || ' → ' || v_new_order_status_label,
      v_author
    );
  end if;

  return jsonb_build_object(
    'item_id', v_item.id,
    'order_id', v_item.order_id,
    'status', p_new_status,
    'order_status', v_new_order_status,
    'spent_sheets', v_new_spent,
    'paper_deducted', v_new_paper
  );
end;
$function$;

-- Атомарное списание брака: склад + stock_logs + journal_logs одной транзакцией.
CREATE OR REPLACE FUNCTION public.confirm_defect_atomic(
  p_item_id uuid,
  p_qty numeric,
  p_reason text default null
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text;
  v_author text;
  v_item public.order_items%rowtype;
  v_order public.orders%rowtype;
  v_mat public.materials%rowtype;
  v_unit text;
begin
  v_role := public.current_staff_role();
  if v_role is null or v_role not in ('admin', 'boss', 'production') then
    raise exception 'Недостаточно прав для фиксации брака' using errcode = '42501';
  end if;
  if p_qty is null or p_qty <= 0 then raise exception 'Количество брака должно быть больше 0'; end if;

  select * into v_item from public.order_items where id = p_item_id for update;
  if not found then raise exception 'Позиция заказа не найдена'; end if;
  select * into v_order from public.orders where id = v_item.order_id;
  if not found then raise exception 'Заказ не найден'; end if;
  if v_item.material_id is null then raise exception 'У позиции не выбран материал со склада'; end if;
  select * into v_mat from public.materials where id = v_item.material_id for update;
  if not found then raise exception 'Материал не найден на складе'; end if;
  if coalesce(v_mat.qty, 0) < p_qty then
    raise exception 'Недостаточно материала "%": в наличии %, требуется брак %', v_mat.name, v_mat.qty, p_qty;
  end if;

  select s.name into v_author
  from public.staff s
  left join auth.users u on u.id = auth.uid()
  where s.id = auth.uid()
     or s.auth_user_id = auth.uid()
     or (u.email is not null and s.email is not null and lower(s.email) = lower(u.email))
  order by
    (u.email is not null and s.email is not null and lower(s.email) = lower(u.email)) desc,
    (s.id = auth.uid()) desc,
    (s.auth_user_id = auth.uid()) desc
  limit 1;
  v_author := coalesce(nullif(btrim(v_author), ''), v_role, 'Система');
  v_unit := coalesce(v_mat.unit, 'лист');

  update public.materials set qty = qty - p_qty where id = v_mat.id;
  insert into public.stock_logs (material_id, material_name, order_id, order_number, qty, author_name, unit)
  values (v_mat.id, v_mat.name, v_order.id, 'Брак №' || v_order.number, p_qty, v_author, v_unit);
  insert into public.journal_logs (log_text, author_name)
  values (
    'Брак по заказу №' || v_order.number || ', позиция "' || v_item.item_name || '": списано ' || p_qty || ' ' || v_unit || ' ("' || v_mat.name || '")' ||
      case when nullif(btrim(coalesce(p_reason, '')), '') is not null then ' · Причина: ' || btrim(p_reason) else '' end,
    v_author
  );
  return jsonb_build_object('material_id', v_mat.id, 'qty', p_qty, 'unit', v_unit);
end;
$function$;

-- Атомарная инвентаризация: пересчёт от текущего остатка под блокировкой строки.
CREATE OR REPLACE FUNCTION public.save_inventory_atomic(
  p_material_id uuid,
  p_mode text,
  p_value numeric
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text;
  v_author text;
  v_mat public.materials%rowtype;
  v_delta numeric;
  v_new numeric;
begin
  v_role := public.current_staff_role();
  if v_role is null or v_role not in ('admin', 'boss', 'manager', 'production') then
    raise exception 'Недостаточно прав для инвентаризации' using errcode = '42501';
  end if;
  if p_mode not in ('actual', 'delta') then raise exception 'Неизвестный режим инвентаризации'; end if;
  if p_value is null or p_value = 'NaN'::numeric then raise exception 'Укажите корректное количество'; end if;

  select * into v_mat from public.materials where id = p_material_id for update;
  if not found then raise exception 'Материал не найден'; end if;
  if p_mode = 'actual' then
    if p_value < 0 then raise exception 'Фактический остаток не может быть отрицательным'; end if;
    v_new := p_value;
    v_delta := v_new - coalesce(v_mat.qty, 0);
  else
    if p_value = 0 then raise exception 'Введите ненулевой приход/расход'; end if;
    v_delta := p_value;
    v_new := coalesce(v_mat.qty, 0) + v_delta;
    if v_new < 0 then raise exception 'Итоговый остаток не может быть отрицательным'; end if;
  end if;
  if v_delta = 0 then
    return jsonb_build_object('changed', false, 'qty', v_new);
  end if;

  select s.name into v_author
  from public.staff s
  left join auth.users u on u.id = auth.uid()
  where s.id = auth.uid()
     or s.auth_user_id = auth.uid()
     or (u.email is not null and s.email is not null and lower(s.email) = lower(u.email))
  order by
    (u.email is not null and s.email is not null and lower(s.email) = lower(u.email)) desc,
    (s.id = auth.uid()) desc,
    (s.auth_user_id = auth.uid()) desc
  limit 1;
  v_author := coalesce(nullif(btrim(v_author), ''), v_role, 'Система');

  update public.materials set qty = v_new where id = v_mat.id;
  insert into public.stock_logs (material_id, material_name, order_number, qty, author_name, unit)
  values (v_mat.id, v_mat.name, 'Инвентаризация', v_delta, v_author, coalesce(v_mat.unit, 'лист'));
  return jsonb_build_object('changed', true, 'qty', v_new, 'delta', v_delta);
end;
$function$;

revoke execute on function public.save_order_atomic(uuid, jsonb, jsonb, text) from public, "anon";
grant execute on function public.save_order_atomic(uuid, jsonb, jsonb, text) to "authenticated", "service_role";
revoke execute on function public.change_order_item_status_atomic(uuid, text, text, boolean, numeric) from public, "anon";
grant execute on function public.change_order_item_status_atomic(uuid, text, text, boolean, numeric) to "authenticated", "service_role";
revoke execute on function public.confirm_defect_atomic(uuid, numeric, text) from public, "anon";
grant execute on function public.confirm_defect_atomic(uuid, numeric, text) to "authenticated", "service_role";
revoke execute on function public.save_inventory_atomic(uuid, text, numeric) from public, "anon";
grant execute on function public.save_inventory_atomic(uuid, text, numeric) to "authenticated", "service_role";

-- Сохраняем прежние права recalc_order_status (сигнатура та же).
grant execute on function public.recalc_order_status(uuid) to "authenticated", "service_role";

commit;


-- ============================================================
-- v50_machine_counters.sql
-- ============================================================
-- v50: показания счётчиков по двум машинам.
-- Старые записи автоматически становятся показаниями машины №1.
-- Идемпотентно; данные не удаляются.

begin;

alter table public.counter_readings
  add column if not exists machine_no smallint not null default 1;

do $do$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'counter_readings_machine_no_check'
      and conrelid = 'public.counter_readings'::regclass
  ) then
    alter table public.counter_readings
      add constraint counter_readings_machine_no_check check (machine_no between 1 and 20);
  end if;
end
$do$;

create index if not exists idx_counter_readings_machine_read
  on public.counter_readings (machine_no, read_at, created_at);

commit;


-- ============================================================
-- v50_service_flex.sql
-- ============================================================
-- v50: гибкие типы услуг — цена × количество, фиксированная сумма,
-- процент от стоимости изделия; необязательная минимальная сумма.
-- Старые услуги автоматически становятся типом 'unit'. Данные не удаляются.

begin;

alter table public.services
  add column if not exists calc_type text not null default 'unit';
alter table public.services
  add column if not exists min_amount numeric not null default 0;

do $do$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'services_calc_type_check'
      and conrelid = 'public.services'::regclass
  ) then
    alter table public.services
      add constraint services_calc_type_check check (calc_type in ('unit', 'fixed', 'percent'));
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname = 'services_min_amount_check'
      and conrelid = 'public.services'::regclass
  ) then
    alter table public.services
      add constraint services_min_amount_check check (min_amount >= 0);
  end if;
end
$do$;

commit;
