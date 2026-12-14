# The Architecture of Trust: Engineering Data for Better Decisions

*Bagaimana merancang Cloud Data Warehouse, mengoptimalkan penyimpanan di BigQuery, dan membangun Data Mart siap Business Intelligence dari data operasional yang tersebar.*

---

## Mengapa Data Operasional Tidak Cukup untuk Pengambilan Keputusan?

Di banyak organisasi, termasuk perguruan tinggi, data operasional harian tersimpan di berbagai sistem yang terpisah satu sama lain (*data silos*). Sistem Informasi Akademik (SIAKAD) mencatat nilai dan mata kuliah, Learning Management System (LMS) merekam aktivitas belajar, dan Sistem Keuangan mengelola tagihan serta pembayaran.

Masalah muncul ketika manajemen membutuhkan gambaran menyeluruh lintas sistem, misalnya: *"Bagaimana tren performa akademik mahasiswa per program studi selama tiga tahun terakhir?"*. Database operasional (OLTP) tidak dirancang untuk menjawab pertanyaan seperti ini. Menjalankan kueri analitik yang berat langsung di database produksi berisiko memperlambat aplikasi harian (*query bottleneck*). Selain itu, sistem OLTP umumnya hanya menyimpan kondisi data terkini, bukan riwayat jangka panjang yang terintegrasi.

Di sinilah **Data Warehouse (DW)** berperan: mengubah data mentah yang tersebar menjadi satu sumber kebenaran yang terstruktur dan tepercaya (*Single Source of Truth*). Artikel ini membahas bagaimana arsitektur tersebut dibangun secara *end-to-end* di **Google BigQuery** melalui tiga tahap utama:
1. **Cloud Data Warehouse & Strategi ETL/ELT**
2. **Physical Design & Implementasi di BigQuery**
3. **Data Mart Development untuk Business Intelligence (BI)**

### Studi Kasus: Sistem Analitik Akademik (`akademik_dw`)
Agar ketiga materi saling terhubung, kita menggunakan satu studi kasus yang sama dari awal hingga akhir: **Sistem Analitik Akademik Universitas**. Data mentah mahasiswa dan nilai ditarik dari sistem sumber ke lapisan *staging*, diolah menjadi *Star Schema* (`dim_mahasiswa`, `dim_mata_kuliah`, `dim_waktu`, dan `fact_nilai`), dioptimalkan secara fisik di BigQuery, lalu disajikan melalui **Academic Performance Data Mart** untuk tim BI.

```mermaid
flowchart LR
    A["Source Systems<br/>(SIAKAD, LMS, CSV)"] --> B["Staging Layer<br/>(staging dataset)"]
    B --> C["ELT & Quality Checks<br/>(BigQuery SQL)"]
    C --> D["Core Data Warehouse<br/>(akademik_dw: Star Schema)"]
    D --> E["Data Mart Layer<br/>(Dependent Data Mart / Views)"]
    E --> F["BI & Analytics<br/>(Dashboard & Reporting)"]
```

---

## 1. Cloud Data Warehouse & Strategi ETL/ELT

### General-Purpose RDBMS vs. Cloud Analytical DW
Secara teori, tabel fakta dan dimensi bisa saja disimpan di database relasional biasa seperti PostgreSQL atau MySQL. Namun, ketika volume data dan kompleksitas kueri analitik meningkat, pendekatan keduanya sangat berbeda:

| Aspek | General-Purpose RDBMS | Cloud Analytical DW (Contoh: BigQuery) |
| :--- | :--- | :--- |
| **Fokus Utama** | Transaksi harian (OLTP) & kueri umum | Analitik skala besar, agregasi, & membaca data dalam jumlah masif |
| **Cara Penyimpanan** | Umumnya *row-oriented* (berbasis baris) | Umumnya *columnar storage* (berbasis kolom) |
| **Skalabilitas** | Bergantung pada spesifikasi server & perlu diatur manual | Otomatis menyesuaikan beban kerja (*auto-scaling*) |
| **Pengelolaan** | Perlu mengelola server & infrastruktur sendiri | Dikelola penuh oleh penyedia cloud (*serverless*) |

