-- =====================================================================
-- Lost & Found UMM - Database schema (Supabase / PostgreSQL)
-- Matches section 5 of requirements document v3:
--   admins, dummy_users, items, handovers, status_logs
-- Run in Supabase: SQL Editor -> New query -> paste -> Run
--
-- Naming: everything is English except official Indonesian terms that stay
-- as they are (KTM, KTP, NIM).
-- =====================================================================
-- ---------------------------------------------------------------------
-- 1. Enum types
-- ---------------------------------------------------------------------
create type item_status as enum (
    'pending',
    'lost',
    'found',
    'claimed',
    'expired'
);
-- where an entry came from: a found report or a lost report
create type report_type as enum ('found', 'lost');
create type id_type as enum ('KTM', 'KTP');
-- ---------------------------------------------------------------------
-- 2. admins (staff accounts)
-- ---------------------------------------------------------------------
create table admins (
    id bigint generated always as identity primary key,
    username text not null unique,
    name text not null,
    phone text,
    password_hash text not null,
    role text not null default 'Admin' check (role = 'Admin'),
    created_at timestamptz not null default now()
);
-- ---------------------------------------------------------------------
-- 3. dummy_users (mock students, stand-in for real campus data)
-- ---------------------------------------------------------------------
create table dummy_users (
    id bigint generated always as identity primary key,
    name text not null,
    nim text not null unique,
    -- PIC, stored as a hash
    password_hash text not null,
    role text not null default 'Student' check (role = 'Student'),
    created_at timestamptz not null default now()
);
-- ---------------------------------------------------------------------
-- 4. items (found + lost reports in one table; the ID stays the same
--    when the status changes)
-- ---------------------------------------------------------------------
create sequence items_seq;
create table items (
    -- ID shown on the dashboard, e.g. LF-00001. Generated automatically,
    -- never changes.
    id text primary key default (
        'LF-' || lpad(nextval('items_seq')::text, 5, '0')
    ),
    status item_status not null default 'pending',
    -- where the entry came from
    report_type report_type not null,
    -- required for both report types (the finder or owner names the item)
    item_name text not null,
    -- characteristics (optional for found reports)
    description text,
    -- URL of the file in Supabase Storage
    photo_url text,
    -- found report, or when a Lost item is found
    found_location text,
    found_date date,
    -- reporter data is entered in the form each time (not from the users table)
    reporter_name text,
    reporter_phone text,
    -- creator of a lost report
    owner_id bigint references dummy_users(id) on delete restrict,
    -- creator of a found report (empty if handed over directly)
    finder_id bigint references dummy_users(id) on delete restrict,
    -- filled when the entry came through the staff input form
    created_by_admin_id bigint references admins(id) on delete restrict,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    -- a lost report must have an owner and a phone number
    constraint lost_report_requires_contact check (
        report_type <> 'lost'
        or (
            owner_id is not null
            and reporter_phone is not null
        )
    )
);
create index items_status_idx on items (status);
create index items_owner_idx on items (owner_id);
create index items_finder_idx on items (finder_id);
-- ---------------------------------------------------------------------
-- 5. handovers (one per item)
-- ---------------------------------------------------------------------
create table handovers (
    id bigint generated always as identity primary key,
    item_id text not null unique references items(id) on delete restrict,
    claimant_name text not null,
    claimant_phone text not null,
    -- KTM or KTP; empty if the lost item is the KTM or KTP itself
    id_type id_type,
    admin_id bigint not null references admins(id) on delete restrict,
    handed_over_at timestamptz not null default now()
);
-- ---------------------------------------------------------------------
-- 6. status_logs (audit trail of status changes)
-- ---------------------------------------------------------------------
create table status_logs (
    id bigint generated always as identity primary key,
    item_id text not null references items(id) on delete restrict,
    -- empty when the entry is first created
    old_status item_status,
    new_status item_status not null,
    -- empty if made by a user or changed automatically by the system (expired)
    admin_id bigint references admins(id) on delete restrict,
    changed_at timestamptz not null default now()
);
create index status_logs_item_idx on status_logs (item_id);
-- ---------------------------------------------------------------------
-- 7. updated_at trigger
-- ---------------------------------------------------------------------
create or replace function set_updated_at() returns trigger language plpgsql as $$ begin new.updated_at = now();
return new;
end;
$$;
create trigger items_set_updated_at before
update on items for each row execute function set_updated_at();
-- ---------------------------------------------------------------------
-- 8. Function claim_item (FR-14)
-- Records the claimant + sets the status to 'claimed' + writes the log
-- in one transaction. Works only for items with status 'found'.
-- Called from the backend: supabase.rpc('claim_item', {...})
-- ---------------------------------------------------------------------
create or replace function claim_item(
        p_item_id text,
        p_claimant_name text,
        p_claimant_phone text,
        p_id_type id_type,
        p_admin_id bigint
    ) returns void language plpgsql as $$
