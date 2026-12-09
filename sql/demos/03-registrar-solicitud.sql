SET search_path = core, public;
BEGIN;

SELECT (core.usp_registrar_solicitud(
           (SELECT id_organizacion FROM core.organizaciones WHERE activa ORDER BY 1 LIMIT 1),
           ARRAY[(SELECT id_alimento FROM core.alimentos WHERE nombre = 'Arroz Blanco Grano Largo')],
           ARRAY[5],
           (SELECT id_organizacion FROM core.organizaciones WHERE activa ORDER BY 1 LIMIT 1))).*;

SELECT s.folio, s.estado, d.cantidad_solicitada
  FROM core.solicitudes s
  JOIN core.detalle_solicitudes d ON d.id_solicitud = s.id_solicitud
 ORDER BY s.id_solicitud DESC LIMIT 1;

ROLLBACK;
