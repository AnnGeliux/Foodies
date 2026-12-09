\set ON_ERROR_STOP on
\pset pager off

\ir 01-esquema.sql
\ir 02-programacion.sql
\ir 03-consultas.sql
\ir 04-seguridad.sql
\ir 05-portal.sql
\ir 06-datos.sql

SELECT count(*) FILTER (WHERE table_type = 'BASE TABLE') AS tablas
  FROM information_schema.tables WHERE table_schema = 'core';
SELECT count(*) AS indices FROM pg_indexes WHERE schemaname = 'core';
SELECT count(*) AS triggers FROM information_schema.triggers WHERE trigger_schema = 'core';
SELECT count(*) FILTER (WHERE table_type = 'BASE TABLE') AS tablas_portal
  FROM information_schema.tables WHERE table_schema = 'portal';