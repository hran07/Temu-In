-- =====================================================================
-- Temu.in (Lost & Found UMM) - Database schema (Supabase / PostgreSQL)
-- Tables: admins, dummy_users, items, handovers, status_logs
-- Run in Supabase: SQL Editor -> New query -> paste -> Run
--
-- Naming: everything is English except official Indonesian terms that stay
-- as they are (KTM, KTP, NIM).
--
-- Already ran an older version of this schema? Run the RESET block below
-- first (it deletes all data), then run the rest of the file.
--
-- Changes in this version:
--   * remove_item(): admin removes a Found/Lost item from the dashboard
--     (status -> rejected), so old items do not stay there forever.
--   * handovers.claimant_nim is now required (admin types it on the
--     "Buat Laporan Barang Diambil" form).
--   * admin_create_found_item(): staff enters an item that was handed over
--     directly (no web report). It is published immediately as 'found'.
--   * Staff-entered items can only be 'found' (constraint).
--   * Item ID generator no longer truncates after 999 items per year.
-- =====================================================================
-- ---------------------------------------------------------------------
-- 0. RESET (optional, uncomment only when you want to start over)
-- ---------------------------------------------------------------------
-- drop view if exists dashboard_items, admin_items, admin_claimed_items, admin_status_logs;
-- drop table if exists status_logs, handovers, items, dummy_users, admins cascade;
-- drop function if exists claim_item(text, text, text, text, text, bigint);
-- drop function if exists admin_create_found_item(text, text, text[], text, timestamptz, bigint);
-- drop function if exists publish_item(text, bigint);
-- drop function if exists reject_item(text, bigint);
-- drop function if exists remove_item(text, bigint);
-- drop function if exists mark_item_found(text, bigint);
-- drop function if exists expire_pending_reports();
-- drop function if exists items_before_write();
-- drop function if exists items_after_insert();
-- drop sequence if exists items_seq;
-- drop type if exists item_status, report_type;
-- ---------------------------------------------------------------------
-- 1. Enum types
-- ---------------------------------------------------------------------
-- pending  : waiting for admin verification (not shown anywhere public)
-- lost     : published lost report (UI label "Hilang" / "Dicari")
-- found    : published found item (UI label "Ditemukan")
-- claimed  : handed over to the owner (UI label "Diambil")
-- expired  : found report that stayed pending for more than 7 days
-- rejected : admin pressed "Tolak" on a pending report, OR removed a
--            Found/Lost item from the dashboard ("Hapus"). Kept in the
--            database, hidden from every page except the Status Log
create type item_status as enum (
    'pending',
    'lost',
    'found',
    'claimed',
    'expired',
    'rejected'
);
-- where an entry came from: a found report or a lost report
create type report_type as enum ('found', 'lost');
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
    -- ID shown on every page, e.g. TM-26001 (TM + 2-digit year + running
    -- number, at least 3 digits). Generated automatically, never changes.
    id text primary key default (
        'TM-' || to_char(now(), 'YY') || to_char(nextval('items_seq'), 'FM000')
    ),
    status item_status not null default 'pending',
    -- where the entry came from (stays the same when lost becomes found)
    report_type report_type not null,
    item_name text not null,
    -- free text about the item, e.g. "KTM atas nama Wahyu"
    description text,
    -- up to 3 photo URLs from Supabase Storage (each file max 2 MB,
    -- checked by the backend)
    photo_urls text [] not null default '{}',
    -- place where it was found / lost
    location text,
    -- date AND time of the incident / when it was found
    -- (form auto-fills it, the user may change it)
    occurred_at timestamptz not null default now(),
    -- reporter data comes from the logged-in user's account.
    -- Both stay empty when staff entered the item directly
    -- ("Petugas" / "-" is shown by the admin_items view)
    reporter_name text,
    reporter_phone text,
    -- creator of a lost report
    owner_id bigint references dummy_users(id) on delete restrict,
    -- creator of a found report (empty if handed over directly to staff)
    finder_id bigint references dummy_users(id) on delete restrict,
    -- filled when the entry was entered by staff (direct handover)
    created_by_admin_id bigint references admins(id) on delete restrict,
    -- set automatically the first time the item becomes lost/found
    -- ("published since ...")
    published_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    constraint max_three_photos check (cardinality(photo_urls) <= 3),
    -- a report made by a user needs a contact number
    constraint user_report_requires_phone check (
        created_by_admin_id is not null
        or reporter_phone is not null
    ),
    -- a lost report always has an owner
    constraint lost_report_requires_owner check (
        report_type <> 'lost'
        or owner_id is not null
    ),
    -- a found report has a finder, unless staff entered it
    constraint found_report_requires_finder check (
        report_type <> 'found'
        or finder_id is not null
        or created_by_admin_id is not null
    ),
    constraint owner_only_for_lost check (
        owner_id is null
        or report_type = 'lost'
    ),
    constraint finder_only_for_found check (
        finder_id is null
        or report_type = 'found'
    ),
    -- staff only enter items that were handed over to them, so they are
    -- always found items (a lost report needs a student owner)
    constraint admin_entry_is_found check (
        created_by_admin_id is null
        or report_type = 'found'
    )
);
create index items_status_idx on items (status);
create index items_owner_idx on items (owner_id);
create index items_finder_idx on items (finder_id);
-- ---------------------------------------------------------------------
-- 5. handovers (one per item, created when "Buat Laporan Barang Diambil"
--    is submitted from the admin item detail page)
-- ---------------------------------------------------------------------
create table handovers (
    id bigint generated always as identity primary key,
    item_id text not null unique references items(id) on delete restrict,
    claimant_name text not null,
    -- typed by the admin on the form
    claimant_nim text not null,
    claimant_phone text not null,
    -- optional photo of the claimant's KTM/KTP (JPG, PNG, WEBP).
    -- Not required: the lost item itself may be the KTM/KTP.
    -- (The "Identitas" text on the detail page is items.description.)
    id_photo_url text,
    admin_id bigint not null references admins(id) on delete restrict,
    handed_over_at timestamptz not null default now()
);
-- ---------------------------------------------------------------------
-- 6. status_logs (audit trail, shown on the admin "Status Log" page)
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
create index status_logs_changed_at_idx on status_logs (changed_at desc);
-- ---------------------------------------------------------------------
-- 7. Triggers on items
-- ---------------------------------------------------------------------
-- 7a. keep updated_at fresh and fill published_at the first time the item
--     is lost/found (also covers items entered directly by staff)
create or replace function items_before_write() returns trigger language plpgsql as $$ begin new.updated_at = now();
if new.status in ('found', 'lost')
and new.published_at is null then new.published_at = now();
end if;
return new;
end;
$$;
create trigger items_before_write_trg before
insert
    or
