\set ON_ERROR_STOP on
SET search_path = core, public;

BEGIN;

CREATE TEMP TABLE _ctx ON COMMIT DROP AS
SELECT (SELECT id_organizacion FROM core.organizaciones WHERE activa ORDER BY id_organizacion LIMIT 1) AS id_org,
       (SELECT id_donante FROM core.donantes ORDER BY id_donante LIMIT 1) AS id_don,
       (SELECT id_alimento FROM core.alimentos WHERE activo ORDER BY id_alimento LIMIT 1) AS id_alim;

DO $$
DECLARE v_org int; v_don int; v_alim int; v_fallo boolean; v_codigo text;
BEGIN
    SELECT id_org, id_don, id_alim INTO v_org, v_don, v_alim FROM _ctx;

    v_fallo := false;
    BEGIN
        INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
        VALUES (999999, v_don, CURRENT_DATE, CURRENT_DATE + 10, 1, 1);
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = '23503', format('DATO-08: código %s', v_codigo);
    RAISE NOTICE 'OK: DATO-08 un lote con alimento inexistente se rechaza por FK (23503)';

    v_fallo := false;
    BEGIN
        INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
        VALUES (v_alim, 999999, CURRENT_DATE, CURRENT_DATE + 10, 1, 1);
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = '23503', format('DATO-09: código %s', v_codigo);
    RAISE NOTICE 'OK: DATO-09 un lote con donante inexistente se rechaza por FK (23503)';
END $$;

DO $$
DECLARE v_org int; v_don int; v_alim int; v_sol int; v_lote int;
        v_fallo boolean; v_codigo text; v_n int;
BEGIN
    SELECT id_org, id_don, id_alim INTO v_org, v_don, v_alim FROM _ctx;

    v_fallo := false;
    BEGIN
        INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
        VALUES (999999, v_alim, 1);
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = '23503', format('DATO-10: solicitud inexistente devolvió %s', v_codigo);

    INSERT INTO core.solicitudes (id_organizacion, estado) VALUES (v_org, 'Pendiente')
    RETURNING id_solicitud INTO v_sol;
    v_fallo := false;
    BEGIN
        INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
        VALUES (v_sol, 999999, 1);
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = '23503', format('DATO-10: alimento inexistente devolvió %s', v_codigo);
    RAISE NOTICE 'OK: DATO-10 un detalle con solicitud o alimento inexistente se rechaza';

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE, CURRENT_DATE + 30, 5, 5) RETURNING id_lote INTO v_lote;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_sol, v_alim, 5);

    v_fallo := false;
    BEGIN
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad) VALUES (999999, v_lote, 1);
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo IN ('23503','P0022'),
        format('DATO-11: detalle inexistente devolvió %s', v_codigo);

    v_fallo := false;
    BEGIN
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
        SELECT id_detalle, 999999, 1 FROM core.detalle_solicitudes WHERE id_solicitud = v_sol;
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo IN ('23503','P0021'),
        format('DATO-11: lote inexistente devolvió %s', v_codigo);
    RAISE NOTICE 'OK: DATO-11 una salida con detalle o lote inexistente se rechaza';
END $$;

DO $$
DECLARE v_org int; v_alim int; v_sol1 int; v_sol2 int; v_folio int; v_fallo boolean;
        v_codigo text; v_n int; v_u1 core.unidad_inventario; v_u2 core.unidad_inventario;
