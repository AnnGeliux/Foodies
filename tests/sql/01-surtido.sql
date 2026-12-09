\set ON_ERROR_STOP on
\pset pager off

BEGIN;
DO $$
DECLARE
    v_id_sol      integer;
    v_id_arroz    integer;
    v_salidas     integer;
    v_cant_1      numeric;
    v_cant_2      numeric;
    v_saldo_1     numeric;
    v_saldo_2     numeric;
    v_estado      core.estado_solicitud;
BEGIN
    SELECT id_solicitud INTO v_id_sol FROM core.solicitudes WHERE folio = 1001;
    SELECT id_alimento  INTO v_id_arroz FROM core.alimentos WHERE nombre = 'Arroz Blanco Grano Largo';

    CALL core.usp_surtir_solicitud(v_id_sol, DATE '2026-11-20');

    SELECT count(*) INTO v_salidas
      FROM core.salidas_lote s
      JOIN core.detalle_solicitudes d USING (id_detalle)
     WHERE d.id_solicitud = v_id_sol AND d.id_alimento = v_id_arroz;
    ASSERT v_salidas = 2, format('Se esperaban 2 salidas para el arroz, hay %s', v_salidas);

    SELECT s.cantidad INTO v_cant_1
      FROM core.salidas_lote s
      JOIN core.lotes l USING (id_lote)
      JOIN core.detalle_solicitudes d USING (id_detalle)
     WHERE d.id_solicitud = v_id_sol AND d.id_alimento = v_id_arroz
     ORDER BY l.caducidad ASC LIMIT 1;

    SELECT s.cantidad INTO v_cant_2
      FROM core.salidas_lote s
      JOIN core.lotes l USING (id_lote)
      JOIN core.detalle_solicitudes d USING (id_detalle)
     WHERE d.id_solicitud = v_id_sol AND d.id_alimento = v_id_arroz
     ORDER BY l.caducidad ASC OFFSET 1 LIMIT 1;

    ASSERT v_cant_1 = 4, format('La salida del lote mas proximo fue %s (se esperaba 4)', v_cant_1);
    ASSERT v_cant_2 = 3, format('La salida del segundo lote fue %s (se esperaba 3)', v_cant_2);

    SELECT existencia INTO v_saldo_1 FROM core.lotes
     WHERE id_alimento = v_id_arroz ORDER BY caducidad ASC LIMIT 1;
    SELECT existencia INTO v_saldo_2 FROM core.lotes
     WHERE id_alimento = v_id_arroz ORDER BY caducidad ASC OFFSET 1 LIMIT 1;

    ASSERT v_saldo_1 = 0, format('Saldo del primer lote: %s (se esperaba 0)', v_saldo_1);
    ASSERT v_saldo_2 = 2, format('Saldo del segundo lote: %s (se esperaba 2)', v_saldo_2);

    SELECT estado INTO v_estado FROM core.solicitudes WHERE id_solicitud = v_id_sol;
    ASSERT v_estado = 'Confirmada', format('Estado esperado Confirmada, quedo %s', v_estado);

    RAISE NOTICE 'T1 OK: salidas 4 + 3, saldos 0 y 2, solicitud Confirmada';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_org integer;
    v_id_sol integer;
    v_id_arroz integer;
    v_antes numeric;
    v_estado core.estado_solicitud;
    v_salidas integer;
    v_codigo text;
