\getenv pass METRICS_PASSWORD
SELECT 'CREATE ROLE cinema_metrics LOGIN' WHERE NOT EXISTS (
  SELECT 1 FROM pg_roles WHERE rolname='cinema_metrics'
) \gexec
ALTER ROLE cinema_metrics PASSWORD :'pass';
GRANT pg_monitor TO cinema_metrics;