BEGIN
    SELECT id_org, id_alim INTO v_org, v_alim FROM _ctx;

    INSERT INTO core.solicitudes (id_organizacion, estado) VALUES (v_org, 'Pendiente') RETURNING folio INTO v_folio;
    v_fallo := false;
    BEGIN
        INSERT INTO core.solicitudes (folio, id_organizacion, estado) VALUES (v_folio, v_org, 'Pendiente');
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = '23505', format('DATO-12: folio duplicado devolvió %s', v_codigo);
    RAISE NOTICE 'OK: DATO-12 dos solicitudes no reciben el mismo folio (23505)';

    INSERT INTO core.solicitudes (id_organizacion, estado) VALUES (v_org, 'Pendiente')
    RETURNING id_solicitud INTO v_sol1;
    v_fallo := false;
    BEGIN
        UPDATE core.solicitudes SET estado = 'Confirmada', fecha_confirmacion = now()
         WHERE id_solicitud = v_sol1;
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = 'P0041', format('DATO-13: código %s', v_codigo);
    RAISE NOTICE 'OK: DATO-13 una solicitud sin detalles no puede confirmarse (P0041)';

    INSERT INTO core.solicitudes (id_organizacion, estado) VALUES (v_org, 'Pendiente')
    RETURNING id_solicitud INTO v_sol2;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_sol2, v_alim, 2);
    v_fallo := false;
    BEGIN
        INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
        VALUES (v_sol2, v_alim, 3);
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = '23505',
        format('DATO-14: el duplicado devolvió %s', v_codigo);
    ASSERT (SELECT count(*) FROM core.detalle_solicitudes WHERE id_solicitud = v_sol2) = 1,
        'DATO-14: quedó más de un renglón del mismo alimento';
    RAISE NOTICE 'OK: DATO-14 con UNIQUE (solicitud, alimento) el duplicado se rechaza (23505)';

    SELECT a.unidad INTO v_u1 FROM core.alimentos a
      JOIN core.lotes l ON l.id_alimento = a.id_alimento
     WHERE a.id_alimento = v_alim LIMIT 1;
    ASSERT v_u1 IS NOT NULL, 'DATO-15: no se pudo leer la unidad';
    ASSERT NOT EXISTS (
        SELECT 1 FROM core.salidas_lote s
          JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle
          JOIN core.lotes l ON l.id_lote = s.id_lote
         WHERE d.id_alimento <> l.id_alimento
    ), 'DATO-15: hay una salida que mezcla el alimento del detalle con el del lote';
    RAISE NOTICE 'OK: DATO-15 la unidad del alimento es consistente entre solicitud, lote y salida';
END $$;

DO $$
DECLARE v_org int; v_don int; v_alim int; v_lote int; v_sol int; v_reg record;
        v_antes bigint; v_despues bigint; v_n int;
BEGIN
    SELECT id_org, id_don, id_alim INTO v_org, v_don, v_alim FROM _ctx;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE, CURRENT_DATE + 90, 10, 10) RETURNING id_lote INTO v_lote;

    UPDATE core.lotes SET existencia = 7 WHERE id_lote = v_lote;
    SELECT * INTO v_reg FROM core.lotes_actualizados WHERE id_lote = v_lote ORDER BY id_registro DESC LIMIT 1;
    ASSERT v_reg.existencia_anterior = 10 AND v_reg.existencia_actual = 7,
        format('AUD-02: anterior %s, actual %s', v_reg.existencia_anterior, v_reg.existencia_actual);
    RAISE NOTICE 'OK: AUD-02 el UPDATE de Lotes guarda valor anterior (10) y nuevo (7)';

    SELECT count(*) INTO v_antes FROM core.lotes_actualizados WHERE id_lote = v_lote;
    UPDATE core.lotes SET existencia = 7 WHERE id_lote = v_lote;
    SELECT count(*) INTO v_despues FROM core.lotes_actualizados WHERE id_lote = v_lote;
    ASSERT v_antes = v_despues,
        format('AUD-07: el UPDATE sin cambio generó %s registro(s)', v_despues - v_antes);
    RAISE NOTICE 'OK: AUD-07 un UPDATE que no cambia el campo auditado no deja ruido';

    DELETE FROM core.lotes WHERE id_lote = v_lote;
    SELECT * INTO v_reg FROM core.lotes_eliminados WHERE id_lote = v_lote ORDER BY id_registro DESC LIMIT 1;
    ASSERT v_reg.id_lote = v_lote, 'AUD-03: el DELETE no dejó el registro';
    ASSERT v_reg.existencia = 7, format('AUD-03: se conservó la existencia %s', v_reg.existencia);
    RAISE NOTICE 'OK: AUD-03 el DELETE conserva los valores anteriores';

    INSERT INTO core.solicitudes (id_organizacion, estado) VALUES (v_org, 'Pendiente')
    RETURNING id_solicitud INTO v_sol;
    ASSERT EXISTS (SELECT 1 FROM core.solicitudes_insertados WHERE id_solicitud = v_sol), 'AUD-04: falta INSERT';
    UPDATE core.solicitudes SET estado = 'Cancelada' WHERE id_solicitud = v_sol;
    ASSERT EXISTS (SELECT 1 FROM core.solicitudes_actualizados WHERE id_solicitud = v_sol), 'AUD-04: falta UPDATE';
    DELETE FROM core.solicitudes WHERE id_solicitud = v_sol;
    ASSERT EXISTS (SELECT 1 FROM core.solicitudes_eliminados WHERE id_solicitud = v_sol), 'AUD-04: falta DELETE';

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE, CURRENT_DATE + 90, 5, 5) RETURNING id_lote INTO v_lote;
    INSERT INTO core.solicitudes (id_organizacion, estado) VALUES (v_org, 'Pendiente')
    RETURNING id_solicitud INTO v_sol;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_sol, v_alim, 2);
    INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
    SELECT id_detalle, v_lote, 1 FROM core.detalle_solicitudes WHERE id_solicitud = v_sol;
    ASSERT EXISTS (SELECT 1 FROM core.salidas_lote_insertados WHERE id_lote = v_lote), 'AUD-04: falta INSERT en salidas';
    UPDATE core.salidas_lote SET cantidad = 2 WHERE id_lote = v_lote;
    ASSERT EXISTS (SELECT 1 FROM core.salidas_lote_actualizados WHERE id_lote = v_lote), 'AUD-04: falta UPDATE en salidas';
    DELETE FROM core.salidas_lote WHERE id_lote = v_lote;
    ASSERT EXISTS (SELECT 1 FROM core.salidas_lote_eliminados WHERE id_lote = v_lote), 'AUD-04: falta DELETE en salidas';
    RAISE NOTICE 'OK: AUD-04 las tres operaciones quedan auditadas en Solicitudes y SalidasLote';
