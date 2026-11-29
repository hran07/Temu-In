# Temu.in — Centralized Campus Lost-and-Found Platform

Platform web terpusat untuk pelaporan barang hilang dan ditemukan serta pengelolaan penyerahan barang oleh petugas keamanan kampus di lingkungan Universitas Muhammadiyah Malang (UMM).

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
- **Database:** Supabase (PostgreSQL).
- **File Storage:** Supabase Storage untuk foto barang dan foto identitas pengambil.
- **Authentication:** JWT (JSON Web Token).
- **Scheduled Task:** Node-cron atau Supabase pg_cron untuk kedaluwarsa laporan.

**Batasan Teknis:** Tidak menggunakan model atau API AI apa pun di dalam aplikasi.

> **Keamanan:** Login menggunakan tabel sendiri (`admins` dan `dummy_users`), bukan Supabase Auth. Seluruh akses database dan view dilakukan melalui backend menggunakan `service_role` key. Jangan pernah menaruh `service_role` key di frontend. Backend wajib memvalidasi JWT, memeriksa role, dan memfilter laporan berdasarkan pengguna yang sedang login.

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
│       │   └── ConfirmDialog.jsx
│       │
│       ├── pages/
│       │   ├── LoginPage.jsx
│       │   ├── PublicDashboardPage.jsx
│       │   ├── ReportFormPage.jsx
│       │   ├── MyReportsPage.jsx
│       │   ├── AdminDashboardPage.jsx
│       │   ├── AdminItemDetailPage.jsx
│       │   ├── AdminManageReportsPage.jsx
│       │   ├── AdminClaimFormPage.jsx
│       │   ├── AdminClaimedItemsPage.jsx
│       │   ├── AdminCreateReportPage.jsx
│       │   └── AdminStatusLogPage.jsx
│       │
│       ├── services/
│       │   └── api.js
│       │
│       └── App.jsx
│
├── backend/
│   ├── src/
│   │   ├── config/
│   │   │   └── db.js
│   │   │
│   │   ├── controllers/
│   │   │   ├── authController.js
│   │   │   ├── reportController.js
│   │   │   └── adminController.js
│   │   │
│   │   ├── middlewares/
│   │   │   ├── authMiddleware.js
│   │   │   └── uploadMiddleware.js
│   │   │
│   │   ├── routes/
│   │   │   ├── authRoutes.js
│   │   │   ├── reportRoutes.js
│   │   │   └── adminRoutes.js
│   │   │
│   │   ├── jobs/
│   │   │   └── expiryJob.js
│   │   │
│   │   └── server.js
│   │
│   ├── .env.example
│   └── package.json
│
├── database/
│   └── schema.sql
│
├── CONTRIBUTING.md
├── .gitignore
└── README.md
```

**Keterangan:**

- `ConfirmDialog.jsx` digunakan untuk pop-up konfirmasi tindakan seperti Publikasikan, Tolak, dan Hapus.
- `AdminCreateReportPage.jsx` digunakan petugas untuk memasukkan laporan barang yang diserahkan atau dilaporkan langsung ke pusat.
- `AdminClaimFormPage.jsx` merupakan form pencatatan penyerahan barang kepada pengambil.
- `expiryJob.js` menjalankan pemeriksaan laporan yang sudah melewati batas waktu.

---

## 4. Skema Database (Supabase / PostgreSQL)

Jalankan `database/schema.sql` melalui:

**Supabase → SQL Editor → New query → Paste → Run**

> **Catatan:** Script `schema.sql` ditujukan untuk instalasi database baru (_fresh database installation_). Jika ingin membangun ulang database dari awal, hapus terlebih dahulu tabel, view, fungsi, sequence, dan enum type yang sudah ada di skema `public`.

### 4.1. Tabel Database

| Tabel         | Fungsi                                                                                                     |
| :------------ | :--------------------------------------------------------------------------------------------------------- |
| `admins`      | Menyimpan akun petugas, username, nama, nomor telepon, dan password hash.                                  |
| `dummy_users` | Menyimpan data mahasiswa tiruan sebagai pengganti data kampus asli, termasuk nama, NIM, dan password hash. |
| `items`       | Menyimpan seluruh laporan barang ditemukan dan hilang.                                                     |
| `handovers`   | Menyimpan informasi pengambil dan proses penyerahan barang.                                                |
| `status_logs` | Menyimpan seluruh riwayat perubahan status, termasuk alasan perubahan atau penghapusan.                    |

### 4.2. Relasi Pengguna dengan Laporan

- `owner_id` merupakan foreign key yang mengarah ke `dummy_users.id`, untuk mahasiswa yang membuat laporan barang hilang.
- `finder_id` merupakan foreign key yang mengarah ke `dummy_users.id`, untuk mahasiswa yang membuat laporan barang ditemukan.
- `created_by_admin_id` merupakan foreign key yang mengarah ke `admins.id`, untuk laporan yang dimasukkan langsung oleh petugas.

Nama dan NIM mahasiswa tetap tersimpan dalam `dummy_users`, sedangkan `owner_id` dan `finder_id` menyimpan ID mahasiswa tersebut sebagai relasi.

Untuk laporan yang dimasukkan langsung oleh petugas, identitas pelapor dan kontaknya disimpan pada data laporan. Laporan tersebut tidak harus memiliki relasi akun mahasiswa.

### 4.3. ID Barang

Format ID:

`TM-<2 digit tahun><nomor urut minimal 3 digit>`

Contoh:

- `TM-26001`
- `TM-26002`
- `TM-26003`

ID dibuat otomatis oleh database dan tidak berubah meskipun status barang berubah berkali-kali.

### 4.4. Status Barang

| Status     | Label UI          | Keterangan                                                    |
| :--------- | :---------------- | :------------------------------------------------------------ |
| `pending`  | Menunggu          | Laporan baru dari mahasiswa yang menunggu verifikasi petugas. |
| `found`    | Ditemukan         | Barang ditemukan dan sudah dipublikasikan.                    |
| `lost`     | Hilang / Dicari   | Laporan kehilangan sudah dipublikasikan.                      |
| `claimed`  | Diambil           | Barang sudah diserahkan kepada pengambil.                     |
| `expired`  | Kedaluwarsa       | Laporan pending yang tidak diproses lebih dari 7 hari.        |
| `rejected` | Ditolak / Dihapus | Laporan ditolak petugas atau barang dihapus dari dashboard.   |

**Catatan:**

- `report_type` menyimpan jenis laporan awal (`found` atau `lost`).
- `status` menyimpan kondisi barang saat ini.
- `report_type` tidak perlu berubah ketika status barang berubah.

### 4.5. Alur Status

```text
LAPORAN MAHASISWA
│
├── Laporan Barang Ditemukan
│   └── pending
│       ├── Publikasikan (publish_item) → found
│       │   ├── Buat Laporan Barang Diambil (claim_item) → claimed
│       │   ├── Ubah ke Hilang (mark_item_lost) → lost
│       │   └── Hapus (remove_item) → rejected
│       │
│       ├── Tolak (reject_item) → rejected
│       └── Lebih dari 7 hari (expire_pending_reports) → expired
│
└── Laporan Barang Hilang
    └── pending
        ├── Publikasikan (publish_item) → lost
        │   ├── Ubah ke Ditemukan (mark_item_found) → found
        │   │   ├── Buat Laporan Barang Diambil (claim_item) → claimed
        │   │   └── Ubah ke Hilang (mark_item_lost) → lost
        │   │
        │   └── Hapus (remove_item) → rejected
        │
        ├── Tolak (reject_item) → rejected
        └── Lebih dari 7 hari (expire_pending_reports) → expired


