-- ============================================================================
-- 02. Physical Design & Storage Optimization (BigQuery)
-- Platform: Google BigQuery
-- ============================================================================

-- 1. Tabel Fakta dengan Partitioning (Bulanan) & Clustering
CREATE OR REPLACE TABLE `PROJECT_ID.akademik_dw.fact_nilai_optimized`
PARTITION BY DATE_TRUNC(tanggal_nilai, MONTH)
CLUSTER BY prodi_key, mahasiswa_key
AS
SELECT
  mahasiswa_key,
  prodi_key,
  mata_kuliah_key,
  semester_key,
  tanggal_nilai,
  nilai_akhir
FROM `PROJECT_ID.akademik_dw.fact_nilai`;

-- 2. Summary Table (Pre-Aggregation) menggunakan CTAS
CREATE OR REPLACE TABLE `PROJECT_ID.akademik_dw.summary_nilai_prodi` AS
SELECT
  prodi_key,
  semester_key,
  AVG(nilai_akhir) AS rata_nilai,
  COUNT(DISTINCT mahasiswa_key) AS jumlah_mahasiswa
FROM `PROJECT_ID.akademik_dw.fact_nilai_optimized`
GROUP BY prodi_key, semester_key;

-- 3. Materialized View untuk Agregasi Berulang
CREATE MATERIALIZED VIEW IF NOT EXISTS `PROJECT_ID.akademik_dw.mv_rata_nilai_prodi` AS
SELECT
  prodi_key,
  semester_key,
  SUM(nilai_akhir) AS total_nilai,
  COUNT(nilai_akhir) AS jumlah_nilai
FROM `PROJECT_ID.akademik_dw.fact_nilai_optimized`
GROUP BY prodi_key, semester_key;
