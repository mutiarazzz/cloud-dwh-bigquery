-- ============================================================================
-- 03. Dependent Data Mart & Reconciliation (BI-Ready)
-- Platform: Google BigQuery
-- ============================================================================

-- 1. Logical View untuk Kebutuhan BI Dashboard (Reusable Analytical Query)
CREATE OR REPLACE VIEW `PROJECT_ID.akademik_dw.v_rata_nilai_prodi` AS
SELECT
  prodi_key,
  semester_key,
  AVG(nilai_akhir) AS rata_nilai,
  COUNT(DISTINCT mahasiswa_key) AS jumlah_mahasiswa
FROM `PROJECT_ID.akademik_dw.fact_nilai_optimized`
GROUP BY prodi_key, semester_key;

-- 2. Query Rekonsiliasi: Memastikan Konsistensi antara Core DW dan Data Mart
SELECT
  'Core DW' AS source_layer,
  COUNT(*) AS total_prodi_semester,
  ROUND(AVG(rata_nilai), 4) AS overall_avg
FROM (
  SELECT prodi_key, semester_key, AVG(nilai_akhir) AS rata_nilai
  FROM `PROJECT_ID.akademik_dw.fact_nilai_optimized`
  GROUP BY prodi_key, semester_key
)
UNION ALL
SELECT
  'Data Mart View' AS source_layer,
  COUNT(*) AS total_prodi_semester,
  ROUND(AVG(rata_nilai), 4) AS overall_avg
FROM `PROJECT_ID.akademik_dw.v_rata_nilai_prodi`;