Keunggulan utama **BigQuery** ada pada **pemisahan *storage* dan *compute***. Kapasitas penyimpanan dan daya komputasi dapat diatur secara terpisah sesuai kebutuhan. Selain itu, BigQuery bersifat **serverless** (kita tidak perlu mengurus server fisik) dan mendukung **auto-scaling** (kapasitas komputasi otomatis menyesuaikan beban kueri).

### Mengapa Memilih ELT Dibanding ETL di Cloud?
Untuk memindahkan data dari sistem sumber ke Data Warehouse, ada dua pola yang umum digunakan:
- **ETL (*Extract → Transform → Load*):** Data diambil dari sumber, dibersihkan dan diubah di server pemrosesan terpisah, baru dimasukkan ke DW. Pola ini cocok jika transformasi harus dikontrol ketat sebelum data masuk ke target.
- **ELT (*Extract → Load → Transform*):** Data diambil dan langsung dimuat ke tabel *staging* di dalam DW, lalu transformasinya dijalankan menggunakan kekuatan komputasi DW itu sendiri.

Pada Cloud DW seperti BigQuery, **ELT** lebih efisien karena kita langsung memanfaatkan *compute engine* BigQuery yang besar tanpa perlu membangun dan merawat server ETL terpisah.

### Peran Staging Area & Menjaga Kualitas Data
Sebelum masuk ke tabel inti `akademik_dw`, data mentah ditampung terlebih dahulu di dataset `staging` (*Raw Staging*). Lapisan ini penting untuk dua hal:
1. **Melindungi Sistem Sumber:** Proses ekstraksi dipisahkan dari transformasi. Jika transformasi gagal, kita cukup mengulang proses di *staging* tanpa membebani database operasional lagi.
2. **Menjaga Kualitas Data:** Di tahap ini dilakukan *data profiling* untuk mengecek kelengkapan data, konsistensi format, potensi duplikasi, dan kesesuaian relasi.

Berikut contoh query ELT di BigQuery untuk membersihkan, menstandardisasi, dan membentuk tabel dimensi `dim_mahasiswa` dari *staging*:

```sql
CREATE OR REPLACE TABLE `PROJECT_ID.akademik_dw.dim_mahasiswa` AS
SELECT DISTINCT
  CAST(FARM_FINGERPRINT(nim) AS INT64) AS mahasiswa_key, -- Surrogate Key
  nim,
  TRIM(nama) AS nama,
  UPPER(TRIM(prodi)) AS prodi
FROM `PROJECT_ID.staging.mahasiswa`
WHERE nim IS NOT NULL;
```

> **Catatan Praktik:** Jangan langsung menghapus data duplikat atau mengisi nilai kosong sebelum aturan bisnis dan *grain* datanya benar-benar jelas. Setelah transformasi selesai, pastikan tidak ada `NULL` pada *key* penting, tidak ada duplikasi *key*, dan seluruh *foreign key* di tabel fakta memiliki pasangan yang valid di tabel dimensi.

---

## 2. Physical Design & Data Warehouse Implementation

Setelah desain logis (*Star Schema* dengan `fact_nilai` dan tabel dimensi) selesai, langkah berikutnya adalah **Physical Design**: mewujudkan rancangan tersebut menjadi tabel dan objek fisik di BigQuery dengan tetap memperhatikan efisiensi biaya dan kecepatan kueri.

### Organisasi Dataset & Batasan di BigQuery
Di BigQuery, objek disusun dalam hierarki **Project → Dataset → Table/View**. Dataset `staging` dipisahkan dari `akademik_dw` sesuai fungsinya.

Satu hal penting yang perlu diperhatikan *Data Engineer*: **BigQuery tidak menegakkan *Primary Key* (PK) maupun *Foreign Key* (FK) secara otomatis** seperti RDBMS tradisional. Artinya, validitas hubungan antara `fact_nilai` dan `dim_mahasiswa` harus dijaga sendiri melalui pengecekan di pipeline ELT.

### Memilih Struktur Analitik: Physical Table, View, atau Materialized View?
Tidak semua kebutuhan laporan harus dibuatkan tabel fisik baru. Pemilihan strukturnya bergantung pada kebutuhan *freshness* data, biaya penyimpanan, dan seberapa sering kueri dijalankan:

