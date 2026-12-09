SET search_path = core, public;
BEGIN;

SELECT sum(existencia) AS elegible FROM core.lotes WHERE id_alimento = 1 AND existencia > 0;

SELECT (core.usp_registrar_solicitud(
           (SELECT id_organizacion FROM core.organizaciones WHERE activa ORDER BY 1 LIMIT 1),
           ARRAY[1], ARRAY[99999],
           (SELECT id_organizacion FROM core.organizaciones WHERE activa ORDER BY 1 LIMIT 1))).*;

DO $$
DECLARE v_sol int;
BEGIN
    SELECT max(id_solicitud) INTO v_sol FROM core.solicitudes;
    BEGIN
        CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
        RAISE NOTICE 'ERROR: el surtido no debia pasar';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Error esperado: % (%)', SQLERRM, SQLSTATE;
    END;
    RAISE NOTICE 'Estado de la solicitud: %',
        (SELECT estado FROM core.solicitudes WHERE id_solicitud = v_sol);
    RAISE NOTICE 'Salidas generadas: %',
        (SELECT count(*) FROM core.salidas_lote s
           JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle
          WHERE d.id_solicitud = v_sol);
END $$;

ROLLBACK;