LAPORAN LANGSUNG OLEH PETUGAS (admin_create_item)
│
├── Barang Ditemukan → found
│   ├── Dapat diserahkan (claim_item) → claimed
│   └── Dapat diubah ke lost (mark_item_lost) → lost
│
└── Barang Hilang → lost
    └── Dapat diubah ke found (mark_item_found) → found → claimed
```

**Ketentuan penting:**

- Barang berstatus `lost` tidak dapat langsung diubah menjadi `claimed`.
- Barang harus berstatus `found` terlebih dahulu (`mark_item_found`).
- Barang berstatus `found` dan `lost` dapat diubah satu sama lain melalui tindakan petugas (`mark_item_found` dan `mark_item_lost`).
- Barang berstatus `claimed`, `rejected`, dan `expired` tidak dapat diproses kembali melalui alur normal.
- Mahasiswa dapat membuat laporan baru apabila laporan sebelumnya sudah `rejected` atau `expired`.

### 4.6. Fungsi Database (RPC)

Seluruh fungsi berikut dipanggil melalui backend menggunakan `supabase.rpc()`.

| Fungsi                   | Perubahan / Fungsi            | Keterangan                                                                   |
| :----------------------- | :---------------------------- | :--------------------------------------------------------------------------- |
| `publish_item`           | `pending` → `found` / `lost`  | Memublikasikan laporan setelah konfirmasi petugas.                           |
| `reject_item`            | `pending` → `rejected`        | Menolak laporan mahasiswa.                                                   |
| `remove_item`            | `found` / `lost` → `rejected` | Menghapus barang dari dashboard dengan menyimpan alasan wajib.               |
| `mark_item_found`        | `lost` → `found`              | Mengubah status barang yang sudah dipublikasikan menjadi ditemukan.          |
| `mark_item_lost`         | `found` → `lost`              | Mengubah status barang yang sudah dipublikasikan menjadi hilang / dicari.    |
| `claim_item`             | `found` → `claimed`           | Mencatat data pengambil dan penyerahan barang dalam satu transaksi.          |
| `admin_create_item`      | Membuat `found` / `lost`      | Membuat laporan langsung oleh petugas tanpa proses pending.                  |
| `expire_pending_reports` | `pending` → `expired`         | Mengubah laporan pending yang berumur lebih dari 7 hari menjadi kedaluwarsa. |

Setiap perubahan status otomatis menghasilkan catatan pada `status_logs`.

Alasan penghapusan disimpan sebagai bagian dari riwayat perubahan status (`status_logs.change_reason` dan `items.rejection_reason`), bukan dengan menghapus baris barang dari database.

### 4.7. View Database

| View                  | Fungsi                                                                                             |
| :-------------------- | :------------------------------------------------------------------------------------------------- |
| `dashboard_items`     | Menampilkan barang `found` dan `lost` untuk dashboard publik tanpa data pribadi pelapor.           |
| `admin_items`         | Menampilkan informasi barang untuk Dashboard Admin dan Kelola Laporan, termasuk identitas pelapor. |
| `user_reports`        | Menampilkan seluruh riwayat laporan milik mahasiswa beserta alasan perubahan status terakhirnya.   |
| `admin_claimed_items` | Menampilkan barang yang sudah diserahkan beserta identitas pengambil dan petugas.                  |
| `admin_status_logs`   | Menampilkan seluruh riwayat perubahan status, termasuk `rejected` dan `expired`.                   |

---

## 5. Aturan Bisnis

### 5.1. Login

- Satu halaman login digunakan untuk dua peran.
- Backend mencari username pada tabel `admins` terlebih dahulu.
- Jika tidak ditemukan, backend mencari NIM pada tabel `dummy_users`.
- Password diverifikasi menggunakan password hash.
- Jika berhasil, backend membuat JWT yang berisi identitas dan role pengguna.
- Admin diarahkan ke Dashboard Admin.
- Student diarahkan ke Beranda Publik.

### 5.2. Pembuatan Laporan oleh Mahasiswa

Mahasiswa dapat membuat dua jenis laporan:

1. Barang Ditemukan (`found`).
2. Barang Hilang (`lost`).

Form laporan meliputi:

- Nama barang.
- Tanggal dan jam kejadian (otomatis, tetapi dapat diubah).
- Lokasi.
- Deskripsi barang.
- Kontak pelapor.
- Foto barang.

Ketentuan:

- Maksimal 3 foto barang.
- Maksimal 2 MB per foto.
- Format JPG, PNG, atau WEBP.
- Foto disimpan di Supabase Storage.
- Nama pelapor berasal dari akun yang sedang login.
- `owner_id` diisi untuk laporan hilang.
- `finder_id` diisi untuk laporan ditemukan.
- Status awal adalah `pending`.

Setelah laporan dikirim, mahasiswa diarahkan ke Detail Laporan Saya.

Laporan belum muncul di Dashboard Publik atau Dashboard Admin sampai diverifikasi dan dipublikasikan petugas.

### 5.3. Verifikasi Laporan

Petugas membuka menu Kelola Laporan untuk melihat seluruh laporan `pending`.

Terdapat dua tindakan:

**Publikasikan**

- Wajib menampilkan pop-up konfirmasi.
- Laporan ditemukan berubah menjadi `found`.
- Laporan hilang berubah menjadi `lost`.
- `published_at` terisi otomatis.
- Perubahan dicatat dalam Status Log.
- Laporan mulai muncul di Dashboard Publik dan Dashboard Admin.

**Tolak**

- Wajib menampilkan pop-up konfirmasi.
- Status berubah menjadi `rejected`.
- Data laporan tidak dihapus.
- Laporan yang ditolak tetap dapat dilihat oleh pembuatnya di Laporan Saya.
- Perubahan dicatat dalam Status Log.

### 5.4. Dashboard Publik

Dashboard Publik menampilkan barang dari view `dashboard_items`.

Fitur:

- Pencarian nama barang.
- Filter Semua.
- Filter Ditemukan.
- Filter Dicari.

Informasi kartu:

- Foto barang.
- Nama barang.
- Lokasi.
- Waktu kejadian.
- ID barang.
- Waktu publikasi.

Informasi pribadi pelapor tidak boleh ditampilkan kepada publik.

### 5.5. Laporan Saya

Halaman ini mengambil data dari view `user_reports` dan hanya menampilkan laporan yang dibuat oleh mahasiswa yang sedang login.

Backend memfilter berdasarkan `owner_id` atau `finder_id` sesuai identitas pada JWT.

Laporan yang masih tersimpan sebagai riwayat milik mahasiswa dapat mencakup:

- `pending`
- `found`
- `lost`
- `claimed`
- `rejected`
- `expired`

Detail laporan menampilkan informasi barang dan alasan perubahan status terakhir (`latest_status_reason` / `rejection_reason`).

Khusus laporan `rejected`, mahasiswa tetap dapat melihat laporan yang dibuatnya meskipun laporan tersebut sudah tidak ditampilkan pada dashboard publik.

Laporan `expired` juga tetap menjadi riwayat, sehingga mahasiswa dapat membuat laporan baru jika masih diperlukan.

### 5.6. Dashboard Admin

Menampilkan seluruh barang dengan status `found` dan `lost`.

Fitur:

- Pencarian.
- Filter Semua / Ditemukan / Hilang.
- Paginasi.
- Tombol Status Log.
- Tombol Tambah Laporan.

Detail barang menampilkan:

- Nama barang.
- Foto barang.
- Nama pelapor.
- NIM pelapor jika tersedia.
- Nomor telepon.
- Deskripsi.
- Lokasi.
- Tanggal dan jam kejadian.
- Waktu publikasi.

Tindakan petugas:

**Ubah Status**

- `found` dapat diubah menjadi `lost` (`mark_item_lost`).
- `lost` dapat diubah menjadi `found` (`mark_item_found`).
- `lost` tidak dapat langsung diubah menjadi `claimed`.

**Hapus**

- Wajib menampilkan pop-up konfirmasi.
- Petugas wajib memberikan alasan penghapusan.
- Status berubah menjadi `rejected` (`remove_item`).
- Alasan disimpan di `items.rejection_reason` dan `status_logs.change_reason`.
- Data barang tetap berada di database.
- Barang tidak lagi muncul di Dashboard Publik maupun Dashboard Admin.

Penghapusan ini merupakan penghapusan logis, bukan penghapusan permanen.

### 5.7. Buat Laporan Barang Diambil

Dapat dibuka dari Detail Barang pada Dashboard Admin apabila barang berstatus `found`.

Petugas mengisi:

- Nama Pengambil (wajib).
- NIM Pengambil (wajib).
- Nomor Telepon Pengambil (wajib).
- Foto KTM/KTP (opsional, maksimal 1 foto).

NIM dimasukkan secara manual oleh petugas dan tidak harus berasal dari `dummy_users`, karena pengambil dapat berasal dari pihak yang tidak memiliki akun aplikasi.

Jika pengambil tidak memiliki NIM, gunakan tanda `-`.

Foto KTM/KTP boleh dikosongkan, misalnya apabila barang yang ditemukan memang merupakan KTM atau KTP.

Ketika formulir dikirim, backend memanggil `claim_item` dalam satu transaksi untuk:

1. Menyimpan informasi pengambil ke tabel `handovers`.
2. Menyimpan petugas yang menyerahkan barang.
3. Mengisi waktu penyerahan secara otomatis.
4. Mengubah status barang menjadi `claimed`.
5. Menambahkan catatan perubahan status.

Barang kemudian berpindah dari Dashboard Admin ke menu Barang Diambil.

### 5.8. Barang Diambil

Menampilkan seluruh barang yang sudah berhasil diserahkan kepada pengambil melalui view `admin_claimed_items`.

Informasi daftar dan detail:

| Informasi           | Sumber Data                                |
| :------------------ | :----------------------------------------- |
| Nama Barang         | `items.item_name`                          |
| ID Barang           | `items.id`                                 |
| Nama Pengambil      | `handovers.claimant_name`                  |
| NIM                 | `handovers.claimant_nim`                   |
| Nomor Telepon       | `handovers.claimant_phone`                 |
| Deskripsi Barang    | `items.description`                        |
| Tanggal Pengambilan | `handovers.handed_over_at`                 |
| Petugas             | `admins.name` melalui `handovers.admin_id` |
| Foto KTM/KTP        | `handovers.id_photo_url`                   |

**Catatan:** Bagian Identitas pada tampilan detail merujuk pada deskripsi barang, sedangkan nama, NIM, dan nomor telepon merupakan informasi pengambil yang terpisah.

### 5.9. Tambah Laporan Langsung oleh Petugas

Petugas dapat membuat laporan langsung melalui tombol **Tambah Laporan** pada Dashboard Admin.

Fitur ini digunakan ketika seseorang:

- Menyerahkan barang temuan langsung kepada petugas.
- Melaporkan kehilangan barang langsung ke pusat tanpa menggunakan website.

Form menyediakan pilihan:

- Barang Ditemukan (`found`).
- Barang Hilang (`lost`).

Informasi yang diinput:

- Jenis laporan.
- Nama barang.
- Tanggal dan jam kejadian.
- Lokasi.
- Deskripsi.
- Identitas dan kontak pelapor sesuai data yang tersedia (kirim `null` jika dikosongkan).
- Foto barang (maksimal 3 foto).

Ketentuan:

- Laporan langsung dibuat oleh petugas yang sedang login melalui RPC `admin_create_item`.
- Tidak melewati proses `pending` atau verifikasi ulang.
- Barang ditemukan langsung berstatus `found`.
- Barang hilang langsung berstatus `lost`.
- `created_by_admin_id` menyimpan ID petugas pembuat.
- Data pelapor tetap disimpan jika tersedia.
- Laporan tidak masuk ke Laporan Saya milik mahasiswa karena dibuat melalui akun petugas (`owner_id` dan `finder_id` bernilai `NULL`).
- Pembuatan laporan langsung dicatat pada Status Log melalui trigger database.

### 5.10. Kedaluwarsa Otomatis

Sistem menjalankan pemeriksaan laporan satu kali sehari menggunakan Node-cron atau Supabase pg_cron.

Fungsi yang dipanggil:

`expire_pending_reports()`

Ketentuan:

- Laporan ditemukan yang masih `pending` lebih dari 7 hari menjadi `expired`.
- Laporan hilang yang masih `pending` lebih dari 7 hari juga menjadi `expired`.
- Kedua jenis laporan tidak dihapus dari database.
- Perubahan status dicatat di Status Log dengan alasan otomatis `'Tidak diproses dalam 7 hari'`.
- Pengubah status ditampilkan sebagai **Sistem**.
- Mahasiswa tetap dapat melihat riwayat laporan miliknya.
- Mahasiswa dapat membuat laporan baru apabila laporan sebelumnya sudah kedaluwarsa.

Kedaluwarsa digunakan untuk menangani laporan yang tidak diproses petugas dalam batas waktu yang ditentukan.

### 5.11. Status Log

Status Log dapat dibuka dari Dashboard Admin melalui view `admin_status_logs`.

Menampilkan:

- ID barang.
- Nama barang.
- Status lama.
- Status baru.
- Alasan perubahan jika tersedia.
- Nama pihak yang melakukan perubahan.
- Waktu perubahan.

Identitas pengubah:

- Nama petugas jika perubahan dilakukan admin.
- `Pengguna` jika laporan dibuat mahasiswa.
- `Sistem` jika perubahan dilakukan otomatis oleh sistem.

Termasuk riwayat:

- Pembuatan laporan.
- Publikasi.
- Penolakan.
- Perubahan status.
- Penghapusan barang.
- Penyerahan barang.
- Kedaluwarsa.

Laporan `rejected` dan `expired` tidak ditampilkan di dashboard utama, tetapi tetap dapat ditelusuri melalui Status Log.

---

## 6. Kontrak REST API

Semua endpoint menggunakan format respons standar:

```json
{
  "success": true,
  "message": "Pesan penjelasan singkat",
  "data": {}
}
```

### 6.1. Authentication

| Method | Endpoint          | Keterangan                                                          |
| :----- | :---------------- | :------------------------------------------------------------------ |
| POST   | `/api/auth/login` | Login menggunakan NIM atau username dan password. Menghasilkan JWT. |

### 6.2. Pengguna (Student)

| Method | Endpoint              | Keterangan                                              | Sumber / Fungsi Database |
| :----- | :-------------------- | :------------------------------------------------------ | :----------------------- |
| GET    | `/api/reports/public` | Mengambil barang `found` dan `lost` untuk Beranda.      | `dashboard_items`        |
| GET    | `/api/reports/my`     | Mengambil seluruh riwayat laporan milik pengguna login. | `user_reports`           |
| POST   | `/api/reports`        | Membuat laporan baru dengan status awal `pending`.      | `items` (INSERT)         |

### 6.3. Admin

| Method | Endpoint                       | Keterangan                                                        | Fungsi / View Database               |
| :----- | :----------------------------- | :---------------------------------------------------------------- | :----------------------------------- |
| GET    | `/api/admin/items`             | Dashboard Admin: `found` dan `lost`, pencarian, filter, paginasi. | `admin_items`                        |
| GET    | `/api/admin/items/:id`         | Detail barang.                                                    | `admin_items`                        |
| GET    | `/api/admin/pending`           | Daftar laporan `pending`.                                         | `admin_items`                        |
| POST   | `/api/admin/items`             | Tambah laporan langsung oleh petugas (found/lost).                | `admin_create_item`                  |
| PATCH  | `/api/admin/items/:id/publish` | Publikasikan laporan.                                             | `publish_item`                       |
| PATCH  | `/api/admin/items/:id/reject`  | Tolak laporan pending.                                            | `reject_item`                        |
| PATCH  | `/api/admin/items/:id/status`  | Ubah status `found` ↔ `lost`.                                     | `mark_item_found` / `mark_item_lost` |
| DELETE | `/api/admin/items/:id`         | Hapus dari dashboard dengan alasan.                               | `remove_item`                        |
| POST   | `/api/admin/items/:id/claim`   | Catat penyerahan barang beserta identitas pengambil.              | `claim_item`                         |
| GET    | `/api/admin/claimed`           | Daftar barang diambil.                                            | `admin_claimed_items`                |
| GET    | `/api/admin/claimed/:id`       | Detail barang diambil.                                            | `admin_claimed_items`                |
| GET    | `/api/admin/status-logs`       | Seluruh riwayat perubahan status.                                 | `admin_status_logs`                  |

**Catatan API:**

- Endpoint admin wajib menggunakan middleware autentikasi dan pemeriksaan role Admin.
- Endpoint pengguna wajib memverifikasi JWT dan mengambil identitas pengguna dari token, bukan mempercayai ID yang dikirim frontend.
- Endpoint DELETE merupakan penghapusan logis, bukan menghapus baris database.
- Alasan penghapusan dikirim melalui request body.
- Endpoint claim hanya menerima barang dengan status `found`.
- Endpoint status hanya mengizinkan perubahan `found` ke `lost` (memanggil `mark_item_lost`) atau `lost` ke `found` (memanggil `mark_item_found`).
- Endpoint pembuatan laporan langsung petugas menerima jenis laporan `found` maupun `lost`.

---

## 7. Halaman Frontend

### 7.1. Pengguna (Student)

| Halaman      | Fungsi                                                             |
| :----------- | :----------------------------------------------------------------- |
| Login        | Autentikasi mahasiswa dan petugas dalam satu halaman.              |
| Beranda      | Menampilkan barang ditemukan dan hilang yang sudah dipublikasikan. |
| Buat Laporan | Form laporan barang ditemukan atau hilang.                         |
| Laporan Saya | Riwayat laporan yang dibuat oleh mahasiswa.                        |

### 7.2. Admin (Petugas)

| Halaman                     | Fungsi                                                                            |
| :-------------------------- | :-------------------------------------------------------------------------------- |
| Dashboard Admin             | Menampilkan seluruh barang ditemukan dan hilang, pencarian, filter, dan paginasi. |
| Detail Barang               | Informasi lengkap barang, ubah status, hapus, dan buat laporan barang diambil.    |
| Kelola Laporan              | Daftar laporan pending dengan tindakan Publikasikan dan Tolak.                    |
| Buat Laporan Barang Diambil | Form pengambil, NIM, nomor telepon, dan foto KTM/KTP opsional.                    |
| Barang Diambil              | Daftar dan detail barang yang sudah diserahkan.                                   |
| Tambah Laporan              | Form laporan barang ditemukan atau hilang yang dibuat langsung oleh petugas.      |
| Status Log                  | Riwayat seluruh perubahan status dan alasan penghapusan.                          |

---

## 8. Upload Foto dan Supabase Storage

Aplikasi menggunakan Supabase Storage untuk menyimpan foto.

Terdapat dua jenis unggahan yang berbeda:

| Jenis                  | Maksimal File | Ukuran per File | Format         |
| :--------------------- | :-----------: | :-------------: | :------------- |
| Foto Barang            |       3       |      2 MB       | JPG, PNG, WEBP |
| Foto KTM/KTP Pengambil |       1       |      2 MB       | JPG, PNG, WEBP |

Ketentuan implementasi:

- Validasi jumlah, ukuran, dan MIME type dilakukan backend.
- Foto barang disimpan pada lokasi penyimpanan foto barang.
- Foto KTM/KTP disimpan secara terpisah dari foto barang.
- URL foto disimpan pada database.
- Penghapusan logis barang tidak otomatis menghapus file foto dari Storage.
- `photo_urls` digunakan untuk foto barang.
- `id_photo_url` digunakan untuk foto KTM/KTP pengambil.

Nama bucket dan konfigurasi penyimpanan ditentukan pada konfigurasi Supabase dan backend.

---

## 9. Cara Menjalankan di Laptop (Setup Awal)

### 9.1. Clone Repository

```bash
git clone https://github.com/hran07/Temu-In.git
cd Temu-In
```

### 9.2. Siapkan Database

1. Buka Supabase.
2. Masuk ke SQL Editor.
3. Jalankan isi `database/schema.sql`.
4. Pastikan seluruh tabel, fungsi, trigger, dan view berhasil dibuat.
5. Siapkan Supabase Storage untuk foto barang dan foto KTM/KTP.
6. Isi data akun admin dan mahasiswa untuk pengujian.

### 9.3. Jalankan Backend

```bash
cd backend
npm install
```

Salin `.env.example` menjadi `.env`, lalu isi konfigurasi Supabase dan JWT.

Jalankan:

```bash
npm run dev
```

Backend berjalan pada:

`http://localhost:5000`