declare v_status item_status;
begin
select status into v_status
from items
where id = p_item_id for
update;
if not found then raise exception 'Item % not found',
p_item_id;
end if;
if v_status <> 'found' then raise exception 'Item % has status %, only Found items can be claimed',
p_item_id,
v_status;
end if;
insert into handovers (
        item_id,
        claimant_name,
        claimant_phone,
        id_type,
        admin_id
    )
values (
        p_item_id,
        p_claimant_name,
        p_claimant_phone,
        p_id_type,
        p_admin_id
    );
update items
set status = 'claimed'
where id = p_item_id;
insert into status_logs (item_id, old_status, new_status, admin_id)
values (p_item_id, v_status, 'claimed', p_admin_id);
end;
$$;
-- ---------------------------------------------------------------------
-- 9. Function expire_pending_reports (FR-17)
-- Found reports that stayed 'pending' for more than 7 days become 'expired'.
-- Lost reports and reports already received by an administrator are not
-- affected. Logged in status_logs with an empty admin_id.
-- Called by a scheduled job at least once a day.
-- ---------------------------------------------------------------------
create or replace function expire_pending_reports() returns integer language plpgsql as $$
declare v_count integer;
begin with expired_rows as (
    update items
    set status = 'expired'
    where status = 'pending'
        and report_type = 'found'
        and created_at < now() - interval '7 days'
    returning id
),
logged as (
    insert into status_logs (item_id, old_status, new_status, admin_id)
    select id,
        'pending'::item_status,
        'expired'::item_status,
        null
    from expired_rows
    returning 1
)
select count(*) into v_count
from logged;
return v_count;
end;
$$;
-- Scheduling option in Supabase (pg_cron), every day at 01:00 UTC.
-- Alternative: call supabase.rpc('expire_pending_reports') from node-cron
-- in the backend.
-- create extension if not exists pg_cron;
-- select cron.schedule('expire-pending-reports', '0 1 * * *', 'select expire_pending_reports()');
-- ---------------------------------------------------------------------
-- 10. Public dashboard view (FR-15, FR-16)
-- Only Found + Lost items, without reporter name/phone or staff identity.
-- ---------------------------------------------------------------------
create view dashboard_items as
select id,
    status,
    item_name,
    description,
    photo_url,
    found_location,
    found_date,
    created_at
from items
where status in ('found', 'lost');
-- ---------------------------------------------------------------------
-- 11. Security (RLS)
-- Login uses NIM + PIC from our own table (not Supabase Auth), so
-- auth.uid() is not available. Therefore:
--  - RLS is enabled on all tables WITHOUT policies -> anon/authenticated
--    are denied.
--  - Tables are reached only through the backend (service_role key), and
--    the backend must filter data per user (FR-04).
--  - The public dashboard is read through the view dashboard_items (the
--    view runs with its owner's rights, so RLS does not block it).
-- DO NOT put the service_role key in frontend code.
-- ---------------------------------------------------------------------
alter table admins enable row level security;
alter table dummy_users enable row level security;
alter table items enable row level security;
alter table handovers enable row level security;
alter table status_logs enable row level security;
revoke all on dashboard_items
from public;
grant select on dashboard_items to anon,
    authenticated;
-- ---------------------------------------------------------------------
-- 12. (Optional) Sample data. Remove the comment marks to try it.
-- In Supabase, pgcrypto lives in the "extensions" schema.
-- ---------------------------------------------------------------------
-- create extension if not exists pgcrypto with schema extensions;
--
-- insert into admins (username, name, phone, password_hash)
-- values ('admin1', 'Officer One', '081234567890', extensions.crypt('admin123', extensions.gen_salt('bf')));
--
-- insert into dummy_users (name, nim, password_hash)
-- values ('Budi Santoso', '202110370311001', extensions.crypt('123456', extensions.gen_salt('bf'))),
--        ('Siti Aminah',  '202110370311002', extensions.crypt('123456', extensions.gen_salt('bf')));