SET search_path = core, public;
BEGIN;

SELECT l.id_lote, l.caducidad, l.existencia
  FROM core.lotes l
  JOIN core.detalle_solicitudes d ON d.id_alimento = l.id_alimento
  JOIN core.solicitudes s ON s.id_solicitud = d.id_solicitud
 WHERE s.folio = 1001
 ORDER BY l.caducidad, l.id_lote;

SELECT id_solicitud AS sol FROM core.solicitudes WHERE folio = 1001 \gset
CALL core.usp_surtir_solicitud(:sol, CURRENT_DATE);

SELECT s.id_lote, s.cantidad
  FROM core.salidas_lote s
  JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle
  JOIN core.solicitudes so ON so.id_solicitud = d.id_solicitud
 WHERE so.folio = 1001
 ORDER BY s.id_salida;

SELECT l.id_lote, l.existencia
  FROM core.lotes l
  JOIN core.detalle_solicitudes d ON d.id_alimento = l.id_alimento
  JOIN core.solicitudes s ON s.id_solicitud = d.id_solicitud
 WHERE s.folio = 1001
 ORDER BY l.caducidad, l.id_lote;

ROLLBACK;
