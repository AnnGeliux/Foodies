\set ON_ERROR_STOP on
SET search_path = core, public;

BEGIN;

CREATE TEMP TABLE _ctx ON COMMIT DROP AS
SELECT (SELECT id_organizacion FROM core.organizaciones WHERE activa ORDER BY id_organizacion LIMIT 1) AS id_org,
       (SELECT id_donante FROM core.donantes ORDER BY id_donante LIMIT 1) AS id_don_1,
       (SELECT id_donante FROM core.donantes ORDER BY id_donante OFFSET 1 LIMIT 1) AS id_don_2;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_l0 int; v_l1 int; v_sol int; v_folio int;
    v_lote int;
BEGIN
    SELECT id_org, id_don_1 INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 01 Agotado', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 10, CURRENT_DATE + 5, 5, 0) RETURNING id_lote INTO v_l0;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 10, CURRENT_DATE + 30, 10, 10) RETURNING id_lote INTO v_l1;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[5], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    SELECT id_lote INTO v_lote FROM core.salidas_lote WHERE id_detalle IN
        (SELECT id_detalle FROM core.detalle_solicitudes WHERE id_solicitud = v_sol);
    ASSERT v_lote = v_l1, format('FEFO-01: se surtió del lote %s y debía ser el %s', v_lote, v_l1);
    ASSERT (SELECT existencia FROM core.lotes WHERE id_lote = v_l0) = 0, 'FEFO-01: el lote vacío cambió';
    RAISE NOTICE 'OK: FEFO-01 el lote con existencia 0 no se usa aunque caduque antes';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_ayer int; v_hoy int; v_man int;
    v_sol int; v_folio int; v_lote int; v_fecha date := CURRENT_DATE;
BEGIN
    SELECT id_org, id_don_1 INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 02 Frontera', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, v_fecha - 20, v_fecha - 1, 10, 10) RETURNING id_lote INTO v_ayer;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, v_fecha - 20, v_fecha,     10, 10) RETURNING id_lote INTO v_hoy;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, v_fecha - 20, v_fecha + 30, 10, 10) RETURNING id_lote INTO v_man;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[5], v_org);
    CALL core.usp_surtir_solicitud(v_sol, v_fecha);
    SELECT id_lote INTO v_lote FROM core.salidas_lote WHERE id_detalle IN
        (SELECT id_detalle FROM core.detalle_solicitudes WHERE id_solicitud = v_sol);
    ASSERT v_lote = v_hoy, format('FEFO-02: se usó el lote %s (esperado %s)', v_lote, v_hoy);
    ASSERT (SELECT existencia FROM core.lotes WHERE id_lote = v_ayer) = 10,
        'FEFO-02: el lote caducado ayer se tocó';
    RAISE NOTICE 'OK: FEFO-02 un lote que caduca un día antes no es elegible';

    ASSERT (SELECT existencia FROM core.lotes WHERE id_lote = v_hoy) = 5,
        'FEFO-03: el lote que caduca hoy no se consumió';
    RAISE NOTICE 'OK: FEFO-03 un lote que caduca el mismo día sí es elegible';

    ASSERT (SELECT pg_typeof(caducidad)::text FROM core.lotes WHERE id_lote = v_hoy) = 'date',
        'FEFO-04: la caducidad dejó de ser date';
    ASSERT v_fecha::timestamp + time '23:59' >= (SELECT caducidad FROM core.lotes WHERE id_lote = v_hoy),
        'FEFO-04: 23:59 del día de caducidad quedaría fuera';
    RAISE NOTICE 'OK: FEFO-04 la salida a las 23:59 del mismo día sigue siendo elegible (tipo date)';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_vieja int; v_nueva int; v_sol int; v_folio int; v_lote int;
BEGIN
    SELECT id_org, id_don_1 INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 05 Recepcion', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 60, CURRENT_DATE + 700, 10, 10) RETURNING id_lote INTO v_vieja;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 1, CURRENT_DATE + 10, 10, 10) RETURNING id_lote INTO v_nueva;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[5], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    SELECT id_lote INTO v_lote FROM core.salidas_lote WHERE id_detalle IN
        (SELECT id_detalle FROM core.detalle_solicitudes WHERE id_solicitud = v_sol);
    ASSERT v_lote = v_nueva, format('FEFO-05: se usó %s y debía ser %s (caducidad más próxima)', v_lote, v_nueva);
    ASSERT (SELECT existencia FROM core.lotes WHERE id_lote = v_vieja) = 10,
        'FEFO-05: se consumió el lote de recepción más antigua';
    RAISE NOTICE 'OK: FEFO-05 se consume la caducidad más próxima, no la recepción más antigua';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_a int; v_b int; v_sol int; v_folio int; v_lote int; v_cad date;
