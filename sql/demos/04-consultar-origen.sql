SET search_path = core, public;
BEGIN;

SELECT id_solicitud AS sol FROM core.solicitudes WHERE folio = 1001 \gset
CALL core.usp_surtir_solicitud(:sol, CURRENT_DATE);

SELECT min(s.id_salida) AS sal
  FROM core.salidas_lote s
  JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle
  JOIN core.solicitudes so ON so.id_solicitud = d.id_solicitud
 WHERE so.folio = 1001 \gset

SELECT * FROM core.usp_consultar_origen_salida(:sal);

ROLLBACK;
