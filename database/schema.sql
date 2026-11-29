-- =====================================================================
-- Lost & Found UMM - Skema database (Supabase / PostgreSQL)
-- Sesuai bagian 5 dokumen v3: admins, dummy_users, items, handovers, status_logs
-- Jalankan di Supabase: SQL Editor -> New query -> paste -> Run
-- =====================================================================
-- ---------------------------------------------------------------------
-- 1. Tipe enum
-- ---------------------------------------------------------------------
create type status_barang as enum (
    'pending',
    'dicari',
    'ditemukan',
    'diambil',
    'expired'
);
create type jenis_laporan as enum ('temuan', 'kehilangan');
create type jenis_identitas as enum ('KTM', 'KTP');
-- ---------------------------------------------------------------------
-- 2. admins (akun petugas)
-- ---------------------------------------------------------------------
create table admins (
    id bigint generated always as identity primary key,
    username text not null unique,
    nama text not null,
    no_telp text,
    password_hash text not null,
    role text not null default 'Admin' check (role = 'Admin'),
    created_at timestamptz not null default now()
);
-- ---------------------------------------------------------------------
-- 3. dummy_users (mahasiswa tiruan, pengganti data kampus)
-- ---------------------------------------------------------------------
create table dummy_users (
    id bigint generated always as identity primary key,
    nama text not null,
    nim text not null unique,
    -- PIC, simpan dalam bentuk hash
    password_hash text not null,
    role text not null default 'Mahasiswa' check (role = 'Mahasiswa'),
    created_at timestamptz not null default now()
);
-- ---------------------------------------------------------------------
-- 4. items (temuan + kehilangan dalam satu tabel; ID tetap saat status berubah)
-- ---------------------------------------------------------------------
create sequence items_seq;
create table items (
    -- ID tampil di dashboard, mis. LF-00001. Dibuat otomatis, tidak pernah berubah.
    id text primary key default (
        'LF-' || lpad(nextval('items_seq')::text, 5, '0')
    ),
    status status_barang not null default 'pending',
    -- asal entri
    jenis_laporan jenis_laporan not null,
    nama_barang text not null,
    -- ciri-ciri (opsional untuk temuan)
    deskripsi text,
    -- URL file di Supabase Storage
    foto text,
    -- temuan, atau saat barang Dicari ditemukan
    lokasi_ditemukan text,
    tanggal_ditemukan date,
    -- data pelapor diinput di form tiap kali (bukan dari tabel user)
    nama_pelapor text,
    no_telp_pelapor text,
    -- pembuat laporan kehilangan
    pemilik_id bigint references dummy_users(id) on delete restrict,
    -- pembuat laporan temuan (kosong jika diserahkan langsung)
    penemu_id bigint references dummy_users(id) on delete restrict,
    -- terisi jika lewat form input petugas
    dibuat_oleh_petugas bigint references admins(id) on delete restrict,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    -- laporan kehilangan wajib punya pemilik dan nomor telepon
    constraint kehilangan_wajib_kontak check (
        jenis_laporan <> 'kehilangan'
        or (
            pemilik_id is not null
            and no_telp_pelapor is not null
        )
    )
);
create index items_status_idx on items (status);
create index items_pemilik_idx on items (pemilik_id);
create index items_penemu_idx on items (penemu_id);
-- ---------------------------------------------------------------------
-- 5. handovers (serah terima, satu per barang)
-- ---------------------------------------------------------------------
create table handovers (
    id bigint generated always as identity primary key,
    barang_id text not null unique references items(id) on delete restrict,
    nama_pengambil text not null,
    no_telp text not null,
    -- KTM atau KTP; kosong jika yang hilang KTM/KTP itu sendiri
    jenis_identitas jenis_identitas,
    petugas_id bigint not null references admins(id) on delete restrict,
    waktu timestamptz not null default now()
);
-- ---------------------------------------------------------------------
-- 6. status_logs (audit trail perubahan status)
-- ---------------------------------------------------------------------
create table status_logs (
    id bigint generated always as identity primary key,
    barang_id text not null references items(id) on delete restrict,
    -- kosong saat entri pertama dibuat
    status_lama status_barang,
    status_baru status_barang not null,
    -- kosong jika dibuat oleh pengguna atau diubah otomatis oleh sistem (expired)
    petugas_id bigint references admins(id) on delete restrict,
    waktu timestamptz not null default now()
);
create index status_logs_barang_idx on status_logs (barang_id);
-- ---------------------------------------------------------------------
-- 7. Trigger updated_at
-- ---------------------------------------------------------------------
create or replace function set_updated_at() returns trigger language plpgsql as $$ begin new.updated_at = now();
return new;
end;
$$;
create trigger items_set_updated_at before
update on items for each row execute function set_updated_at();
-- ---------------------------------------------------------------------
-- 8. Fungsi ambil_barang (FR-14)
-- Mengisi data pengambil + mengubah status ke 'diambil' + mencatat log
-- dalam satu transaksi. Status hanya bisa berubah jika data pengambil terisi.
-- Dipanggil dari backend: supabase.rpc('ambil_barang', {...})
-- ---------------------------------------------------------------------
create or replace function ambil_barang(
        p_barang_id text,
        p_nama_pengambil text,
        p_no_telp text,
        p_jenis_identitas jenis_identitas,
        p_petugas_id bigint
    ) returns void language plpgsql as $$