| Struktur | Penyimpanan Data | Kesegaran Data | Kapan Digunakan? |
| :--- | :--- | :--- | :--- |
| **Physical Table** (`CREATE TABLE` / `CTAS`) | Menyimpan data fisik | Mengikuti jadwal *refresh* | Tabel Fact & Dimension utama, atau *summary table* hasil agregasi berat |
| **Logical View** (`CREATE VIEW`) | Tidak menyimpan data (hanya query SQL) | Selalu *real-time* mengikuti sumber | Kueri yang sering dipakai ulang, penyederhanaan `JOIN`, dan konsistensi definisi metrik |
| **Materialized View** (`CREATE MATERIALIZED VIEW`) | Menyimpan hasil *precomputed* | Diperbarui otomatis oleh BigQuery | Kueri agregasi berulang dengan pola yang didukung BigQuery |

Contoh pembuatan **Summary Table** menggunakan `CTAS` untuk kebutuhan laporan rutin rata-rata nilai per program studi:

```sql
CREATE OR REPLACE TABLE `PROJECT_ID.akademik_dw.summary_nilai_prodi` AS
SELECT
  prodi_key,
  semester_key,
  AVG(nilai_akhir) AS rata_nilai,
  COUNT(DISTINCT mahasiswa_key) AS jumlah_mahasiswa
FROM `PROJECT_ID.akademik_dw.fact_nilai`
GROUP BY prodi_key, semester_key;
```

### Optimasi Penyimpanan: Partitioning & Clustering
Karena BigQuery menggunakan *columnar storage* dan sistem biaya *on-demand* berbasis **Bytes Processed**, memindai seluruh isi tabel pada setiap kueri akan membuat biaya membengkak dan eksekusi menjadi lambat. Dua cara utama untuk memangkas pembacaan data adalah:

1. **Table Partitioning:** Membagi tabel menjadi beberapa partisi berdasarkan kolom waktu (`DATE`, `TIMESTAMP`) atau rentang angka. Dengan **Partition Pruning**, BigQuery hanya membaca partisi yang sesuai dengan filter `WHERE`.
2. **Table Clustering:** Mengelompokkan data di dalam blok penyimpanan berdasarkan kolom yang sering dipakai untuk filter (misalnya `prodi_key`, `mahasiswa_key`). Dengan **Block Pruning**, BigQuery dapat melewati blok data yang tidak relevan.

```sql
CREATE OR REPLACE TABLE `PROJECT_ID.akademik_dw.fact_nilai_optimized`
PARTITION BY DATE_TRUNC(tanggal_nilai, MONTH)
CLUSTER BY prodi_key, mahasiswa_key
AS
SELECT * FROM `PROJECT_ID.akademik_dw.fact_nilai`;
```

> **Trade-off Desain:** Hindari membuat partisi yang terlalu kecil dan terlalu banyak karena justru menambah *metadata overhead*. Untuk tabel yang ukurannya masih kecil, manfaat *partitioning* dan *clustering* juga tidak akan terlalu terasa.

### Mengukur & Mengoptimalkan Performa Kueri
Optimasi SQL harus dibuktikan dengan metrik eksekusi di BigQuery, bukan sekadar perkiraan:
- **Bytes Processed:** Jumlah data yang dipindai (berpengaruh langsung ke biaya).
- **Execution Time:** Lama waktu eksekusi kueri.
- **Slot Time:** Total waktu penggunaan *compute slots* secara paralel (*slot-ms*).

Kebiasaan sederhana yang berdampak besar: hindari `SELECT *` (ambil kolom yang benar-benar dibutuhkan saja karena BigQuery berbasis kolom), selalu gunakan filter pada kolom partisi/cluster, dan lakukan agregasi sebelum `JOIN` bila memungkinkan.

---

## 3. Data Mart Development untuk Business Intelligence

Data Warehouse yang rapi belum tentu langsung nyaman dipakai oleh pengguna bisnis atau *BI Developer*. Mereka membutuhkan data yang sudah terfokus pada topik tertentu, dan di sinilah **Data Mart** dibutuhkan.

