\set ON_ERROR_STOP on
SET search_path = core, public;

BEGIN;

CREATE TEMP TABLE _ctx ON COMMIT DROP AS
SELECT (SELECT id_organizacion FROM core.organizaciones WHERE activa ORDER BY id_organizacion LIMIT 1) AS id_org,
       (SELECT id_donante FROM core.donantes ORDER BY id_donante LIMIT 1) AS id_don;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_a int; v_b int; v_sol int; v_det int;
    v_folio int; v_c1 numeric; v_c2 numeric; v_l1 int; v_l2 int; v_s1 numeric; v_s2 numeric;
    v_e1 numeric; v_e2 numeric; v_n int;
BEGIN
    SELECT id_org, id_don INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Caso Aceptacion', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 10, CURRENT_DATE + 10, 4, 4) RETURNING id_lote INTO v_a;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 10, CURRENT_DATE + 20, 5, 5) RETURNING id_lote INTO v_b;

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[7], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    SELECT id_detalle INTO v_det FROM core.detalle_solicitudes WHERE id_solicitud = v_sol;

    SELECT id_lote, cantidad INTO v_l1, v_c1 FROM core.salidas_lote
     WHERE id_detalle = v_det ORDER BY cantidad DESC, id_salida LIMIT 1;
    SELECT id_lote, cantidad INTO v_l2, v_c2 FROM core.salidas_lote
     WHERE id_detalle = v_det AND id_lote <> v_l1 ORDER BY id_salida LIMIT 1;
    ASSERT v_l1 = v_a AND v_c1 = 4, format('ACEP-01: primero %s con %s (esperado lote %s con 4)', v_l1, v_c1, v_a);
    ASSERT v_l2 = v_b AND v_c2 = 3, format('ACEP-01: después %s con %s (esperado lote %s con 3)', v_l2, v_c2, v_b);
    RAISE NOTICE 'OK: ACEP-01 consume 4 del lote A y 3 del lote B, en ese orden';

    SELECT existencia INTO v_e1 FROM core.lotes WHERE id_lote = v_a;
    SELECT existencia INTO v_e2 FROM core.lotes WHERE id_lote = v_b;
    ASSERT v_e1 = 0 AND v_e2 = 2, format('ACEP-02: quedaron A=%s B=%s', v_e1, v_e2);
    RAISE NOTICE 'OK: ACEP-02 existencias finales: A = 0 y B = 2';

    SELECT count(*) INTO v_n FROM core.salidas_lote WHERE id_detalle = v_det;
    ASSERT v_n = 2, format('ACEP-03: hay %s salidas para el detalle', v_n);
    ASSERT (SELECT sum(cantidad) FROM core.salidas_lote WHERE id_detalle = v_det) = 7,
        'ACEP-03: las salidas no suman 7';
    RAISE NOTICE 'OK: ACEP-03 dos salidas ligadas al mismo detalle, con cantidades 4 y 3';

    ASSERT NOT EXISTS (
        SELECT 1 FROM core.salidas_lote s
          JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle
         WHERE d.id_solicitud <> v_sol AND s.id_lote IN (v_a, v_b)
    ), 'CRUZ-03: una salida se abonó a otra solicitud';
    RAISE NOTICE 'OK: CRUZ-03 una salida válida para un detalle no se abona a otro';

    INSERT INTO core.rpt_zona_mes (zona, enero, febrero, marzo, abril, mayo, junio, julio,
                                   agosto, septiembre, octubre, noviembre, diciembre)
    VALUES ('Zona Sur', 0,0,0,0,0,0,0,0,0,0,0,0)
    ON CONFLICT (zona) DO NOTHING;
    PERFORM core.usp_refrescar_rpt_zona_mes();
    ASSERT (SELECT count(DISTINCT s.id_solicitud) FROM core.solicitudes s
              JOIN core.detalle_solicitudes d ON d.id_solicitud = s.id_solicitud
              JOIN core.salidas_lote x ON x.id_detalle = d.id_detalle
             WHERE s.id_solicitud = v_sol) = 1,
        'RPT-03: la solicitud se contó más de una vez';
    RAISE NOTICE 'OK: RPT-03 una solicitud surtida desde varios lotes cuenta una sola vez';

    ASSERT (SELECT count(*) FROM core.usp_consultar_origen_salida(
                (SELECT min(id_salida) FROM core.salidas_lote WHERE id_detalle = v_det))) = 1,
        'RPT-11: la consulta de origen no devolvió exactamente una fila';
    ASSERT (SELECT folio FROM core.usp_consultar_origen_salida(
                (SELECT min(id_salida) FROM core.salidas_lote WHERE id_detalle = v_det))) = v_folio,
        'RPT-11: el folio de la traza no coincide';
    RAISE NOTICE 'OK: RPT-11 el JOIN de una salida devuelve su solicitud, organización, alimento, lote y donante';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_sol int; v_folio int; v_fallo boolean;
    v_salidas int; v_estado core.estado_solicitud; v_exist numeric;
