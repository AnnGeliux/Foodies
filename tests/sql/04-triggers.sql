\set ON_ERROR_STOP on
\pset pager off

BEGIN;
DO $$
DECLARE
    v_id_det  integer;
    v_id_atun integer;
    v_code    text;
BEGIN
    SELECT d.id_detalle INTO v_id_det
      FROM core.detalle_solicitudes d
      JOIN core.solicitudes s USING (id_solicitud)
      JOIN core.alimentos a USING (id_alimento)
     WHERE s.folio = 1001 AND a.nombre = 'Arroz Blanco Grano Largo';
    SELECT l.id_lote INTO v_id_atun
      FROM core.lotes l JOIN core.alimentos a USING (id_alimento)
     WHERE a.nombre = 'Atún en Agua' LIMIT 1;

    v_code := NULL;
    BEGIN
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
        VALUES (v_id_det, v_id_atun, 1);
        RAISE EXCEPTION 'CRUZ-01 falló: se aceptó un lote de otro alimento';
    EXCEPTION WHEN SQLSTATE 'P0020' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0020', format('CRUZ-01: se esperaba P0020, fue %s', v_code);
    RAISE NOTICE 'CRUZ-01 OK: alimento cruzado rechazado con P0020';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_det   integer;
    v_lote_ok  integer;
    v_lote_mal integer;
    v_antes    bigint;
    v_code     text;
BEGIN
    SELECT d.id_detalle INTO v_id_det
      FROM core.detalle_solicitudes d
      JOIN core.solicitudes s USING (id_solicitud)
      JOIN core.alimentos a USING (id_alimento)
     WHERE s.folio = 1001 AND a.nombre = 'Arroz Blanco Grano Largo';
    SELECT l.id_lote INTO v_lote_ok
      FROM core.lotes l JOIN core.alimentos a USING (id_alimento)
     WHERE a.nombre = 'Arroz Blanco Grano Largo' ORDER BY l.caducidad LIMIT 1;
    SELECT l.id_lote INTO v_lote_mal
      FROM core.lotes l JOIN core.alimentos a USING (id_alimento)
     WHERE a.nombre = 'Atún en Agua' LIMIT 1;

    v_antes := (SELECT count(*) FROM core.salidas_lote);
    v_code := NULL;
    BEGIN
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
        SELECT v.id_det, v.id_lote, v.cantidad
          FROM (VALUES (v_id_det, v_lote_ok, 1::numeric),
                       (v_id_det, v_lote_mal, 1::numeric)) AS v(id_det, id_lote, cantidad);
        RAISE EXCEPTION 'CRUZ-02 falló: se aceptó el conjunto con una fila inválida';
    EXCEPTION WHEN SQLSTATE 'P0020' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0020', format('CRUZ-02: se esperaba P0020, fue %s', v_code);
    ASSERT (SELECT count(*) FROM core.salidas_lote) = v_antes,
        'CRUZ-02: la fila válida sobrevivió a la sentencia fallida';
    RAISE NOTICE 'CRUZ-02 OK: el conjunto se revirtió entero';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_det  integer;
    v_id_lote integer;
    v_code    text;
BEGIN
    SELECT d.id_detalle INTO v_id_det
      FROM core.detalle_solicitudes d
      JOIN core.solicitudes s USING (id_solicitud)
      JOIN core.alimentos a USING (id_alimento)
     WHERE s.folio = 1001 AND a.nombre = 'Leche Entera';
    SELECT l.id_lote INTO v_id_lote
      FROM core.lotes l JOIN core.alimentos a USING (id_alimento)
     WHERE a.nombre = 'Leche Entera' LIMIT 1;

    v_code := NULL;
    BEGIN
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
        VALUES (v_id_det, v_id_lote, 4);
        RAISE EXCEPTION 'CRUZ-04 falló: se aceptó sobresurtido del detalle';
    EXCEPTION WHEN SQLSTATE 'P0025' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0025', format('CRUZ-04: se esperaba P0025, fue %s', v_code);
    RAISE NOTICE 'CRUZ-04 OK: sobresurtido del detalle rechazado';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_org  integer;
    v_id_sol  integer;
    v_id_det  integer;
    v_id_atun integer;
    v_id_lote integer;
    v_saldo   numeric;