update on items for each row execute function items_before_write();
-- 7b. first log row when an entry is created (old_status stays empty).
--     For staff-entered items the log shows the admin name and status found.
create or replace function items_after_insert() returns trigger language plpgsql as $$ begin
insert into status_logs (item_id, old_status, new_status, admin_id)
values (
        new.id,
        null,
        new.status,
        new.created_by_admin_id
    );
return new;
end;
$$;
create trigger items_after_insert_trg
after
insert on items for each row execute function items_after_insert();
-- ---------------------------------------------------------------------
-- 8. Status functions (each runs in one transaction and writes the log)
--    Called from the backend: supabase.rpc('function_name', {...})
-- ---------------------------------------------------------------------
-- 8a. Publish ("Publikasikan", with a confirmation pop-up in the UI):
--     pending -> found (found report) or lost (lost report)
create or replace function publish_item(p_item_id text, p_admin_id bigint) returns void language plpgsql as $$
declare v_status item_status;
v_type report_type;
v_new item_status;
begin
select status,
    report_type into v_status,
    v_type
from items
where id = p_item_id for
update;
if not found then raise exception 'Item % not found',
p_item_id;
end if;
if v_status <> 'pending' then raise exception 'Item % has status %, only Pending items can be published',
p_item_id,
v_status;
end if;
v_new := case
    when v_type = 'found' then 'found'::item_status
    else 'lost'::item_status