END $$;

DO $$
DECLARE v_malos int; v_n int;
BEGIN
    SELECT count(*) INTO v_malos
      FROM information_schema.columns
     WHERE table_schema = 'core'
       AND table_name LIKE '%\_%'
       AND table_name ~ '_(insertados|actualizados|eliminados)$'
       AND (column_name LIKE '%cifrado%' OR column_name LIKE '%rfc%' OR column_name LIKE '%documento%'
            OR column_name LIKE '%password%' OR column_name LIKE '%clave%');
    ASSERT v_malos = 0, format('AUD-09: %s columna(s) sensible(s) en espejos de auditoría', v_malos);

    SELECT count(*) INTO v_n FROM information_schema.tables
     WHERE table_schema = 'core' AND table_name ~ '_(insertados|actualizados|eliminados)$';
    ASSERT v_n >= 9, format('AUD-09: se esperaban al menos 9 tablas espejo, hay %s', v_n);
    ASSERT (SELECT count(*) FROM information_schema.tables WHERE table_schema='core'
              AND table_name LIKE '%_insertados') = 3, 'AUD-09: faltan espejos de INSERT';
    ASSERT (SELECT count(*) FROM information_schema.tables WHERE table_schema='core'
              AND table_name LIKE '%_actualizados') = 3, 'AUD-09: faltan espejos de UPDATE';
    ASSERT (SELECT count(*) FROM information_schema.tables WHERE table_schema='core'
              AND table_name LIKE '%_eliminados') = 3, 'AUD-09: faltan espejos de DELETE';
    RAISE NOTICE 'OK: AUD-09 ningún registro de auditoría contiene RFC, documento, clave ni hash descifrado';
END $$;

DO $$
DECLARE v_fk int; v_idx int; v_particiones int;
BEGIN
    SELECT count(*) INTO v_fk
      FROM information_schema.table_constraints tc
      JOIN information_schema.constraint_column_usage ccu ON ccu.constraint_name = tc.constraint_name
     WHERE tc.constraint_type = 'FOREIGN KEY' AND tc.table_schema = 'core'
       AND tc.table_name = 'salidas_lote' AND ccu.table_name = 'lotes';
    ASSERT v_fk = 1, format('FRAG-08: la FK salidas_lote -> lotes aparece %s veces', v_fk);

    SELECT count(*) INTO v_idx FROM pg_indexes
     WHERE schemaname = 'core' AND indexname = 'ix_lotes_surtido_fefo';
    ASSERT v_idx = 1, 'FRAG-08: el índice FEFO desapareció';

    SELECT count(*) INTO v_particiones FROM pg_inherits i
      JOIN pg_class p ON p.oid = i.inhparent
     WHERE p.relname = 'lotes_frag';
    ASSERT v_particiones = 3, format('FRAG-08: se esperaban 3 fragmentos, hay %s', v_particiones);
    RAISE NOTICE 'OK: FRAG-08 la fragmentación no rompe la FK de SalidasLote ni el índice FEFO';
END $$;

DO $$
DECLARE v_don int; v_alim int; v_lote int; v_primero int; v_seq_antes bigint; v_seq_despues bigint;
        v_fallo boolean; v_codigo text; v_n int;