BEGIN
    SELECT id_organizacion INTO v_id_org FROM core.organizaciones WHERE nombre = 'Albergue Norte';
    SELECT id_alimento INTO v_id_atun FROM core.alimentos WHERE nombre = 'Atún en Agua';
    INSERT INTO core.solicitudes (id_organizacion) VALUES (v_id_org) RETURNING id_solicitud INTO v_id_sol;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_id_sol, v_id_atun, 24) RETURNING id_detalle INTO v_id_det;

    SELECT id_lote, existencia INTO v_id_lote, v_saldo
      FROM core.lotes WHERE id_alimento = v_id_atun ORDER BY caducidad LIMIT 1;

    INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad) VALUES (v_id_det, v_id_lote, v_saldo);
    UPDATE core.lotes SET existencia = existencia - v_saldo WHERE id_lote = v_id_lote;

    ASSERT (SELECT existencia FROM core.lotes WHERE id_lote = v_id_lote) = 0,
        'CRUZ-08: el lote debía quedar en cero';
    RAISE NOTICE 'CRUZ-08 OK: salida de % aceptada y lote en cero', v_saldo;
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_org   integer;
    v_id_leche integer;
    v_id_lote  integer;
    v_sol_a    integer;
    v_sol_b    integer;
    v_det_a    integer;
    v_det_b    integer;
    v_code     text;
BEGIN
    SELECT id_organizacion INTO v_id_org FROM core.organizaciones WHERE nombre = 'Albergue Norte';
    SELECT id_alimento INTO v_id_leche FROM core.alimentos WHERE nombre = 'Leche Entera';
    SELECT id_lote INTO v_id_lote
      FROM core.lotes WHERE id_alimento = v_id_leche ORDER BY caducidad LIMIT 1;

    INSERT INTO core.solicitudes (id_organizacion) VALUES (v_id_org) RETURNING id_solicitud INTO v_sol_a;
    INSERT INTO core.solicitudes (id_organizacion) VALUES (v_id_org) RETURNING id_solicitud INTO v_sol_b;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_sol_a, v_id_leche, 6) RETURNING id_detalle INTO v_det_a;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_sol_b, v_id_leche, 6) RETURNING id_detalle INTO v_det_b;

    v_code := NULL;
    BEGIN
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
        SELECT v.id_det, v_id_lote, v.cantidad
          FROM (VALUES (v_det_a, 6::numeric), (v_det_b, 6::numeric)) AS v(id_det, cantidad);
        RAISE EXCEPTION 'CRUZ-09 falló: se aceptó el conjunto que excede el lote';
    EXCEPTION WHEN SQLSTATE 'P0026' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0026', format('CRUZ-09: se esperaba P0026, fue %s', v_code);
    RAISE NOTICE 'CRUZ-09 OK: el conjunto se suma por lote antes de validar';
END $$;
ROLLBACK;

BEGIN;
SET LOCAL foodies.usuario_app = 'angel@test';
DO $$
DECLARE
    v_id_alim integer;
    v_id_don  integer;
    v_antes   bigint;
    v_reg     record;