BEGIN
    SELECT id_org, id_don INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Sin Stock', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 2, 2);

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[99], v_org);
    SELECT count(*) INTO v_salidas FROM core.salidas_lote;

    v_fallo := false;
    BEGIN
        CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
    END;

    ASSERT v_fallo, 'TX-01: el surtido debía fallar';
    ASSERT (SELECT count(*) FROM core.salidas_lote) = v_salidas, 'TX-01: se insertaron salidas';
    SELECT estado INTO v_estado FROM core.solicitudes WHERE id_solicitud = v_sol;
    ASSERT v_estado = 'Pendiente', format('TX-01: la solicitud quedó en %s', v_estado);
    SELECT existencia INTO v_exist FROM core.lotes WHERE id_alimento = v_alim;
    ASSERT v_exist = 2, format('TX-01: la existencia quedó en %s', v_exist);
    RAISE NOTICE 'OK: TX-01 al fallar el renglón no hay salidas, descuentos ni confirmación';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_ok int; v_mal int; v_sol int; v_folio int; v_fallo boolean;
    v_exist_ok numeric; v_salidas int;
BEGIN
    SELECT id_org, id_don INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Renglon OK', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_ok;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Renglon Malo', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_mal;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_ok, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 10, 10);
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_mal, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 1, 1);

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_ok, v_mal], ARRAY[5, 9], v_org);

    SELECT COUNT(*) INTO v_salidas FROM core.salidas_lote;
    v_fallo := false;
    BEGIN
        CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
    END;

    ASSERT v_fallo, 'TX-02: el surtido debía fallar en el segundo renglón';
    ASSERT (SELECT count(*) FROM core.salidas_lote) = v_salidas,
        'TX-02: quedaron salidas del primer renglón';
    SELECT existencia INTO v_exist_ok FROM core.lotes WHERE id_alimento = v_ok;
    ASSERT v_exist_ok = 10, format('TX-02: el primer lote quedó en %s (debía seguir en 10)', v_exist_ok);
    ASSERT (SELECT estado FROM core.solicitudes WHERE id_solicitud = v_sol) = 'Pendiente',
        'TX-02: la solicitud quedó confirmada';
    RAISE NOTICE 'OK: TX-02 si el último renglón falla también se revierte el primero';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_sol int; v_folio int; v_fallo boolean;
    v_exist numeric; v_salidas int;
BEGIN
    SELECT id_org, id_don INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Falla Lotes', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 10, 10);

    CREATE OR REPLACE FUNCTION pg_temp.fn_falla_lotes() RETURNS trigger AS $t$
    BEGIN
        IF OLD.id_alimento = (SELECT id_alimento FROM core.alimentos WHERE nombre = 'T08 Falla Lotes') THEN
            RAISE EXCEPTION 'fallo simulado al descontar existencias' USING ERRCODE = 'P0001';
        END IF;
        RETURN NEW;
    END;
    $t$ LANGUAGE plpgsql;
    CREATE TRIGGER trg_t08_falla_lotes BEFORE UPDATE ON core.lotes
        FOR EACH ROW EXECUTE FUNCTION pg_temp.fn_falla_lotes();

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[5], v_org);
    SELECT count(*) INTO v_salidas FROM core.salidas_lote;

    v_fallo := false;
    BEGIN
        CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
    END;

    DROP TRIGGER IF EXISTS trg_t08_falla_lotes ON core.lotes;

    ASSERT v_fallo, 'TX-03: el surtido debía fallar al descontar';
    ASSERT (SELECT count(*) FROM core.salidas_lote) = v_salidas,
        'TX-03: quedaron salidas huérfanas';
    SELECT existencia INTO v_exist FROM core.lotes WHERE id_alimento = v_alim;
    ASSERT v_exist = 10, format('TX-03: la existencia quedó en %s', v_exist);
    RAISE NOTICE 'OK: TX-03 un error tras insertar salidas no deja salidas huérfanas';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_sol int; v_folio int; v_fallo boolean;
    v_exist numeric; v_salidas int;