end;
update items
set status = v_new
where id = p_item_id;
insert into status_logs (item_id, old_status, new_status, admin_id)
values (p_item_id, v_status, v_new, p_admin_id);
end;
$$;
-- 8b. Reject ("Tolak"): pending -> rejected. The row is kept, hidden from
--     every page, and only visible in the Status Log.
create or replace function reject_item(p_item_id text, p_admin_id bigint) returns void language plpgsql as $$
declare v_status item_status;
begin
select status into v_status
from items
where id = p_item_id for
update;
if not found then raise exception 'Item % not found',
p_item_id;
end if;
if v_status <> 'pending' then raise exception 'Item % has status %, only Pending items can be rejected',
p_item_id,
v_status;
end if;
update items
set status = 'rejected'
where id = p_item_id;
insert into status_logs (item_id, old_status, new_status, admin_id)
values (p_item_id, v_status, 'rejected', p_admin_id);
end;
$$;
-- 8c. Remove from dashboard ("Hapus", with a confirmation pop-up in the UI):
--     found/lost -> rejected. Used for items that stay too long or should
--     not be listed anymore. Marking them 'claimed' instead would be wrong,
--     because nobody picked them up. The row is kept and is only visible in
--     the Status Log. Claimed items cannot be removed.
create or replace function remove_item(p_item_id text, p_admin_id bigint) returns void language plpgsql as $$
declare v_status item_status;
begin
select status into v_status
from items
where id = p_item_id for
update;
if not found then raise exception 'Item % not found',
p_item_id;
end if;
if v_status not in ('found', 'lost') then raise exception 'Item % has status %, only Found or Lost items can be removed',
p_item_id,
v_status;
end if;
update items
set status = 'rejected'
where id = p_item_id;
insert into status_logs (item_id, old_status, new_status, admin_id)
values (p_item_id, v_status, 'rejected', p_admin_id);
end;
$$;
-- 8d. Change status Lost -> Found (button on the admin item detail page)
create or replace function mark_item_found(p_item_id text, p_admin_id bigint) returns void language plpgsql as $$
declare v_status item_status;
begin
select status into v_status
from items
where id = p_item_id for
update;
if not found then raise exception 'Item % not found',
p_item_id;
end if;
if v_status <> 'lost' then raise exception 'Item % has status %, only Lost items can be changed to Found',
p_item_id,
v_status;
end if;
update items
set status = 'found'
where id = p_item_id;
insert into status_logs (item_id, old_status, new_status, admin_id)
values (p_item_id, v_status, 'found', p_admin_id);
end;
$$;
-- 8e. Change status Found -> Claimed ("Buat Laporan Barang Diambil" form).
--     Records the claimant + sets the status + writes the log.
--     Only p_id_photo_url may be null. NIM is typed by the admin; for a
--     claimant without NIM (e.g. KTP holder) the backend sends '-'.
create or replace function claim_item(
        p_item_id text,
        p_claimant_name text,
        p_claimant_phone text,
        p_claimant_nim text,
        p_id_photo_url text,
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
        claimant_nim,
        claimant_phone,
        id_photo_url,
        admin_id
    )
values (
        p_item_id,
        p_claimant_name,
        p_claimant_nim,
        p_claimant_phone,
        p_id_photo_url,
        p_admin_id
    );
update items
set status = 'claimed'
where id = p_item_id;
insert into status_logs (item_id, old_status, new_status, admin_id)
values (p_item_id, v_status, 'claimed', p_admin_id);
end;
$$;
-- 8f. Staff creates an item directly ("Tambah Laporan" on Dashboard Admin).
--     For items handed to staff in person, without any web report.
--     No verification needed: the item is published at once as 'found'
--     (the staff member physically holds it). The insert trigger writes the
--     first log row (old_status empty, new_status found, admin_id = staff).
--     Returns the new item ID, e.g. TM-26007.
create or replace function admin_create_found_item(
        p_item_name text,
        p_description text,
        p_photo_urls text [],
        p_location text,
        p_occurred_at timestamptz,
        p_admin_id bigint
    ) returns text language plpgsql as $$
