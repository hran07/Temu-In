# Kesepakatan Kerja & Aturan Coding Tim (Timprove)

Dokumen ini wajib dipatuhi oleh seluruh anggota tim (**Excl, Azzam, Gibran, Izqi**) selama pengembangan **Temu.in**.

---

## 1. Aturan Penamaan (Wajib Konsisten)

- **File Komponen React (`frontend/`):** `PascalCase` (contoh: `LoginPage.jsx`, `ItemCard.jsx`)
- **File Backend & Variabel/Fungsi JS:** `camelCase` (contoh: `reportController.js`, `const reportId = ...`)
- **Tabel & Kolom MySQL (`database/`):** `snake_case` huruf kecil semua (contoh: `item_reports`, `created_at`, `photo_path`)
- **Variabel Rahasia (`.env`):** `UPPER_SNAKE_CASE` (contoh: `DB_HOST`, `JWT_SECRET`)
- **Nilai Status Laporan (Wajib Persis):** `Pending`, `Verified`, `Matched`, `Claimed`, `Expired`
- **Nilai Role Akun (Wajib Persis):** `student_staff`, `admin_security`

---

## 2. Aturan Wilayah Kerja (Anti-Bentrok)

- **Azzam:** Hanya mengedit file di dalam folder `frontend/`
- **Gibran:** Hanya mengedit file di dalam folder `backend/`
- **Izqi:** Hanya mengedit file di dalam folder `database/`
- **Excl:** Mengecek _Pull Request_, menguji fitur (QA), dan mengelola papan tugas.

---

## 3. Kepatuhan Kontrak API & Database

- Seluruh nama tabel, kolom, dan URL endpoint wajib mengikuti spesifikasi pada **Bagian 4 & 5 di `README.md`**.
- Dilarang mengubah nama kolom database atau struktur URL API secara sepihak tanpa mengabari anggota tim terkait dan memperbarui `README.md`.
- Setiap respon dari endpoint REST API wajib menggunakan struktur JSON seragam (`success`, `message`, `data`).

---

## 4. Aturan Git, Branching & Pull Request

1. **Dilarang keras** melakukan `git push` langsung ke cabang `main` atau `dev`.
2. **Alur Kerja Harian:**
   ```bash
   git checkout feat/nama-cabang-kamu
   git pull origin dev
   # ... lakukan coding ...
   git add .
   git commit -m "feat: deskripsi singkat perubahan"
   git push origin feat/nama-cabang-kamu
   ```
3. **Label Commit Wajib:**
   - `feat:` menambah fitur baru
   - `fix:` memperbaiki bug atau error
   - `docs:` mengubah catatan atau dokumentasi
   - `chore:` pengaturan proyek atau install package
4. **Penggabungan Kode:** Buka GitHub $\rightarrow$ buat **Pull Request (PR)** dari cabangmu menuju **`dev`** $\rightarrow$ minta **Excl** melakukan review sebelum klik **Merge**.

---

## 5. Aturan Lingkungan Coding

- Seluruh anggota wajib mengaktifkan ekstensi **Prettier (Format On Save)** di IDE masing-masing agar indentasi dan spasi kode seragam.
- Dilarang mengunggah folder `node_modules/`, file `.env`, atau foto hasil tes lokal ke GitHub.
