# Final Project IPSD: Time-Windowed Cloud Data Platform

Platform data gempa bumi dari USGS. Data diambil per jendela waktu UTC, dibersihkan dengan PySpark, disimpan di Supabase, lalu ditampilkan di dashboard Streamlit.

```mermaid
flowchart LR
    A[API USGS] -->|HTTPS| B[Ingestion<br/>Colab]
    B -->|JSONL| C[Quality gate<br/>PySpark di Colab]
    C -->|UPSERT, Session Pooler| D[(Supabase<br/>PostgreSQL)]
    D -->|SQL, Session Pooler| E[Dashboard<br/>Streamlit Cloud]
```

## Pembagian tugas

| Anggota | Peran utama | File | Branch | Status |
|---|---|---|---|---|
| **Rifki** | Peran 1: Ingestion & Time-Window | `01_ingestion.ipynb` | `rifki` | In Progress: kode ada, belum dijalankan di Colab |
| **Daffa** | Peran 2: Spark & Warehouse | `schema.sql`, `02_transform_load.ipynb` | `daffa` | In Progress: draf `schema.sql` ada di Rifki, belum dijalankan di Supabase |
| **Vicky** | Peran 3: Dashboard & Deployment | `app.py`, `requirements.txt` | `vicky` | Not Started |
| **Bertiga** | Peran 4: Arsitektur, QA & Laporan | Laporan PDF | – | Not Started |

Perbarui kolom status setiap ada kemajuan. Pakai label dari dosen: `Not Started`, `In Progress`, atau `Done (Verified)`. Status Done harus punya bukti.

### Rifki: Ingestion
- [x] Ambil data USGS per hari dengan batas waktu UTC
- [x] Tangani pagination, timeout, dan rate limit
- [x] Ratakan JSON dan samakan tipe data
- [ ] Jalankan di Colab, simpan notebook beserta output-nya ke branch `rifki`
- [ ] Screenshot jumlah record (Bagian 4) dan uji batas waktu (Bagian 6)
- [ ] Peran 4: diagram arsitektur dan penjelasan uji batas waktu

### Daffa: PySpark dan Supabase
- [ ] Minta draf `schema.sql` dari Rifki, periksa, jalankan di Supabase SQL Editor, lalu commit
- [ ] Baca file JSONL dengan skema Spark eksplisit
- [ ] Pisahkan data valid dan karantina, catat alasan penolakannya
- [ ] Tambahkan kategori magnitudo, kategori kedalaman, tanggal, jam, hari, dan wilayah
- [ ] UPSERT ke tabel `events`, isi tabel ringkasan dan audit
- [ ] Jalankan ulang jendela yang sama, buktikan tidak ada ID ganda
- [ ] Screenshot `printSchema()`, jumlah per alasan penolakan, dan Table Editor
- [ ] Peran 4: matriks uji QA

### Vicky: Dashboard
- [ ] Buat `app.py` dengan data contoh dulu, tidak perlu menunggu Supabase terisi
- [ ] Filter: rentang waktu UTC, wilayah, magnitudo, kedalaman, dan tsunami/alert/tipe event
- [ ] Tampilan: KPI, tren waktu, distribusi magnitudo dan kedalaman, wilayah teratas, peta, tabel data, riwayat run
- [ ] Sambungkan ke Supabase dan pasang cache query
- [ ] Deploy ke Streamlit Community Cloud
- [ ] Screenshot dashboard dengan filter aktif
- [ ] Peran 4: temuan analitik dan penyuntingan laporan

**Urutan yang saling menunggu:** `schema.sql` → data masuk Supabase → dashboard memakai data asli.

## Kesepakatan bersama

Kalau ada yang ingin mengubah bagian ini, kabari dua anggota lain dulu karena kode mereka ikut terdampak.

- **Waktu:** selalu UTC, bukan WIB.
- **Jendela uji:** `2026-12-01T00:00:00Z` sampai `2026-12-13T00:00:00Z`. Batas akhir tidak termasuk, jadi datanya tepat 1–12 Desember.
- **Kunci data:** `event_id` dari USGS.
- **Kategori kedalaman:** Shallow < 70 km, Intermediate 70–300 km, Deep > 300 km.
- **Kategori magnitudo (usulan, belum final):** Minor < 4, Light 4 sampai < 5, Moderate 5 sampai < 6, Strong ≥ 6.
- **Magnitudo atau kedalaman negatif (usulan, belum final):** masuk karantina, mengikuti contoh di spesifikasi.

## Tabel di Supabase

| Tabel | Isi |
|---|---|
| `events` | Data gempa bersih, satu baris per event |
| `quarantined_events` | Data yang ditolak dan alasannya |
| `pipeline_runs` | Riwayat setiap run: jumlah data, durasi, status |
| `summary_magnitude_daily` | Ringkasan harian per kategori magnitudo |
| `summary_depth_daily` | Ringkasan harian per kategori kedalaman |
| `summary_hourly` | Jumlah gempa per jam UTC |
| `summary_region_daily` | Ringkasan harian per wilayah |

## Cara menjalankan

1. **Ingestion:** buka `01_ingestion.ipynb` di Google Colab, lalu pilih *Runtime → Run all*. Hasilnya file `raw_events_20261201_20261212.jsonl`.
2. **Database:** jalankan `schema.sql` di Supabase → SQL Editor.
3. **Transform & load:** menyusul (`02_transform_load.ipynb`).
4. **Dashboard:** menyusul (`app.py`).

## Cara kerja di GitHub

Kerjakan di branch masing-masing dan commit dari akun sendiri, karena kontribusi individu dinilai dari commit.

```bash
git clone https://github.com/l200240135/project-IPSD.git
cd project-IPSD
git switch daffa          # ganti dengan branch sendiri

git add nama_file
git commit -m "Jelaskan perubahannya"
git push
```

Kalau bagianmu sudah berjalan, buka pull request ke `main`.

> **Jangan pernah commit password atau connection string Supabase.** Simpan di Colab Secrets dan Streamlit Secrets. Kalau terlanjur ter-commit, segera ganti password database-nya.

## Laporan kemajuan

Satu PDF per kelompok, 4–8 halaman, dengan nama `ProgressReport_IPSD_GroupX.pdf` (X = nomor kelompok). Tenggat: _cek LMS, lalu isi di sini_.

| Bagian | Isi | Penyusun |
|---|---|---|
| 2.1 | Identitas tim dan peran | Vicky |
| 2.2 | Status tiap tahap dan bukti | Masing-masing |
| 2.3 | Log kontribusi dan tautan commit | Masing-masing |
| 2.4 | Kendala, pesan error, dan upaya | Masing-masing |
| 2.5 | Solusi, alasan desain, dan diagram | Rifki (diagram), bertiga |
| 2.6 | Sisa pekerjaan dan jadwal | Daffa |

Yang perlu diingat:
- Tautan repo wajib ada di halaman pertama.
- Setiap screenshot wajib diberi keterangan. Tanpa keterangan, tidak dihitung sebagai bukti.
- Simpan pesan error dan screenshot sejak awal untuk bagian 2.4.
