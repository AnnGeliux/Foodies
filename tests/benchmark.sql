\set ON_ERROR_STOP on
\pset pager off

BEGIN;

INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                        existencia_inicial, existencia)
SELECT a.id_alimento,
       d.id_donante,
       CURRENT_DATE - (g % 300),
       (CURRENT_DATE - (g % 300)) + (g % 600) + 1,
       50, 50
  FROM generate_series(1, 20000) AS g
 CROSS JOIN (SELECT id_alimento FROM core.alimentos WHERE nombre = 'Arroz Blanco Grano Largo') a
 CROSS JOIN (SELECT id_donante FROM core.donantes ORDER BY id_donante LIMIT 1) d;

ANALYZE core.lotes;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_lote, caducidad, existencia
  FROM core.lotes
 WHERE id_alimento = (SELECT id_alimento FROM core.alimentos WHERE nombre = 'Arroz Blanco Grano Largo')
   AND existencia > 0
   AND caducidad BETWEEN CURRENT_DATE AND CURRENT_DATE + 7
 ORDER BY caducidad ASC, id_lote ASC
 LIMIT 20;

SET LOCAL enable_indexscan = off;
SET LOCAL enable_bitmapscan = off;
SET LOCAL enable_indexonlyscan = off;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_lote, caducidad, existencia
  FROM core.lotes
 WHERE id_alimento = (SELECT id_alimento FROM core.alimentos WHERE nombre = 'Arroz Blanco Grano Largo')
   AND existencia > 0
   AND caducidad BETWEEN CURRENT_DATE AND CURRENT_DATE + 7
 ORDER BY caducidad ASC, id_lote ASC
 LIMIT 20;

RESET enable_indexscan;
RESET enable_bitmapscan;
RESET enable_indexonlyscan;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_lote, id_alimento, caducidad, existencia
  FROM core.lotes
 WHERE id_alimento = (SELECT id_alimento FROM core.alimentos WHERE nombre = 'Arroz Blanco Grano Largo')
   AND existencia > 0
   AND caducidad >= CURRENT_DATE
 ORDER BY caducidad ASC, id_lote ASC;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id_donante, nombre
  FROM core.donantes
 WHERE correo = 'logistica@losvalles.org';

SELECT indexname, indexdef
  FROM pg_indexes
 WHERE schemaname = 'core' AND tablename = 'donantes'
 ORDER BY indexname;

ROLLBACK;