BEGIN
    SELECT id_organizacion INTO v_id_org FROM core.organizaciones WHERE nombre = 'Centro Vecinal Poniente';
    SELECT id_alimento INTO v_id_arroz FROM core.alimentos WHERE nombre = 'Arroz Blanco Grano Largo';
    INSERT INTO core.solicitudes (id_organizacion) VALUES (v_id_org) RETURNING id_solicitud INTO v_id_sol;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_id_sol, v_id_arroz, 50);

    SELECT SUM(existencia) INTO v_antes FROM core.lotes WHERE id_alimento = v_id_arroz;
    v_salidas := (SELECT count(*) FROM core.salidas_lote);

    BEGIN
        CALL core.usp_surtir_solicitud(v_id_sol, DATE '2026-11-20');
        RAISE EXCEPTION 'La prueba debía fallar: hay 9 kg y se pidieron 50';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        GET STACKED DIAGNOSTICS v_codigo = RETURNED_SQLSTATE;
    END;

    ASSERT v_codigo = 'P0001', format('Código de error esperado P0001, fue %s', v_codigo);
    ASSERT (SELECT SUM(existencia) FROM core.lotes WHERE id_alimento = v_id_arroz) = v_antes,
        'La existencia cambió pese al rechazo';
    SELECT estado INTO v_estado FROM core.solicitudes WHERE id_solicitud = v_id_sol;
    ASSERT v_estado = 'Pendiente', format('La solicitud quedó en %s y debía seguir Pendiente', v_estado);
    ASSERT (SELECT count(*) FROM core.salidas_lote) = v_salidas,
        'Se insertaron salidas en una operación rechazada';

    RAISE NOTICE 'T2 OK: rechazo atómico, existencia % intacta', v_antes;
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_org integer; v_id_sol integer; v_id_frijol integer; v_codigo text;
BEGIN
    SELECT id_organizacion INTO v_id_org FROM core.organizaciones WHERE nombre = 'Casa del Migrante Oriente';
    SELECT id_alimento INTO v_id_frijol FROM core.alimentos WHERE nombre = 'Frijol Negro';
    INSERT INTO core.solicitudes (id_organizacion) VALUES (v_id_org) RETURNING id_solicitud INTO v_id_sol;
    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    VALUES (v_id_sol, v_id_frijol, 1);

    BEGIN
        CALL core.usp_surtir_solicitud(v_id_sol, DATE '2027-04-01');
        RAISE EXCEPTION 'Debía rechazar: el lote caduca antes de la fecha de salida';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        v_codigo := 'P0001';
    END;

    ASSERT v_codigo = 'P0001', 'Un lote caducado no debe contar como existencia elegible';
    RAISE NOTICE 'T3 OK: el filtro de caducidad se aplica a la fecha de salida';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_id_org integer; v_id_sol integer; v_codigo text; v_estado core.estado_solicitud;
BEGIN
    SELECT id_organizacion INTO v_id_org FROM core.organizaciones WHERE nombre = 'Albergue Norte';
    INSERT INTO core.solicitudes (id_organizacion) VALUES (v_id_org) RETURNING id_solicitud INTO v_id_sol;
    BEGIN
        CALL core.usp_surtir_solicitud(v_id_sol, DATE '2026-11-20');
        RAISE EXCEPTION 'Debía rechazar una solicitud vacía';
    EXCEPTION WHEN SQLSTATE 'P0004' THEN
        v_codigo := 'P0004';
    END;
    SELECT estado INTO v_estado FROM core.solicitudes WHERE id_solicitud = v_id_sol;
    ASSERT v_estado = 'Pendiente', format('Solicitud vacía quedó en %s', v_estado);
    RAISE NOTICE 'T4 OK: solicitud vacía rechazada con P0004';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_id_sol integer; v_codigo text;
BEGIN
    SELECT id_solicitud INTO v_id_sol FROM core.solicitudes WHERE folio = 1001;
    CALL core.usp_surtir_solicitud(v_id_sol, DATE '2026-11-20');
    BEGIN
        CALL core.usp_surtir_solicitud(v_id_sol, DATE '2026-11-20');
        RAISE EXCEPTION 'Debía rechazar el doble surtido';
    EXCEPTION WHEN SQLSTATE 'P0003' THEN
        v_codigo := 'P0003';
    END;
    ASSERT v_codigo = 'P0003', 'El segundo surtido debía rechazarse con P0003';
    RAISE NOTICE 'T5 OK: doble surtido bloqueado';
END $$;
ROLLBACK;
