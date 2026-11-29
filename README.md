# Temu.in — Centralized Campus Lost-and-Found Platform

Platform web terpusat untuk pelaporan barang hilang/temuan dan verifikasi fisik oleh petugas keamanan kampus di lingkungan Universitas Muhammadiyah Malang (UMM).

> **Catatan untuk Anggota Tim:** Sebelum mulai menulis kode, wajib membaca aturan penamaan variabel, pembagian wilayah kerja, dan alur Git di file **[CONTRIBUTING.md](./CONTRIBUTING.md)**.

---

## 1. Pembagian Wilayah Kerja Tim (Timprove)

| Anggota Tim                 | Peran                             | Folder Tanggung Jawab              | Cabang Git Utama |
| :-------------------------- | :-------------------------------- | :--------------------------------- | :--------------- |
| **Excl Radit Pratama**      | Project Manager, Team Leader & QA | Seluruh repo (Review PR & Testing) | `dev` / `main`   |
| **Abdullah Azzam Rabbani**  | Frontend Developer                | `frontend/`                        | `feat/frontend`  |
| **Muhammad Gibran Assagaf** | Backend Developer                 | `backend/`                         | `feat/backend`   |
| **Mohamad Izza Asidiqi**    | Database Engineer & QA            | `database/`                        | `feat/database`  |

---

## 2. Tech Stack & Port Lokal

- **Frontend:** React (Vite) — `http://localhost:5173`
- **Backend:** Node.js + Express REST API — `http://localhost:5000`
- **Database:** Supabase (PostgreSQL) + Supabase Storage untuk foto
- **Batasan Teknis:** Tidak menggunakan model atau API AI apa pun di dalam aplikasi.

> **Keamanan:** Login memakai tabel sendiri (bukan Supabase Auth). Semua tabel dan view admin hanya diakses lewat backend memakai `service_role` key. **Jangan pernah menaruh `service_role` key di kode frontend.** Backend wajib memfilter data per pengguna (mahasiswa hanya boleh melihat laporannya sendiri).

---

## 3. Struktur Folder & Daftar Nama File Resmi

```text
Temu-In/
├── frontend/
│   └── src/
│       ├── components/
│       │   ├── Navbar.jsx
│       │   ├── ItemCard.jsx
│       │   ├── StatusBadge.jsx
│       │   └── ConfirmDialog.jsx            # Pop up konfirmasi (Publikasikan, Tolak, Hapus, dll.)
│       ├── pages/
│       │   ├── LoginPage.jsx
│       │   ├── PublicDashboardPage.jsx      # Beranda: barang Ditemukan & Dicari
│       │   ├── ReportFormPage.jsx           # Form lapor barang ditemukan / hilang (user)
│       │   ├── MyReportsPage.jsx            # Laporan Saya
│       │   ├── AdminDashboardPage.jsx       # Dashboard Admin: daftar Ditemukan + Hilang
│       │   ├── AdminItemDetailPage.jsx      # Detail barang: ubah status / Hapus / Buat Laporan Diambil
│       │   ├── AdminManageReportsPage.jsx   # Kelola Laporan: laporan Pending (Publikasikan / Tolak)
│       │   ├── AdminClaimFormPage.jsx       # Form Buat Laporan Barang Diambil (termasuk NIM)
│       │   ├── AdminClaimedItemsPage.jsx    # Barang Diambil: daftar + detail
│       │   ├── AdminCreateReportPage.jsx    # Tambah Laporan langsung oleh petugas (barang diserahkan langsung)
│       │   └── AdminStatusLogPage.jsx       # Status Log
│       ├── services/
│       │   └── api.js
│       └── App.jsx
│
├── backend/
│   ├── src/
│   │   ├── config/
│   │   │   └── db.js                        # Klien Supabase (service_role)
│   │   ├── controllers/
│   │   │   ├── authController.js
│   │   │   ├── reportController.js          # Endpoint pengguna
│   │   │   └── adminController.js           # Endpoint petugas
│   │   ├── middlewares/
│   │   │   ├── authMiddleware.js            # Validasi JWT & cek role (user vs admin)
│   │   │   └── uploadMiddleware.js          # Validasi foto JPG/PNG/WEBP maks. 2 MB (multer)
│   │   ├── routes/
│   │   │   ├── authRoutes.js
│   │   │   ├── reportRoutes.js
│   │   │   └── adminRoutes.js
│   │   ├── jobs/
│   │   │   └── expiryJob.js                 # Cron: panggil expire_pending_reports()
│   │   └── server.js
│   ├── .env.example
│   └── package.json
│
├── database/
│   └── schema.sql                           # Skema Supabase / PostgreSQL
├── CONTRIBUTING.md
├── .gitignore
└── README.md
```

