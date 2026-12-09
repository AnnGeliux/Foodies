\set ON_ERROR_STOP on
\pset pager off

BEGIN;
DO $$
DECLARE
    v_id_sol  integer;
    v_id_alim integer;
    v_code    text;
BEGIN
    SELECT id_solicitud INTO v_id_sol FROM core.solicitudes WHERE folio = 1003;
    SELECT id_alimento  INTO v_id_alim FROM core.alimentos WHERE nombre = 'Frijol Negro';

    v_code := NULL;
    BEGIN
        INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
        VALUES (v_id_sol, v_id_alim, 0);
        RAISE EXCEPTION 'DATO-01 falló: se aceptó cantidad 0 en el detalle';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('DATO-01: se esperaba check_violation, fue %s', v_code);

    v_code := NULL;
    BEGIN
        INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
        VALUES (v_id_sol, v_id_alim, -3);
        RAISE EXCEPTION 'DATO-02 falló: se aceptó cantidad negativa en el detalle';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('DATO-02: se esperaba check_violation, fue %s', v_code);

    RAISE NOTICE 'DATO-01/02 OK: 0 y negativos rechazados con 23514';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_det integer;
    v_id_lote integer;
    v_code    text;
BEGIN
    SELECT d.id_detalle INTO v_id_det
      FROM core.detalle_solicitudes d
      JOIN core.solicitudes s USING (id_solicitud)
      JOIN core.alimentos a USING (id_alimento)
     WHERE s.folio = 1001 AND a.nombre = 'Arroz Blanco Grano Largo';
    SELECT l.id_lote INTO v_id_lote
      FROM core.lotes l JOIN core.alimentos a USING (id_alimento)
     WHERE a.nombre = 'Arroz Blanco Grano Largo' ORDER BY l.caducidad LIMIT 1;

    v_code := NULL;
    BEGIN
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad) VALUES (v_id_det, v_id_lote, 0);
        RAISE EXCEPTION 'DATO-03 falló: se aceptó cantidad 0 en la salida';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('DATO-03: se esperaba check_violation, fue %s', v_code);

    v_code := NULL;
    BEGIN
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad) VALUES (v_id_det, v_id_lote, -1);
        RAISE EXCEPTION 'DATO-04 falló: se aceptó cantidad negativa en la salida';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('DATO-04: se esperaba check_violation, fue %s', v_code);

    RAISE NOTICE 'DATO-03/04 OK: 0 y negativos rechazados en salidas';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_id_alim integer; v_id_don integer; v_code text;
BEGIN
    SELECT id_alimento INTO v_id_alim FROM core.alimentos WHERE nombre = 'Atún en Agua';
    SELECT id_donante  INTO v_id_don  FROM core.donantes WHERE correo = 'contacto@dac-centro.org';
    v_code := NULL;
    BEGIN
        INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                                existencia_inicial, existencia)
        VALUES (v_id_alim, v_id_don, DATE '2026-11-20', DATE '2027-05-01', 5, -1);
        RAISE EXCEPTION 'DATO-05 falló: se aceptó existencia negativa';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('DATO-05: se esperaba check_violation, fue %s', v_code);
    RAISE NOTICE 'DATO-05 OK: existencia negativa rechazada';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_id_sol integer; v_id_alim integer; v_code text;
BEGIN
    SELECT id_solicitud INTO v_id_sol FROM core.solicitudes WHERE folio = 1003;
    SELECT id_alimento  INTO v_id_alim FROM core.alimentos WHERE nombre = 'Frijol Negro';
    v_code := NULL;
    BEGIN
        INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
        VALUES (v_id_sol, v_id_alim, NULL);
        RAISE EXCEPTION 'DATO-06 falló: se aceptó cantidad NULL';
    EXCEPTION WHEN not_null_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23502', format('DATO-06: se esperaba not_null_violation, fue %s', v_code);
    RAISE NOTICE 'DATO-06 OK: NULL rechazado con 23502';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_sol  integer;
    v_id_alim integer;
    v_id_don  integer;
    v_antes   bigint;
    v_code    text;
BEGIN
    SELECT id_solicitud INTO v_id_sol FROM core.solicitudes WHERE folio = 1003;
    SELECT id_alimento  INTO v_id_alim FROM core.alimentos WHERE nombre = 'Frijol Negro';
    SELECT id_donante   INTO v_id_don  FROM core.donantes WHERE correo = 'logistica@losvalles.org';

    v_antes := (SELECT count(*) FROM core.detalle_solicitudes);
    v_code := NULL;
    BEGIN
        INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
        VALUES (v_id_sol, v_id_alim, 2.5);
        RAISE EXCEPTION 'DATO-07 falló: 2.5 se aceptó en el detalle';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('DATO-07 detalle: se esperaba check_violation, fue %s', v_code);
    ASSERT (SELECT count(*) FROM core.detalle_solicitudes) = v_antes,
        'DATO-07: el 2.5 dejó una fila: hubo redondeo silencioso';

    v_antes := (SELECT count(*) FROM core.lotes);
    v_code := NULL;
    BEGIN
        INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                                existencia_inicial, existencia)
        VALUES (v_id_alim, v_id_don, DATE '2026-11-20', DATE '2027-05-01', 7.5, 7.5);
        RAISE EXCEPTION 'DATO-07 falló: 7.5 se aceptó en el lote';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('DATO-07 lote: se esperaba check_violation, fue %s', v_code);
    ASSERT (SELECT count(*) FROM core.lotes) = v_antes,
        'DATO-07: el 7.5 dejó un lote: hubo redondeo silencioso';

    RAISE NOTICE 'DATO-07 OK: las fracciones se rechazan, no se redondean';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_id_alim integer; v_id_don integer; v_code text;
BEGIN
    SELECT id_alimento INTO v_id_alim FROM core.alimentos WHERE nombre = 'Leche Entera';
    SELECT id_donante  INTO v_id_don  FROM core.donantes WHERE correo = 'donativos@lacteosbajio.org';
    v_code := NULL;
    BEGIN
        INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                                existencia_inicial, existencia)
        VALUES (v_id_alim, v_id_don, DATE '2026-11-20', DATE '2026-11-01', 3, 3);
        RAISE EXCEPTION 'DATO-16 falló: se aceptó caducidad anterior a la recepción';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('DATO-16: se esperaba check_violation, fue %s', v_code);
    RAISE NOTICE 'DATO-16 OK: caducidad previa a la recepción rechazada';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_id_sol integer; v_estado core.estado_solicitud; v_fecha timestamptz;
BEGIN
    SELECT id_solicitud INTO v_id_sol FROM core.solicitudes WHERE folio = 1001;
    CALL core.usp_surtir_solicitud(v_id_sol, DATE '2026-11-20');
    SELECT estado, fecha_confirmacion INTO v_estado, v_fecha
      FROM core.solicitudes WHERE id_solicitud = v_id_sol;
    ASSERT v_estado = 'Confirmada', format('ACEP-04: estado %s, se esperaba Confirmada', v_estado);
    ASSERT v_fecha IS NOT NULL, 'ACEP-04: falta fecha_confirmacion';
    RAISE NOTICE 'ACEP-04 OK: estado Confirmada con fecha %', v_fecha;
END $$;
ROLLBACK;