### 9.4. Jalankan Frontend

Buka terminal baru:

```bash
cd frontend
npm install
npm run dev
```

Frontend berjalan pada:

`http://localhost:5173`

### 9.5. Contoh Konfigurasi `.env`

```env
PORT=5000

SUPABASE_URL=https://xxxxx.supabase.co
SUPABASE_SERVICE_ROLE_KEY=isi_service_role_key

JWT_SECRET=isi_teks_rahasia_bebas
```

**Penting:**

- `.env` tidak boleh diunggah ke GitHub.
- `SUPABASE_SERVICE_ROLE_KEY` hanya boleh digunakan di backend.
- Frontend berkomunikasi dengan database melalui REST API backend.
- Gunakan `.env.example` sebagai template konfigurasi tanpa kredensial asli.

---

## 10. Catatan Implementasi untuk Tim

Sebelum integrasi frontend, backend, dan database, pastikan hal berikut:

1. Struktur database harus mendukung laporan langsung petugas untuk jenis `found` dan `lost`.
2. Laporan langsung petugas tidak boleh diwajibkan memiliki `owner_id` atau `finder_id` apabila pelapor tidak memiliki akun aplikasi.
3. Fungsi kedaluwarsa harus mencakup laporan `found` dan `lost` yang masih `pending`.
4. Laporan `rejected` milik mahasiswa tetap dapat dilihat melalui Laporan Saya (`user_reports`).
5. Penghapusan barang harus menyimpan alasan dan riwayat perubahan.
6. Perubahan status `found` dan `lost` harus mendukung kedua arah (`mark_item_found` dan `mark_item_lost`).
7. Penyerahan barang hanya dapat dilakukan jika statusnya `found`.
8. NIM pengambil merupakan input manual petugas dan wajib diisi.
9. Foto barang dan foto KTM/KTP harus memiliki validasi dan batas unggahan terpisah.
10. Semua perubahan status harus tercatat pada `status_logs`.
11. Backend harus membatasi akses berdasarkan role dan identitas pengguna.
12. Tidak boleh ada akses `service_role` langsung dari frontend.

**README ini menjadi acuan utama implementasi Temu.in. Jika terdapat perbedaan antara implementasi kode dengan aturan bisnis dalam dokumentasi ini, lakukan penyesuaian melalui koordinasi tim sebelum mengubah alur aplikasi.**