BEGIN
    SELECT id_alimento INTO v_id_alim FROM core.alimentos WHERE nombre = 'Atún en Agua';
    SELECT id_donante  INTO v_id_don  FROM core.donantes WHERE correo = 'contacto@dac-centro.org';
    v_antes := (SELECT count(*) FROM core.lotes_insertados);

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                            existencia_inicial, existencia)
    VALUES (v_id_alim, v_id_don, DATE '2026-11-20', DATE '2027-08-01', 7, 7),
           (v_id_alim, v_id_don, DATE '2026-11-21', DATE '2027-09-01', 9, 9);

    ASSERT (SELECT count(*) FROM core.lotes_insertados) = v_antes + 2,
        'AUD-05: un INSERT de dos filas debía dejar dos registros de auditoría';

    SELECT * INTO v_reg FROM core.lotes_insertados ORDER BY id_registro DESC LIMIT 1;
    ASSERT v_reg.existencia_inicial = 9 AND v_reg.existencia = 9,
        'AUD-01: el espejo no guardó los valores nuevos';
    ASSERT v_reg.usuario_bd = current_user, 'AUD-08: falta usuario_bd';
    ASSERT v_reg.usuario_app = 'angel@test',
        format('AUD-08: usuario_app fue %s', coalesce(v_reg.usuario_app, 'NULL'));

    RAISE NOTICE 'AUD-01/05/08 OK: valores nuevos, dos filas y usuario % / %',
        v_reg.usuario_bd, v_reg.usuario_app;
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_sol integer;
    v_reg    record;
    v_det    record;
    v_lote   integer;
    v_don    integer;
BEGIN
    SELECT id_solicitud INTO v_id_sol FROM core.solicitudes WHERE folio = 1002;
    SELECT id_donante INTO v_don FROM core.donantes ORDER BY id_donante LIMIT 1;

    FOR v_det IN SELECT id_detalle, id_alimento, cantidad_solicitada
                   FROM core.detalle_solicitudes WHERE id_solicitud = v_id_sol LOOP
        INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                                existencia_inicial, existencia)
        VALUES (v_det.id_alimento, v_don, CURRENT_DATE, CURRENT_DATE + 365,
                v_det.cantidad_solicitada, v_det.cantidad_solicitada)
        RETURNING id_lote INTO v_lote;
        INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad)
        VALUES (v_det.id_detalle, v_lote, v_det.cantidad_solicitada);
    END LOOP;

    UPDATE core.solicitudes
       SET estado = 'Confirmada', fecha_confirmacion = now()
     WHERE id_solicitud = v_id_sol;
    SELECT * INTO v_reg FROM core.solicitudes_actualizados ORDER BY id_registro DESC LIMIT 1;
    ASSERT v_reg.estado_anterior = 'Pendiente' AND v_reg.estado_actual = 'Confirmada',
        'AUD-06: la transición de estado no quedó registrada';
    ASSERT v_reg.fecha_confirmacion_anterior IS NULL AND v_reg.fecha_confirmacion_actual IS NOT NULL,
        'AUD-06: la transición NULL -> valor no quedó registrada';
    RAISE NOTICE 'AUD-06 OK: Pendiente -> Confirmada con fecha NULL -> %', v_reg.fecha_confirmacion_actual;
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_alim integer;
    v_id_don  integer;
    v_antes   bigint;
    v_code    text;
BEGIN
    SELECT id_alimento INTO v_id_alim FROM core.alimentos WHERE nombre = 'Leche Entera';
    SELECT id_donante  INTO v_id_don  FROM core.donantes WHERE correo = 'donativos@lacteosbajio.org';
    v_antes := (SELECT count(*) FROM core.lotes_insertados);
    v_code := NULL;
    BEGIN
        INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                                existencia_inicial, existencia)
        VALUES (v_id_alim, v_id_don, DATE '2026-11-20', DATE '2026-01-01', 5, 5);
        RAISE EXCEPTION 'AUD-10 falló: se aceptó un lote con caducidad anterior';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('AUD-10: se esperaba check_violation, fue %s', v_code);
    ASSERT (SELECT count(*) FROM core.lotes_insertados) = v_antes,
        'AUD-10: una operación rechazada dejó registro de auditoría';
    RAISE NOTICE 'AUD-10 OK: el rechazo no se auditó como cambio exitoso';
END $$;
ROLLBACK;