---

## 4. Skema Database (Supabase / PostgreSQL)

Jalankan `database/schema.sql` di Supabase: **SQL Editor → New query → paste → Run**. Jika sebelumnya sudah menjalankan versi lama, jalankan blok RESET (di bagian atas file) terlebih dahulu. Blok RESET menghapus semua data.

### Tabel

| Tabel         | Fungsi                                                                               |
| :------------ | :----------------------------------------------------------------------------------- |
| `admins`      | Akun petugas (`username`, `name`, `phone`, `password_hash`)                          |
| `dummy_users` | Mahasiswa tiruan sebagai pengganti data kampus asli (`name`, `nim`, `password_hash`) |
| `items`       | Laporan ditemukan + hilang dalam satu tabel. ID tetap sama walau status berubah      |
| `handovers`   | Satu baris per barang yang diambil (data pengambil, NIM, foto KTM/KTP opsional)      |
| `status_logs` | Jejak audit semua perubahan status                                                   |

### ID Barang

Format `TM-<2 digit tahun><nomor urut min. 3 digit>`, misalnya `TM-26001`. Dibuat otomatis dan tidak pernah berubah.

### Status

| Status     | Label UI          | Arti                                                                                    |
| :--------- | :---------------- | :-------------------------------------------------------------------------------------- |
| `pending`  | Menunggu          | Menunggu verifikasi petugas, belum tampil di halaman publik                             |
| `found`    | Ditemukan         | Barang temuan sudah dipublikasikan                                                      |
| `lost`     | Hilang / Dicari   | Laporan kehilangan sudah dipublikasikan                                                 |
| `claimed`  | Diambil           | Sudah diserahkan ke pemilik                                                             |
| `expired`  | Kedaluwarsa       | Laporan temuan yang `pending` lebih dari 7 hari (otomatis)                              |
| `rejected` | Ditolak / Dihapus | Ditolak saat `pending`, atau dihapus petugas dari dashboard. Hanya tampil di Status Log |

### Alur Status

```text
                      ┌── Publikasikan ──► found ──┬── Buat Laporan Diambil ──► claimed
 pending ─────────────┤                            └── Hapus ───────────────► rejected
 (laporan user)       ├── Publikasikan ──► lost  ──┬── Ubah ke Ditemukan ──► found
                      │                            └── Hapus ───────────────► rejected
                      ├── Tolak ──────────► rejected
                      └── > 7 hari (khusus temuan) ► expired

 Tambah Laporan oleh petugas (barang diserahkan langsung) ──► found
```

### Fungsi Status (dipanggil lewat `supabase.rpc(...)`)

Setiap fungsi berjalan dalam satu transaksi dan otomatis menulis `status_logs`.

