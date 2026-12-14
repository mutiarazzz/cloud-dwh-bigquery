"""
BigQuery ELT Pipeline Runner for akademik_dw
Orchestrates staging-to-dimension ELT, physical table optimization,
and Data Mart view/reconciliation execution.
"""

import logging
from pathlib import Path
from google.cloud import bigquery

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)

SQL_DIR = Path(__file__).resolve().parent.parent / "sql"
PIPELINE_STEPS = [
    "01_elt_staging_to_dim.sql",
    "02_physical_design_fact_nilai.sql",
    "03_data_mart_akademik.sql",
]


def run_sql_file(client: bigquery.Client, sql_path: Path, project_id: str) -> None:
    """Read a BigQuery SQL file, inject project_id, and execute it."""
    logging.info("Running step: %s", sql_path.name)
    query = sql_path.read_text(encoding="utf-8").replace("PROJECT_ID", project_id)
    job = client.query(query)
    job.result()  # Wait for completion
    logging.info(
        "Completed %s (bytes processed: %s)",
        sql_path.name,
        job.total_bytes_processed,
    )


def main(project_id: str = "dw-akademik") -> None:
    client = bigquery.Client(project=project_id)
    for filename in PIPELINE_STEPS:
        sql_path = SQL_DIR / filename
        try:
            run_sql_file(client, sql_path, project_id)
        except Exception as exc:
            logging.error("Pipeline failed at %s: %s", filename, exc)
            raise


if __name__ == "__main__":
    main()