declare v_id text;
begin
insert into items (
        status,
        report_type,
        item_name,
        description,
        photo_urls,
        location,
        occurred_at,
        created_by_admin_id
    )
values (
        'found',
        'found',
        p_item_name,
        p_description,
        coalesce(p_photo_urls, '{}'),
        p_location,
        coalesce(p_occurred_at, now()),
        p_admin_id
    )
returning id into v_id;
return v_id;
end;
$$;
-- 8g. Auto expire: found reports that stayed 'pending' for more than 7 days
--     become 'expired'. Lost reports are not affected. Logged with an empty
--     admin_id. Returns how many rows were expired.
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
-- 9. Views
-- ---------------------------------------------------------------------
-- 9a. Public dashboard (user "Beranda"): only Found + Lost items, without
--     reporter name/phone or staff identity.
create view dashboard_items as
select id,
    status,
    report_type,
    item_name,
    description,
    photo_urls,
    location,
    occurred_at,
    published_at
from items
where status in ('found', 'lost');
-- 9b. Admin item list/detail: includes reporter info. Reporter shows
--     "Petugas" and NIM/phone show "-" when staff entered the item directly.
--     The backend filters by status (Dashboard Admin: found + lost,
--     Kelola Laporan: pending).
create view admin_items as
select i.id,
    i.status,
    i.report_type,
    i.item_name,
    i.description,
    i.photo_urls,
    i.location,
    i.occurred_at,
    i.published_at,
    i.created_at,
    i.updated_at,
    coalesce(i.reporter_name, u.name, 'Petugas') as reporter_name,
    coalesce(u.nim, '-') as reporter_nim,
    coalesce(i.reporter_phone, '-') as reporter_phone,
    i.created_by_admin_id
from items i
    left join dummy_users u on u.id = coalesce(i.owner_id, i.finder_id);
-- 9c. "Barang Diambil" list + detail. "Identitas" on the detail page =
--     description. Foto KTM/KTP = id_photo_url (may be empty).
create view admin_claimed_items as
select i.id,
    i.item_name,
    i.description,
    i.photo_urls,
    h.claimant_name,
    h.claimant_nim,
    h.claimant_phone,
    h.id_photo_url,
    h.handed_over_at,
    a.name as admin_name
from handovers h
    join items i on i.id = h.item_id
    join admins a on a.id = h.admin_id;
-- 9d. "Status Log" page (button on Dashboard Admin). Includes rejected and
--     expired items, which are not shown anywhere else.
create view admin_status_logs as
select l.id,
    l.item_id,
    i.item_name,
    i.report_type,
    l.old_status,
    l.new_status,
    l.admin_id,
    case
        when l.admin_id is not null then a.name
        when l.old_status is null then 'Pengguna'
        else 'Sistem'
    end as changed_by,
    l.changed_at
from status_logs l
    join items i on i.id = l.item_id
    left join admins a on a.id = l.admin_id;
-- ---------------------------------------------------------------------
-- 10. Security (RLS)
-- Login uses username/NIM + password from our own tables (not Supabase
-- Auth), so auth.uid() is not available. Therefore:
--  - RLS is enabled on all tables WITHOUT policies -> anon/authenticated
--    are denied.
--  - Tables and views are reached only through the backend (service_role
--    key), and the backend must filter data per user (a student may only
--    see their own reports).
--  - Only dashboard_items is readable by anon/authenticated (the view runs
--    with its owner's rights, so RLS does not block it).
--  - Admin views and functions are closed to anon/authenticated.
-- DO NOT put the service_role key in frontend code.
-- ---------------------------------------------------------------------
alter table admins enable row level security;
alter table dummy_users enable row level security;
alter table items enable row level security;
alter table handovers enable row level security;
alter table status_logs enable row level security;
revoke all on dashboard_items,
admin_items,
admin_claimed_items,
admin_status_logs
from public,
    anon,
    authenticated;
grant select on dashboard_items to anon,
    authenticated;
revoke execute on all functions in schema public
from public,
    anon,
    authenticated;
-- ---------------------------------------------------------------------
-- 11. (Optional) Sample data. Remove the comment marks to try it.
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