| Fungsi                    | Perubahan                             | Dipakai oleh                                          |
| :------------------------ | :------------------------------------ | :---------------------------------------------------- |
| `publish_item`            | `pending` → `found` / `lost`          | Tombol **Publikasikan** (dengan pop up konfirmasi)    |
| `reject_item`             | `pending` → `rejected`                | Tombol **Tolak** di Kelola Laporan                    |
| `remove_item`             | `found` / `lost` → `rejected`         | Tombol **Hapus** di detail barang (dengan konfirmasi) |
| `mark_item_found`         | `lost` → `found`                      | Tombol ubah status di detail barang                   |
| `claim_item`              | `found` → `claimed` + isi `handovers` | Form **Buat Laporan Barang Diambil**                  |
| `admin_create_found_item` | Membuat barang baru langsung `found`  | Halaman **Tambah Laporan** petugas                    |
| `expire_pending_reports`  | `pending` → `expired` (> 7 hari)      | Cron harian                                           |

### View

| View                  | Dipakai oleh                                                                                  |
| :-------------------- | :-------------------------------------------------------------------------------------------- |
| `dashboard_items`     | Beranda pengguna (satu-satunya view yang boleh dibaca anon/authenticated)                     |
| `admin_items`         | Dashboard Admin, Kelola Laporan, detail barang. Pelapor tampil "Petugas" bila diinput petugas |
| `admin_claimed_items` | Halaman Barang Diambil                                                                        |
| `admin_status_logs`   | Halaman Status Log (termasuk rejected & expired)                                              |

---

## 5. Aturan Bisnis

1. **Konfirmasi:** **Publikasikan**, **Tolak**, dan **Hapus** wajib menampilkan pop up konfirmasi sebelum memanggil API.
2. **Hapus barang:** Barang berstatus `found` / `lost` yang sudah terlalu lama atau tidak relevan dihapus dari dashboard dengan status `rejected`, **bukan** `claimed`, karena tidak ada yang mengambilnya. Datanya tetap tersimpan dan terlihat di Status Log. Barang `claimed` tidak bisa dihapus.
3. **Barang diambil:** Petugas mengisi nama, **NIM**, nomor telepon pengambil, dan foto KTM/KTP (opsional, karena barangnya bisa berupa KTM/KTP itu sendiri). NIM wajib diisi. Untuk pengambil tanpa NIM (mis. pemegang KTP), isi `-`.
4. **Tambah laporan oleh petugas:** Untuk barang yang langsung diserahkan ke petugas tanpa laporan di web. Petugas membuat laporan dari tombol **Buat laporan** di Dashboard Admin. Barang langsung berstatus `found` tanpa verifikasi.
   - Formulir ini **hanya untuk barang ditemukan**. Laporan hilang membutuhkan akun mahasiswa sebagai pemilik, sehingga pilihan "Barang hilang" tidak boleh muncul di form petugas (dijaga juga oleh constraint database).
   - Kolom Pelapor tampil sebagai **Petugas**, NIM dan telepon tampil `-`.
5. **Kedaluwarsa:** Laporan temuan berstatus `pending` lebih dari 7 hari menjadi `expired` otomatis. Laporan hilang tidak terpengaruh.
6. **Foto:** Maks. 3 foto per barang, tiap file maks. 2 MB, format JPG/PNG/WEBP. Divalidasi backend, disimpan di Supabase Storage.

---

## 6. Kontrak REST API

Semua respon memakai format:

```json
{
  "success": true,
  "message": "Pesan penjelasan singkat",
  "data": {}
}
```

### Auth

| Method | Endpoint          | Keterangan                                              |
| :----- | :---------------- | :------------------------------------------------------ |
| POST   | `/api/auth/login` | Login (NIM atau username + password), mengembalikan JWT |

### Pengguna (role mahasiswa)

| Method | Endpoint              | Keterangan                                              |
| :----- | :-------------------- | :------------------------------------------------------ |
| GET    | `/api/reports/public` | Daftar dari `dashboard_items` (Ditemukan + Dicari)      |
| GET    | `/api/reports/my`     | Laporan milik pengguna yang login (termasuk `pending`)  |
| POST   | `/api/reports`        | Kirim laporan baru (ID otomatis, status awal `pending`) |

### Admin (role petugas)