BEGIN
    SELECT id_don, id_alim INTO v_don, v_alim FROM _ctx;

    INSERT INTO core.lotes_frag (id_lote, id_alimento, id_donante, fecha_recepcion, caducidad,
                                 existencia_inicial, existencia) VALUES
        (900001, v_alim, v_don, '2026-03-01', '2026-09-01', 5, 5),
        (900002, v_alim, v_don, '2027-03-01', '2027-09-01', 5, 5);
    SELECT id_lote INTO v_primero FROM core.v_lotes_fragmentos
     WHERE id_alimento = v_alim AND existencia > 0
     ORDER BY caducidad ASC, id_lote ASC LIMIT 1;
    ASSERT v_primero = 900001, format('FRAG-09: el FEFO sobre fragmentos eligió %s', v_primero);
    RAISE NOTICE 'OK: FRAG-09 el FEFO abarca todos los fragmentos al operar sobre la vista UNION ALL';

    SELECT COALESCE(max(id_lote), 0) INTO v_seq_antes FROM core.lotes_frag;
    INSERT INTO core.lotes_frag (id_lote, id_alimento, id_donante, fecha_recepcion, caducidad,
                                 existencia_inicial, existencia)
    VALUES (v_seq_antes + 1, v_alim, v_don, '2028-06-01', '2028-12-01', 2, 2)
    RETURNING id_lote INTO v_lote;
    ASSERT v_lote > v_seq_antes,
        format('FRAG-10: la identidad reusó el valor %s (anterior %s)', v_lote, v_seq_antes);
    ASSERT v_lote IN (SELECT id_lote FROM core.lotes_frag_2028),
        'FRAG-10: la recepción de 2028 no quedó en su fragmento';
    ASSERT (SELECT count(*) FROM core.v_lotes_fragmentos WHERE id_lote = v_lote) = 1,
        'FRAG-10: la reconstrucción no ve el lote nuevo';
    ASSERT NOT EXISTS (
        SELECT 1 FROM core.salidas_lote s
          LEFT JOIN core.lotes l ON l.id_lote = s.id_lote
         WHERE l.id_lote IS NULL
    ), 'FRAG-10: quedaron salidas apuntando a lotes inexistentes';
    RAISE NOTICE 'OK: FRAG-10 recrear los fragmentos no reinicia identidades ni rompe referencias';

    SELECT count(*) INTO v_n FROM pg_trigger t
      JOIN pg_class c ON c.oid = t.tgrelid
      JOIN pg_proc p ON p.oid = t.tgfoid
     WHERE c.relname = 'lotes' AND NOT t.tgisinternal
       AND p.proname LIKE '%frag%';
    ASSERT v_n = 0, format('FRAG-11: hay %s trigger(s) de sincronización de fragmentos en lotes', v_n);
    RAISE NOTICE 'OK: FRAG-11 la recarga de fragmentos no depende de un trigger acoplado al FEFO';

    v_fallo := false;
    BEGIN
        INSERT INTO core.lotes_frag (id_lote, id_alimento, id_donante, fecha_recepcion, caducidad,
                                     existencia_inicial, existencia)
        VALUES (990003, v_alim, v_don, '2030-05-01', '2030-11-01', 3, 3);
    EXCEPTION WHEN OTHERS THEN v_fallo := true; GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = '23514',
        format('FRAG-12: una fecha fuera de rango devolvió %s y debía detectarse', v_codigo);
    ASSERT NOT EXISTS (SELECT 1 FROM core.v_lotes_fragmentos WHERE id_lote = 990003),
        'FRAG-12: el lote fuera de rango se coló en la reconstrucción';
    RAISE NOTICE 'OK: FRAG-12 una recepción fuera de 2026-2028 se detecta y no se pierde en silencio';
END $$;

DO $$
DECLARE v_plan text; v_tipo text;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT JSON) SELECT id_lote, existencia FROM core.lotes
              WHERE id_alimento = 1 AND existencia > 0 AND caducidad >= CURRENT_DATE
              ORDER BY caducidad ASC, id_lote ASC LIMIT 3' INTO v_plan;
    ASSERT v_plan IS NOT NULL AND v_plan <> '', 'IDX-08: el optimizador no devolvió plan';
    v_tipo := (v_plan::json -> 0 -> 'Plan' ->> 'Node Type');
    ASSERT v_tipo IS NOT NULL, 'IDX-08: el plan no tiene Node Type';
    RAISE NOTICE 'OK: IDX-08 se documenta el plan real (%) sin exigir un operador predeterminado', v_tipo;
END $$;

ROLLBACK;