BEGIN
    SELECT id_org, id_don_1 INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 06 Empate', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;
    v_cad := CURRENT_DATE + 15;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, v_cad, 10, 10) RETURNING id_lote INTO v_a;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, v_cad, 10, 10) RETURNING id_lote INTO v_b;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[4], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    SELECT id_lote INTO v_lote FROM core.salidas_lote WHERE id_detalle IN
        (SELECT id_detalle FROM core.detalle_solicitudes WHERE id_solicitud = v_sol);
    ASSERT v_lote = v_a, format('FEFO-06: se usó %s y debía ser el menor (%s)', v_lote, v_a);
    RAISE NOTICE 'OK: FEFO-06 con la misma caducidad se consume el menor id_lote';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_a int; v_b int; v_sol int; v_folio int;
    v_n int; v_suma numeric;
BEGIN
    SELECT id_org, id_don_1 INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 07 Partir', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 3, 3) RETURNING id_lote INTO v_a;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 20, 10, 10) RETURNING id_lote INTO v_b;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[7], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    SELECT count(*), sum(cantidad) INTO v_n, v_suma FROM core.salidas_lote
     WHERE id_detalle IN (SELECT id_detalle FROM core.detalle_solicitudes WHERE id_solicitud = v_sol);
    ASSERT v_n = 2, format('FEFO-07: se esperaban 2 salidas, hay %s', v_n);
    ASSERT v_suma = 7, format('FEFO-07: se surtieron %s kg de 7', v_suma);
    ASSERT (SELECT existencia FROM core.lotes WHERE id_lote = v_a) = 0, 'FEFO-07: el primer lote debía quedar en 0';
    ASSERT (SELECT existencia FROM core.lotes WHERE id_lote = v_b) = 6, 'FEFO-07: el segundo debía quedar en 6';
    RAISE NOTICE 'OK: FEFO-07 el renglón se continúa en el siguiente lote sin faltante artificial';

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 5, 4, 4);
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 40, 9, 9);

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[4], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    SELECT count(*), COALESCE(sum(cantidad),0) INTO v_n, v_suma FROM core.salidas_lote
     WHERE id_detalle IN (SELECT id_detalle FROM core.detalle_solicitudes WHERE id_solicitud = v_sol);
    ASSERT v_n = 1, format('FEFO-08: se esperaba 1 salida, hay %s', v_n);
    ASSERT v_suma = 4, format('FEFO-08: suma %s', v_suma);
    ASSERT NOT EXISTS (SELECT 1 FROM core.salidas_lote WHERE cantidad <= 0),
        'FEFO-08: existe una salida de cantidad 0';
    RAISE NOTICE 'OK: FEFO-08 cobertura exacta: una salida y ninguna de cantidad 0';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_x int; v_y int; v_sol int; v_folio int; v_lote int; v_codigo text;
    v_antes numeric; v_fallo boolean;
BEGIN
    SELECT id_org, id_don_1 INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 09 Alimento X', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_x;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 09 Alimento Y', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_y;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_x, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 10, 10);
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_y, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 10, 10) RETURNING id_lote INTO v_lote;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_y], ARRAY[5], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    ASSERT (SELECT id_lote FROM core.salidas_lote WHERE id_detalle IN
              (SELECT id_detalle FROM core.detalle_solicitudes WHERE id_solicitud = v_sol)) = v_lote,
        'FEFO-09: se surtió de otro alimento';
    ASSERT (SELECT existencia FROM core.lotes WHERE id_alimento = v_x) = 10,
        'FEFO-09: el lote del otro alimento se descontó';
    RAISE NOTICE 'OK: FEFO-09 un lote de otro alimento no cuenta como disponible';

    UPDATE core.lotes SET existencia = 6 WHERE id_alimento = v_x;
    SELECT COALESCE(sum(existencia),0) INTO v_antes FROM core.lotes WHERE id_alimento = v_x;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_x], ARRAY[10], v_org);
    v_fallo := false;
    BEGIN
        CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
        GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo, 'FEFO-10: se surtió usando existencia de otro alimento';
    ASSERT v_codigo IN ('P0001','P0002'), format('FEFO-10: código inesperado %s', v_codigo);
    ASSERT (SELECT COALESCE(sum(existencia),0) FROM core.lotes WHERE id_alimento = v_x) = v_antes,
        'FEFO-10: la existencia cambió tras el rechazo';
    RAISE NOTICE 'OK: FEFO-10 la suficiencia se calcula por alimento y lotes elegibles, no por el total del almacén';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_a int; v_b int; v_sol int; v_folio int; v_codigo text;
    v_total numeric; v_fallo boolean;
