-- Read-only. Use the BigQuery console with processing location asia-south1.
SELECT table_name, table_type, ddl
FROM `chernobyl-animal-farm.gold.INFORMATION_SCHEMA.TABLES`
WHERE table_name IN ('rpt_podium_replay','rpt_strategy','rpt_pit_stops','rpt_silverstone_telemetry')
ORDER BY table_name;
