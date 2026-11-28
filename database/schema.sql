-- =====================================================================
-- Lost & Found UMM - Skema database (Supabase / PostgreSQL)
-- Sesuai bagian 5 dokumen: Admins, dummy_user, barang, pengambilan, status_log
-- Jalankan di Supabase: SQL Editor -> New query -> paste -> Run
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Tipe enum
-- ---------------------------------------------------------------------
create type status_barang   as enum ('pending', 'dicari', 'ditemukan', 'diambil');
create type jenis_laporan   as enum ('temuan', 'kehilangan');
create type jenis_identitas as enum ('KTM', 'KTP');

-- ---------------------------------------------------------------------
-- 2. Admins (akun petugas)
-- ---------------------------------------------------------------------
create table admins (
  id             bigint generated always as identity primary key,
  username       text        not null unique,
  nama           text        not null,
  no_telp        text,
  password_hash  text        not null,
  role           text        not null default 'Admin' check (role = 'Admin'),
  created_at     timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 3. dummy_user (mahasiswa tiruan, pengganti data kampus)
-- ---------------------------------------------------------------------
create table dummy_user (
  id             bigint generated always as identity primary key,
  nama           text        not null,
  nim            text        not null unique,
  password_hash  text        not null,   -- PIC, simpan dalam bentuk hash
  role           text        not null default 'Mahasiswa' check (role = 'Mahasiswa'),
  created_at     timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 4. barang (temuan + kehilangan dalam satu tabel; ID tetap saat status berubah)
-- ---------------------------------------------------------------------
create sequence barang_seq;

create table barang (
  -- ID tampil di dashboard, mis. LF-00001. Dibuat otomatis, tidak pernah berubah.
  id                    text primary key
                        default ('LF-' || lpad(nextval('barang_seq')::text, 5, '0')),
  status                status_barang not null default 'pending',
  jenis_laporan         jenis_laporan not null,   -- asal entri
  nama_barang           text          not null,
  deskripsi             text,                     -- ciri-ciri (opsional untuk temuan)
  foto                  text,                     -- URL file di Supabase Storage
  lokasi_ditemukan      text,                     -- temuan, atau saat barang Dicari ditemukan
  tanggal_ditemukan     date,

  -- data pelapor diinput di form tiap kali (bukan dari tabel user)
  nama_pelapor          text,
  no_telp_pelapor       text,

  pemilik_id            bigint references dummy_user(id) on delete restrict,  -- pembuat laporan kehilangan
  penemu_id             bigint references dummy_user(id) on delete restrict,  -- pembuat laporan temuan (kosong jika diserahkan langsung)
  dibuat_oleh_petugas   bigint references admins(id)     on delete restrict,  -- terisi jika lewat form input petugas

  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),

  -- laporan kehilangan wajib punya pemilik dan nomor telepon
  constraint kehilangan_wajib_kontak check (
    jenis_laporan <> 'kehilangan'
    or (pemilik_id is not null and no_telp_pelapor is not null)
  )
);

create index barang_status_idx on barang (status);
create index barang_pemilik_idx on barang (pemilik_id);
create index barang_penemu_idx  on barang (penemu_id);

-- ---------------------------------------------------------------------
-- 5. pengambilan (serah terima, satu per barang)
-- ---------------------------------------------------------------------
create table pengambilan (
  id               bigint generated always as identity primary key,
  barang_id        text            not null unique references barang(id) on delete restrict,
  nama_pengambil   text            not null,
  no_telp          text            not null,
  jenis_identitas  jenis_identitas,   -- KTM atau KTP; kosong jika yang hilang KTM/KTP itu sendiri
  petugas_id       bigint          not null references admins(id) on delete restrict,
  waktu            timestamptz     not null default now()
);

-- ---------------------------------------------------------------------
-- 6. status_log (audit trail perubahan status)
-- ---------------------------------------------------------------------
create table status_log (
  id           bigint generated always as identity primary key,
  barang_id    text          not null references barang(id) on delete restrict,
  status_lama  status_barang,            -- kosong saat entri pertama dibuat
  status_baru  status_barang not null,
  petugas_id   bigint        references admins(id) on delete restrict,  -- kosong jika dibuat oleh pengguna
  waktu        timestamptz   not null default now()
);

create index status_log_barang_idx on status_log (barang_id);

-- ---------------------------------------------------------------------
-- 7. Trigger updated_at
-- ---------------------------------------------------------------------
create or replace function set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger barang_set_updated_at
before update on barang
for each row execute function set_updated_at();

-- ---------------------------------------------------------------------
-- 8. Fungsi ambil_barang (FR-14)
-- Mengisi data pengambil + mengubah status ke 'diambil' + mencatat log
-- dalam satu transaksi. Status hanya bisa berubah jika data pengambil terisi.
-- Dipanggil dari backend: supabase.rpc('ambil_barang', {...})
-- ---------------------------------------------------------------------
create or replace function ambil_barang(
  p_barang_id       text,
  p_nama_pengambil  text,
  p_no_telp         text,
  p_jenis_identitas jenis_identitas,
  p_petugas_id      bigint
)
returns void
language plpgsql
as $$
declare
  v_status status_barang;
begin
  select status into v_status
  from barang
  where id = p_barang_id
  for update;

  if not found then
    raise exception 'Barang % tidak ditemukan', p_barang_id;
  end if;

  if v_status <> 'ditemukan' then
    raise exception 'Barang % berstatus %, hanya barang Ditemukan yang bisa diambil', p_barang_id, v_status;
  end if;

  insert into pengambilan (barang_id, nama_pengambil, no_telp, jenis_identitas, petugas_id)
  values (p_barang_id, p_nama_pengambil, p_no_telp, p_jenis_identitas, p_petugas_id);

  update barang set status = 'diambil' where id = p_barang_id;

  insert into status_log (barang_id, status_lama, status_baru, petugas_id)
  values (p_barang_id, v_status, 'diambil', p_petugas_id);
end;
$$;

-- ---------------------------------------------------------------------
-- 9. View dashboard publik (FR-15, FR-16)
-- Hanya Ditemukan + Dicari, tanpa nama/telepon pelapor dan identitas petugas.
-- ---------------------------------------------------------------------
create view dashboard_barang as
select
  id,
  status,
  nama_barang,
  deskripsi,
  foto,
  lokasi_ditemukan,
  tanggal_ditemukan,
  created_at
from barang
where status in ('ditemukan', 'dicari');

-- ---------------------------------------------------------------------
-- 10. Keamanan (RLS)
-- Login memakai NIM + PIC dari tabel sendiri (bukan Supabase Auth), sehingga
-- auth.uid() tidak tersedia. Maka:
--  - RLS diaktifkan di semua tabel TANPA policy -> anon/authenticated ditolak.
--  - Akses tabel hanya lewat backend (service_role key), dan backend wajib
--    memfilter data per pengguna (FR-04).
--  - Dashboard publik dibaca lewat view dashboard_barang (view dijalankan
--    dengan hak pemilik, sehingga tidak terblokir RLS).
-- JANGAN taruh service_role key di kode frontend.
-- ---------------------------------------------------------------------
alter table admins      enable row level security;
alter table dummy_user  enable row level security;
alter table barang      enable row level security;
alter table pengambilan enable row level security;
alter table status_log  enable row level security;

revoke all on dashboard_barang from public;
grant select on dashboard_barang to anon, authenticated;

-- ---------------------------------------------------------------------
-- 11. (Opsional) Data contoh. Hapus tanda komentar untuk mencoba.
-- Di Supabase, pgcrypto ada di schema "extensions".
-- ---------------------------------------------------------------------
-- create extension if not exists pgcrypto with schema extensions;
--
-- insert into admins (username, nama, no_telp, password_hash)
-- values ('admin1', 'Petugas Satu', '081234567890', extensions.crypt('admin123', extensions.gen_salt('bf')));
--
-- insert into dummy_user (nama, nim, password_hash)
-- values ('Budi Santoso', '202110370311001', extensions.crypt('123456', extensions.gen_salt('bf'))),
--        ('Siti Aminah',  '202110370311002', extensions.crypt('123456', extensions.gen_salt('bf')));
