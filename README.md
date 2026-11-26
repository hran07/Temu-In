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

- **Frontend:** React (Vite) — berjalan di `http://localhost:5173`
- **Backend:** Node.js + Express REST API — berjalan di `http://localhost:5000`
- **Database:** MySQL — berjalan di `localhost:3306`
- **Batasan Teknis:** Tidak menggunakan model atau API AI apa pun di dalam aplikasi.

---

## 3. Struktur Folder & Daftar Nama File Resmi

```text
Temu-In/
├── frontend/
│   └── src/
│       ├── components/
│       │   ├── Navbar.jsx
│       │   ├── ItemCard.jsx
│       │   └── StatusBadge.jsx
│       ├── pages/
│       │   ├── LoginPage.jsx
│       │   ├── PublicDashboardPage.jsx    # Tab Verified Found & Searched Lost
│       │   ├── ReportFormPage.jsx         # Form lapor barang ditemukan / hilang
│       │   ├── MyReportsPage.jsx          # Cek status & Report ID milik user
│       │   └── AdminDashboardPage.jsx     # Verifikasi fisik, walk-in entry, matching & klaim
│       ├── services/
│       │   └── api.js                     # Konfigurasi Axios ke http://localhost:5000/api
│       └── App.jsx
│
├── backend/
│   ├── src/
│   │   ├── config/
│   │   │   └── db.js                      # Koneksi pool MySQL (mysql2)
│   │   ├── controllers/
│   │   │   ├── authController.js          # Login & cek profil user
│   │   │   ├── reportController.js        # Buat laporan, generate Report ID, matching & duplikat
│   │   │   └── adminController.js         # Verifikasi fisik, walk-in entry, & proses klaim
│   │   ├── middlewares/
│   │   │   ├── authMiddleware.js          # Validasi JWT & cek role (user vs admin)
│   │   │   └── uploadMiddleware.js        # Validasi foto JPEG/PNG maks. 2 MB (multer)
│   │   ├── routes/
│   │   │   ├── authRoutes.js
│   │   │   ├── reportRoutes.js
│   │   │   └── adminRoutes.js
│   │   ├── jobs/
│   │   │   └── expiryJob.js               # Cron job: auto-expire laporan Pending > 7 hari
│   │   └── server.js                      # Entry point utama Express
│   ├── uploads/                           # Penyimpanan foto lokal (diabaikan Git)
│   ├── .env.example
│   └── package.json
│
├── database/
│   └── schema.sql                         # Skrip CREATE TABLE MySQL
├── CONTRIBUTING.md                        # Tata tertib coding & aturan Git tim
├── .gitignore
└── README.md
```

---

## 4. Skema Database MySQL

1. **`users`**: `user_id` (PK), `campus_email` (UNIQUE), `password_hash`, `full_name`, `role` (`student_staff` / `admin_security`), `created_at`
2. **`item_reports`**: `report_id` (PK, format `TMN-2026-XXXX`), `reporter_id` (FK), `matched_report_id` (FK, nullable), `report_type` (`FOUND` / `LOST`), `category`, `item_name`, `description`, `location`, `incident_time`, `photo_path`, `status`, `expires_at`, `created_at`
3. **`verification_logs`**: `log_id` (PK), `report_id` (FK), `admin_id` (FK), `previous_status`, `new_status`, `notes`, `logged_at`
4. **`handover_records`**: `handover_id` (PK), `report_id` (FK), `verified_by` (FK), `claimant_user_id` (FK), `proof_summary`, `released_at`

---

## 5. Kontrak REST API

### Daftar Endpoint Utama

- `POST /api/auth/login` — Login akun kampus & mengembalikan token JWT
- `GET /api/reports/public` — Ambil daftar barang berstatus `Verified` (Found) & `Matched`/dicari (Lost)
- `GET /api/reports/my` — Ambil daftar laporan milik user yang sedang login (termasuk yang masih `Pending`)
- `POST /api/reports` — Kirim laporan baru (otomatis dapat `report_id`; foto maks. 2 MB JPEG/PNG; maks. 3 laporan `Pending` aktif per user)
- `GET /api/admin/pending` — (Admin) Lihat semua laporan `Pending` yang menunggu penyerahan fisik
- `POST /api/admin/walk-in` — (Admin) Input langsung barang temuan di pos satpam (langsung berstatus `Verified`)
- `PATCH /api/admin/verify/:reportId` — (Admin) Verifikasi fisik barang (`Pending` -> `Verified`) & cek potensi kecocokan laporan
- `PATCH /api/admin/claim/:reportId` — (Admin) Verifikasi bukti kepemilikan & selesaikan serah terima (`Verified`/`Matched` -> `Claimed`)

### Format Standar Respon JSON

```json
{
  "success": true,
  "message": "Pesan penjelasan singkat",
  "data": {}
}
```

---

## 6. Cara Menjalankan di Laptop (Setup Awal)

```bash
# 1. Clone repository (ganti URL dengan link repo GitHub tim)
git clone [<URL_REPO_GITHUB_TIM>](https://github.com/hran07/Temu-In.git)
cd temu-in

# 2. Jalankan Backend
cd backend
npm install
cp .env.example .env   # Lalu sesuaikan isi file .env dengan MySQL lokal
npm run dev

# 3. Jalankan Frontend (buka terminal baru)
cd frontend
npm install
npm run dev
```