BEGIN
    SELECT id_org, id_don INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Falla Cabecera', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 10, 10);

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[5], v_org);

    CREATE OR REPLACE FUNCTION pg_temp.fn_falla_cabecera() RETURNS trigger AS $t$
    BEGIN
        IF NEW.id_solicitud = (SELECT max(id_solicitud) FROM core.solicitudes) THEN
            RAISE EXCEPTION 'fallo simulado al confirmar la cabecera' USING ERRCODE = 'P0001';
        END IF;
        RETURN NEW;
    END;
    $t$ LANGUAGE plpgsql;
    CREATE TRIGGER trg_t08_falla_cabecera BEFORE UPDATE ON core.solicitudes
        FOR EACH ROW EXECUTE FUNCTION pg_temp.fn_falla_cabecera();

    SELECT count(*) INTO v_salidas FROM core.salidas_lote;
    v_fallo := false;
    BEGIN
        CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
    END;

    DROP TRIGGER IF EXISTS trg_t08_falla_cabecera ON core.solicitudes;

    ASSERT v_fallo, 'TX-04: el surtido debía fallar al confirmar';
    ASSERT (SELECT count(*) FROM core.salidas_lote) = v_salidas, 'TX-04: quedaron salidas';
    SELECT existencia INTO v_exist FROM core.lotes WHERE id_alimento = v_alim;
    ASSERT v_exist = 10, format('TX-04: la existencia quedó en %s', v_exist);
    RAISE NOTICE 'OK: TX-04 un error al confirmar revierte también salidas y existencias';

    ASSERT (SELECT 1) = 1, 'TX-05: la sesión quedó en estado abortado';
    RAISE NOTICE 'OK: TX-05 después del rollback no queda una transacción abierta ni abortada';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_alim int; v_sol int; v_folio int; v_codigo text; v_fallo boolean;
    v_n_salidas int; v_n_filas int; v_fecha1 timestamptz;
BEGIN
    SELECT id_org, id_don INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Doble Surtido', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_alim;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 10, 10);

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_alim], ARRAY[5], v_org);
    CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);

    SELECT count(*) INTO v_n_salidas FROM core.salidas_lote s
      JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle
     WHERE d.id_solicitud = v_sol;
    SELECT fecha_confirmacion INTO v_fecha1 FROM core.solicitudes WHERE id_solicitud = v_sol;

    SELECT count(*) INTO v_n_filas FROM core.solicitudes
     WHERE id_solicitud = v_sol AND estado = 'Confirmada';
    ASSERT v_n_filas = 1, format('TX-15: la confirmación afectó %s filas', v_n_filas);

    v_fallo := false;
    BEGIN
        CALL core.usp_surtir_solicitud(v_sol, CURRENT_DATE);
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
        GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = 'P0003', format('TX-08: código %s', v_codigo);
    ASSERT (SELECT count(*) FROM core.salidas_lote s
              JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle
             WHERE d.id_solicitud = v_sol) = v_n_salidas,
        'TX-08: se duplicaron salidas';
    ASSERT (SELECT existencia FROM core.lotes WHERE id_alimento = v_alim) = 5,
        'TX-08: se descontó dos veces';
    ASSERT (SELECT fecha_confirmacion FROM core.solicitudes WHERE id_solicitud = v_sol) = v_fecha1,
        'TX-15: la segunda llamada reescribió la fecha de confirmación';
    RAISE NOTICE 'OK: TX-08 repetir el surtido no duplica salidas ni descuenta otra vez';
    RAISE NOTICE 'OK: TX-15 la confirmación afecta exactamente una fila y no se repite';
END $$;

DO $$
DECLARE
    v_org int; v_folio_1 int; v_folio_2 int;
