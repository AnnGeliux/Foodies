SET search_path = core, public;
BEGIN;

SELECT id_alimento AS alim FROM core.alimentos
 WHERE nombre = 'Arroz Blanco Grano Largo' \gset
SELECT id_donante AS don FROM core.donantes ORDER BY id_donante LIMIT 1 \gset

SELECT core.usp_recibir_lote(:alim, :don, CURRENT_DATE, CURRENT_DATE + 180, 12) AS id_lote_nuevo;

SELECT id_lote, id_alimento, fecha_recepcion, caducidad, existencia_inicial, existencia
  FROM core.lotes ORDER BY id_lote DESC LIMIT 1;

ROLLBACK;