declare v_status status_barang;
begin
select status into v_status
from items
where id = p_barang_id for
update;
if not found then raise exception 'Barang % tidak ditemukan',
p_barang_id;
end if;
if v_status <> 'ditemukan' then raise exception 'Barang % berstatus %, hanya barang Ditemukan yang bisa diambil',
p_barang_id,
v_status;
end if;
insert into handovers (
        barang_id,
        nama_pengambil,
        no_telp,
        jenis_identitas,
        petugas_id
    )
values (
        p_barang_id,
        p_nama_pengambil,
        p_no_telp,
        p_jenis_identitas,
        p_petugas_id
    );
update items
set status = 'diambil'
where id = p_barang_id;
insert into status_logs (barang_id, status_lama, status_baru, petugas_id)
values (p_barang_id, v_status, 'diambil', p_petugas_id);
end;
$$;
-- ---------------------------------------------------------------------
-- 9. Fungsi expire_pending_reports (FR-17)
-- Laporan temuan berstatus pending yang lewat 7 hari menjadi expired.
-- Laporan kehilangan dan laporan yang sudah diterima petugas tidak terpengaruh.
-- Dicatat di status_logs dengan petugas_id kosong.
-- Dipanggil oleh job terjadwal minimal sekali sehari.
-- ---------------------------------------------------------------------
create or replace function expire_pending_reports() returns integer language plpgsql as $$
declare v_count integer;
begin with expired as (
    update items
    set status = 'expired'
    where status = 'pending'
        and jenis_laporan = 'temuan'
        and created_at < now() - interval '7 days'
    returning id
),
logged as (
    insert into status_logs (barang_id, status_lama, status_baru, petugas_id)
    select id,
        'pending',
        'expired',
        null
    from expired
    returning 1
)
select count(*) into v_count
from logged;
return v_count;
end;
$$;
-- Opsi penjadwalan di Supabase (pg_cron), setiap hari pukul 01:00 UTC.
-- Alternatif: panggil supabase.rpc('expire_pending_reports') dari node-cron di backend.
-- create extension if not exists pg_cron;
-- select cron.schedule('expire-pending-reports', '0 1 * * *', 'select expire_pending_reports()');
-- ---------------------------------------------------------------------
-- 10. View dashboard publik (FR-15, FR-16)
-- Hanya Ditemukan + Dicari, tanpa nama/telepon pelapor dan identitas petugas.
-- ---------------------------------------------------------------------
create view dashboard_barang as
select id,
    status,
    nama_barang,
    deskripsi,
    foto,
    lokasi_ditemukan,
    tanggal_ditemukan,
    created_at
from items
where status in ('ditemukan', 'dicari');
-- ---------------------------------------------------------------------
-- 11. Keamanan (RLS)
-- Login memakai NIM + PIC dari tabel sendiri (bukan Supabase Auth), sehingga
-- auth.uid() tidak tersedia. Maka:
--  - RLS diaktifkan di semua tabel TANPA policy -> anon/authenticated ditolak.
--  - Akses tabel hanya lewat backend (service_role key), dan backend wajib
--    memfilter data per pengguna (FR-04).
--  - Dashboard publik dibaca lewat view dashboard_barang (view dijalankan
--    dengan hak pemilik, sehingga tidak terblokir RLS).
-- JANGAN taruh service_role key di kode frontend.
-- ---------------------------------------------------------------------
alter table admins enable row level security;
alter table dummy_users enable row level security;
alter table items enable row level security;
alter table handovers enable row level security;
alter table status_logs enable row level security;
revoke all on dashboard_barang
from public;
grant select on dashboard_barang to anon,
    authenticated;
-- ---------------------------------------------------------------------
-- 12. (Opsional) Data contoh. Hapus tanda komentar untuk mencoba.
-- Di Supabase, pgcrypto ada di schema "extensions".
-- ---------------------------------------------------------------------
-- create extension if not exists pgcrypto with schema extensions;
--
-- insert into admins (username, nama, no_telp, password_hash)
-- values ('admin1', 'Petugas Satu', '081234567890', extensions.crypt('admin123', extensions.gen_salt('bf')));
--
-- insert into dummy_users (nama, nim, password_hash)
-- values ('Budi Santoso', '202110370311001', extensions.crypt('123456', extensions.gen_salt('bf'))),
--        ('Siti Aminah',  '202110370311002', extensions.crypt('123456', extensions.gen_salt('bf')));