-- ============================================================================
-- 01. ELT: Staging to Dimension Table (dim_mahasiswa)
-- Platform: Google BigQuery
-- ============================================================================

-- 1. Transformasi & Standardisasi dari Staging ke Core DW
CREATE OR REPLACE TABLE `PROJECT_ID.akademik_dw.dim_mahasiswa` AS
SELECT DISTINCT
  CAST(FARM_FINGERPRINT(nim) AS INT64) AS mahasiswa_key, -- Surrogate Key
  nim,                                                   -- Natural / Business Key
  TRIM(nama) AS nama,
  UPPER(TRIM(prodi)) AS prodi
FROM `PROJECT_ID.staging.mahasiswa`
WHERE nim IS NOT NULL;

-- 2. Validasi Kualitas Data (Completeness & Uniqueness)
-- Pastikan tidak ada NULL pada key penting atau duplikasi mahasiswa_key
SELECT
  COUNT(*) AS total_rows,
  COUNT(DISTINCT mahasiswa_key) AS unique_keys,
  COUNTIF(mahasiswa_key IS NULL OR nim IS NULL) AS null_keys
FROM `PROJECT_ID.akademik_dw.dim_mahasiswa`;