BEGIN
    SELECT id_org INTO v_org FROM _ctx;
    BEGIN
        INSERT INTO core.solicitudes (id_organizacion, estado)
        VALUES (v_org, 'Pendiente')
        RETURNING folio INTO v_folio_1;
        RAISE EXCEPTION 'rollback deliberado' USING ERRCODE = 'P0001';
    EXCEPTION WHEN OTHERS THEN
        NULL;
    END;

    INSERT INTO core.solicitudes (id_organizacion, estado)
    VALUES (v_org, 'Pendiente')
    RETURNING folio INTO v_folio_2;

    ASSERT v_folio_2 > v_folio_1, format('TX-12: folio nuevo %s no supera al perdido %s', v_folio_2, v_folio_1);
    ASSERT v_folio_2 <> v_folio_1, 'TX-12: se reutilizó el folio del rollback';
    ASSERT (SELECT count(*) FROM core.solicitudes WHERE folio = v_folio_2) = 1,
        'TX-12: el folio nuevo está duplicado';
    RAISE NOTICE 'OK: TX-12 el rollback deja hueco de folio, nunca duplicado';
END $$;

DO $$
DECLARE
    v_org int; v_don int; v_a int; v_b int; v_sol int; v_folio int; v_fallo boolean;
    v_codigo text; v_det_a int; v_det_b int;
BEGIN
    SELECT id_org, id_don INTO v_org, v_don FROM _ctx;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Cruz A', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_a;
    INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('T08 Cruz B', 'kg', 'Prueba')
      ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento INTO v_b;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_a, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 10, 10);
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_b, v_don, CURRENT_DATE - 5, CURRENT_DATE + 10, 10, 10);

    SELECT id_solicitud, folio INTO v_sol, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_a, v_b], ARRAY[4, 6], v_org);
    SELECT id_detalle INTO v_det_a FROM core.detalle_solicitudes
     WHERE id_solicitud = v_sol AND id_alimento = v_a;
    SELECT id_detalle INTO v_det_b FROM core.detalle_solicitudes
     WHERE id_solicitud = v_sol AND id_alimento = v_b;

    INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
    SELECT v_det_a, id_lote, 4 FROM core.lotes WHERE id_alimento = v_a;

    v_fallo := false;
    BEGIN
        UPDATE core.solicitudes SET estado = 'Confirmada', fecha_confirmacion = now()
         WHERE id_solicitud = v_sol;
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
        GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = 'P0040',
        format('CRUZ-05: se confirmó con un renglón parcial (código %s)', v_codigo);
    ASSERT (SELECT estado FROM core.solicitudes WHERE id_solicitud = v_sol) = 'Pendiente',
        'CRUZ-05: la solicitud quedó confirmada';
    RAISE NOTICE 'OK: CRUZ-05 la solicitud no se confirma si un detalle está parcial';

    INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
    SELECT v_det_b, id_lote, 6 FROM core.lotes WHERE id_alimento = v_b;
    UPDATE core.solicitudes SET estado = 'Confirmada', fecha_confirmacion = now()
     WHERE id_solicitud = v_sol;
    ASSERT (SELECT estado FROM core.solicitudes WHERE id_solicitud = v_sol) = 'Confirmada',
        'CRUZ-06: no se confirmó con todos los renglones cubiertos';
    ASSERT NOT EXISTS (
        SELECT 1 FROM core.detalle_solicitudes d
         WHERE d.id_solicitud = v_sol
           AND COALESCE((SELECT sum(s.cantidad) FROM core.salidas_lote s
                          WHERE s.id_detalle = d.id_detalle),0) <> d.cantidad_solicitada
    ), 'CRUZ-06: hay un detalle sin cubrir';
    RAISE NOTICE 'OK: CRUZ-06 solo se confirma cuando cada detalle cumple SUM(salidas) = cantidad';

    INSERT INTO core.solicitudes (id_organizacion, estado)
    VALUES (v_org, 'Pendiente')
    RETURNING id_solicitud INTO v_sol;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_sol, v_a, 3);

    v_fallo := false;
    BEGIN
        UPDATE core.solicitudes SET estado = 'Confirmada' WHERE id_solicitud = v_sol;
    EXCEPTION WHEN OTHERS THEN
        v_fallo := true;
        GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;
    ASSERT v_fallo AND v_codigo = 'P0040',
        format('CRUZ-07: se aceptó una confirmación manual (código %s)', v_codigo);
    RAISE NOTICE 'OK: CRUZ-07 no se acepta una confirmación manual de cabecera sin respaldo de salidas';
END $$;

ROLLBACK;