| Method | Endpoint                       | Keterangan                                                                                             | Fungsi DB                  |
| :----- | :----------------------------- | :----------------------------------------------------------------------------------------------------- | :------------------------- |
| GET    | `/api/admin/items`             | Dashboard Admin: `found` + `lost` (query `?type=`, `?q=`, paginasi)                                    | view `admin_items`         |
| GET    | `/api/admin/items/:id`         | Detail barang                                                                                          | view `admin_items`         |
| GET    | `/api/admin/pending`           | Kelola Laporan: laporan `pending`                                                                      | view `admin_items`         |
| POST   | `/api/admin/items`             | **Tambah Laporan** langsung oleh petugas (multipart, foto opsional)                                    | `admin_create_found_item`  |
| PATCH  | `/api/admin/items/:id/publish` | Publikasikan                                                                                           | `publish_item`             |
| PATCH  | `/api/admin/items/:id/reject`  | Tolak laporan `pending`                                                                                | `reject_item`              |
| PATCH  | `/api/admin/items/:id/found`   | Ubah `lost` → `found`                                                                                  | `mark_item_found`          |
| DELETE | `/api/admin/items/:id`         | Hapus dari dashboard (`found`/`lost` → `rejected`)                                                     | `remove_item`              |
| POST   | `/api/admin/items/:id/claim`   | Buat Laporan Barang Diambil (`claimant_name`, `claimant_nim`, `claimant_phone`, foto KTM/KTP opsional) | `claim_item`               |
| GET    | `/api/admin/claimed`           | Daftar Barang Diambil                                                                                  | view `admin_claimed_items` |
| GET    | `/api/admin/claimed/:id`       | Detail Barang Diambil                                                                                  | view `admin_claimed_items` |
| GET    | `/api/admin/status-logs`       | Status Log                                                                                             | view `admin_status_logs`   |

Catatan: `DELETE` di atas adalah penghapusan **logis** (status menjadi `rejected`), bukan menghapus baris dari database.

---

## 7. Halaman Frontend

**Pengguna:** Beranda, Buat Laporan, Laporan Saya.

**Admin:**

| Menu / Halaman         | Isi                                                                                                       |
| :--------------------- | :-------------------------------------------------------------------------------------------------------- |
| Dashboard Admin        | Tabel laporan terbaru (Ditemukan + Hilang), pencarian, filter; tombol **Status Log** dan **Buat laporan** |
| Detail barang          | Ubah status (Hilang → Ditemukan), **Hapus** (konfirmasi), **Buat Laporan Barang Diambil**                 |
| Kelola Laporan         | Laporan `pending`: **Publikasikan** (konfirmasi) dan **Tolak** (konfirmasi)                               |
| Barang Diambil         | Daftar + detail barang yang sudah diambil                                                                 |
| Buat Laporan (petugas) | Form khusus **barang ditemukan** (tanpa pilihan "Barang hilang"). Tanggal & jam terisi otomatis           |
| Status Log             | Seluruh riwayat perubahan status, termasuk `rejected` dan `expired`                                       |

---

## 8. Cara Menjalankan di Laptop (Setup Awal)

```bash
# 1. Clone repository
git clone https://github.com/hran07/Temu-In.git
cd Temu-In

# 2. Siapkan database
#    Buka Supabase -> SQL Editor -> jalankan isi database/schema.sql
#    (opsional: aktifkan blok sample data di bagian 11 file tersebut)
#    Buat bucket Storage untuk foto barang dan foto KTM/KTP.

# 3. Jalankan Backend
cd backend
npm install
cp .env.example .env   # isi dengan kredensial Supabase & JWT_SECRET
npm run dev

# 4. Jalankan Frontend (terminal baru)
cd frontend
npm install
npm run dev
```

### Contoh `.env` backend

```env
PORT=5000
SUPABASE_URL=https://xxxxx.supabase.co
SUPABASE_SERVICE_ROLE_KEY=isi_service_role_key   # RAHASIA, hanya untuk backend
JWT_SECRET=isi_teks_rahasia_bebas
```