### Dependent Data Mart: Memanfaatkan Fondasi DW
Pada studi kasus ini, **Academic Performance Data Mart** dibangun sebagai **Dependent Data Mart** yang mengambil data langsung dari `akademik_dw`. Berbeda dengan *Independent Data Mart* yang menarik data langsung dari sistem operasional (dan berisiko memunculkan *data silos* baru), *Dependent Data Mart* memanfaatkan data yang sudah bersih, terintegrasi, dan terstandarisasi di DW.

### Menentukan Scope, Granularity, dan Strategi Implementasi
Sebelum membangun Data Mart, kebutuhan BI diterjemahkan ke dalam dua keputusan utama:
- **Scope:** Memilih tabel fakta (`fact_nilai`), dimensi (`dim_mahasiswa`, `dim_mata_kuliah`, `dim_waktu`), serta rentang waktu yang dibutuhkan (misalnya 3 tahun akademik terakhir).
- **Granularity:** Menentukan tingkat detail data, apakah tetap menggunakan *original grain* (1 baris per mahasiswa × mata kuliah × semester untuk analisis mendalam) atau *aggregated grain* (1 baris per prodi × semester untuk *dashboard* ringkasan).

Untuk memilih cara implementasinya tanpa membuat tabel fisik yang tidak perlu, ikuti alur keputusan berikut:

```mermaid
flowchart TD
    Q1{"Apakah tabel DW yang ada<br/>sudah memenuhi kebutuhan BI?"}
    Q1 -- Ya --> A1["Gunakan Langsung Tabel DW"]
    Q1 -- Tidak --> Q2{"Cukup dipenuhi lewat query<br/>tanpa penyimpanan tambahan?"}
    Q2 -- Ya --> A2["Logical View"]
    Q2 -- Tidak --> Q3{"Query berulang cocok<br/>dengan Materialized View?"}
    Q3 -- Ya --> A3["Materialized View"]
    Q3 -- Tidak --> A4["Physical Table<br/>(Summary / Consolidated)"]
```

### Validasi, Rekonsiliasi, & BI Handover
Keberhasilan Data Mart diukur dari akurat atau tidaknya angka yang tampil di *dashboard*. Karena itu, tahap **Validation & Reconciliation** wajib dilakukan sebelum data diserahkan:
- **Completeness & Grain Validation:** Memastikan tidak ada data yang terlewat atau terduplikasi akibat `JOIN` yang keliru (*double counting*).
- **Metric Reconciliation:** Mencocokkan hasil perhitungan (seperti rata-rata nilai dan jumlah mahasiswa) antara `akademik_dw` dan Data Mart.

Proses ditutup dengan **BI Handover** yang rapi, yaitu menyerahkan dokumentasi pendukung kepada tim BI:
- **Data Structure & Data Dictionary:** Penjelasan tabel, kolom, tipe data, dan *grain*.
- **Data Lineage:** Alur perjalanan data dari SIAKAD hingga ke Data Mart.
- **KPI Definitions & Business Rules:** Rumus baku agar tidak ada perbedaan definisi antar-dashboard.
- **Access Control:** Pengaturan hak akses sesuai kebutuhan pengguna.

---

## Penutup

Membangun Data Warehouse modern di *cloud* bukan sekadar memindahkan tabel dari database operasional ke BigQuery. Setiap tahap saling bergantung: strategi **ELT dan validasi kualitas data** menentukan keandalan *core DW*, **Physical Design** (*partitioning, clustering, pre-aggregation*) menjaga efisiensi biaya dan kecepatan kueri, sementara **Data Mart Development** memastikan data tersebut benar-benar siap, tervalidasi, dan mudah dipakai untuk mengambil keputusan.

---

## Referensi
1. **Kimball, R., & Ross, M. (2013).** *The Data Warehouse Toolkit: The Definitive Guide to Dimensional Modeling* (3rd ed.). John Wiley & Sons.
2. **Inmon, W. H. (2005).** *Building the Data Warehouse* (4th ed.). John Wiley & Sons.
3. **Pratama, I. P. A. E. (2017).** *Handbook Data Warehouse*. Informatika Bandung.
4. **Taniar, D., & Rahayu, W. (2021).** *Data Warehousing and Analytics: Fueling the Data Engine*. Springer.
5. **Google Cloud Documentation.** *Introduction to BigQuery, Partitioned Tables, Clustered Tables, and Materialized Views*. Tersedia di: https://cloud.google.com/bigquery/docs