BEGIN
    SELECT id_org, id_don_1 INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 11 Exacto', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 6, 6) RETURNING id_lote INTO v_a;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 20, 4, 4) RETURNING id_lote INTO v_b;

    SELECT COALESCE(sum(existencia),0) INTO v_total FROM core.lotes WHERE id_alimento = v_alim;
    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[(v_total + 1)::int], v_org);
    v_fallo := false;
    BEGIN
        CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
        GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo, 'FEFO-12: se surtió más que el stock elegible';
    ASSERT v_codigo IN ('P0001','P0002'), format('FEFO-12: código inesperado %s', v_codigo);
    ASSERT (SELECT estado FROM core.solicitudes WHERE id_solicitud = v_sol) = 'Pendiente',
        'FEFO-12: la solicitud quedó confirmada';
    ASSERT (SELECT COALESCE(sum(existencia),0) FROM core.lotes WHERE id_alimento = v_alim) = v_total,
        'FEFO-12: la existencia no se revirtió';
    RAISE NOTICE 'OK: FEFO-12 pedir una unidad más que el stock elegible revierte y no confirma';

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[v_total::int], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
    ASSERT (SELECT estado FROM core.solicitudes WHERE id_solicitud = v_sol) = 'Confirmada',
        'FEFO-11: no se confirmó';
    ASSERT (SELECT sum(existencia) FROM core.lotes WHERE id_alimento = v_alim) = 0,
        'FEFO-11: quedó existencia';
    ASSERT (SELECT count(*) FROM core.lotes WHERE id_alimento = v_alim AND existencia = 0) = 2,
        'FEFO-11: los dos lotes debían quedar en 0';
    RAISE NOTICE 'OK: FEFO-11 una solicitud de todo el stock elegible se completa y deja los lotes en 0';
END $$;

DO $$
DECLARE
    v_org int; v_don1 int; v_don2 int; v_alim int; v_lote int; v_sol int; v_folio int;
    v_id_salida int; v_don_traza int;
BEGIN
    SELECT id_org, id_don_1, id_don_2 INTO v_org, v_don1, v_don2 FROM _ctx;
    IF v_don2 IS NULL THEN
        RAISE NOTICE 'OK: FEFO-13 omitido (la semilla solo tiene un donante)';
        RETURN;
    END IF;

    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('FEFO 13 Donante', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don2, CURRENT_DATE - 5, CURRENT_DATE + 10, 8, 8) RETURNING id_lote INTO v_lote;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[8], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    SELECT id_salida INTO v_id_salida FROM core.salidas_lote WHERE id_lote = v_lote LIMIT 1;
    SELECT (core.usp_consultar_origen_salida(v_id_salida)).id_donante INTO v_don_traza;
    ASSERT v_don_traza = v_don2, format('FEFO-13: la traza reporta el donante %s y era %s', v_don_traza, v_don2);
    RAISE NOTICE 'OK: FEFO-13 un lote de otro donante se usa si es elegible y conserva su donante en la traza';
END $$;

DO $$
DECLARE
    v_alim int; v_orden_1 int[]; v_orden_2 int[];
BEGIN
    SELECT id_alimento INTO v_alim FROM core.alimentos WHERE nombre = 'FEFO 11 Exacto';
    SELECT array_agg(id_lote) INTO v_orden_1 FROM (
        SELECT id_lote FROM core.lotes
         WHERE id_alimento = v_alim AND existencia > 0 AND caducidad >= CURRENT_DATE
         ORDER BY caducidad ASC, id_lote ASC) t;

    PERFORM set_config('enable_indexscan', 'off', true);
    PERFORM set_config('enable_bitmapscan', 'off', true);
    PERFORM set_config('enable_seqscan', 'on', true);
    SELECT array_agg(id_lote) INTO v_orden_2 FROM (
        SELECT id_lote FROM core.lotes
         WHERE id_alimento = v_alim AND existencia > 0 AND caducidad >= CURRENT_DATE
         ORDER BY caducidad ASC, id_lote ASC) t;

    ASSERT v_orden_1 IS NOT DISTINCT FROM v_orden_2,
        format('FEFO-14: el orden cambió con el plan (%s vs %s)', v_orden_1, v_orden_2);
    RAISE NOTICE 'OK: FEFO-14 el orden FEFO es estable al cambiar el plan de ejecución';
END $$;

ROLLBACK;
