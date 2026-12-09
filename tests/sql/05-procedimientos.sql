\set ON_ERROR_STOP on
\pset pager off

BEGIN;
DO $$
DECLARE
    v_org integer; v_a1 integer; v_a2 integer;
    v_id integer; v_folio integer; v_det integer; v_estado core.estado_solicitud;
BEGIN
    SELECT id_organizacion INTO v_org FROM core.organizaciones WHERE nombre = 'Albergue Norte';
    SELECT id_alimento INTO v_a1 FROM core.alimentos WHERE nombre = 'Frijol Negro';
    SELECT id_alimento INTO v_a2 FROM core.alimentos WHERE nombre = 'Atún en Agua';

    SELECT id_solicitud, folio INTO v_id, v_folio
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_a1, v_a2], ARRAY[2, 5]);

    ASSERT v_folio >= 1001, format('REG-01: folio inesperado %s', v_folio);
    SELECT count(*) INTO v_det FROM core.detalle_solicitudes WHERE id_solicitud = v_id;
    ASSERT v_det = 2, format('REG-01: se esperaban 2 renglones, hay %s', v_det);
    SELECT estado INTO v_estado FROM core.solicitudes WHERE id_solicitud = v_id;
    ASSERT v_estado = 'Pendiente', format('REG-01: estado %s', v_estado);

    RAISE NOTICE 'REG-01 OK: folio % con 2 renglones en estado Pendiente', v_folio;
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_org integer; v_a integer; v_f1 integer; v_f2 integer;
BEGIN
    SELECT id_organizacion INTO v_org FROM core.organizaciones WHERE nombre = 'Albergue Norte';
    SELECT id_alimento INTO v_a FROM core.alimentos WHERE nombre = 'Frijol Negro';
    SELECT folio INTO v_f1 FROM core.usp_registrar_solicitud(v_org, ARRAY[v_a], ARRAY[1]);
    SELECT folio INTO v_f2 FROM core.usp_registrar_solicitud(v_org, ARRAY[v_a], ARRAY[1]);
    ASSERT v_f2 > v_f1, format('REG-02: folios %s y %s', v_f1, v_f2);
    RAISE NOTICE 'REG-02 OK: folios % y %', v_f1, v_f2;
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_org integer; v_ajena integer; v_a integer; v_code text;
BEGIN
    SELECT id_organizacion INTO v_org   FROM core.organizaciones WHERE nombre = 'Albergue Norte';
    SELECT id_organizacion INTO v_ajena FROM core.organizaciones WHERE nombre = 'Casa del Migrante Oriente';
    SELECT id_alimento INTO v_a FROM core.alimentos WHERE nombre = 'Frijol Negro';
    v_code := NULL;
    BEGIN
        PERFORM core.usp_registrar_solicitud(v_ajena, ARRAY[v_a], ARRAY[1], v_org);
        RAISE EXCEPTION 'REG-03 falló: se aceptó una organización ajena';
    EXCEPTION WHEN SQLSTATE 'P0032' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0032', format('REG-03: se esperaba P0032, fue %s', v_code);
    RAISE NOTICE 'REG-03 OK: organización ajena rechazada';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_org integer; v_a integer; v_inexistente integer := 999999;
    v_code text;
BEGIN
    SELECT id_organizacion INTO v_org FROM core.organizaciones WHERE nombre = 'Albergue Norte';
    SELECT id_alimento INTO v_a FROM core.alimentos WHERE nombre = 'Frijol Negro';

    v_code := NULL;
    BEGIN
        PERFORM core.usp_registrar_solicitud(v_org, ARRAY[]::integer[], ARRAY[]::integer[]);
        RAISE EXCEPTION 'REG-04 falló: aceptó una solicitud vacía';
    EXCEPTION WHEN SQLSTATE 'P0030' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0030', format('REG-04 vacía: %s', v_code);

    v_code := NULL;
    BEGIN
        PERFORM core.usp_registrar_solicitud(v_org, ARRAY[v_a, v_a], ARRAY[1]);
        RAISE EXCEPTION 'REG-04 falló: aceptó arreglos de distinto largo';
    EXCEPTION WHEN SQLSTATE 'P0031' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0031', format('REG-04 largo: %s', v_code);

    v_code := NULL;
    BEGIN
        PERFORM core.usp_registrar_solicitud(v_org, ARRAY[v_inexistente], ARRAY[1]);
        RAISE EXCEPTION 'REG-04 falló: aceptó un alimento inexistente';
    EXCEPTION WHEN SQLSTATE 'P0034' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0034', format('REG-04 alimento: %s', v_code);

    v_code := NULL;
    BEGIN
        PERFORM core.usp_registrar_solicitud(v_org, ARRAY[v_a, v_a], ARRAY[1, 2]);
        RAISE EXCEPTION 'REG-04 falló: aceptó un alimento repetido';
    EXCEPTION WHEN SQLSTATE 'P0035' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0035', format('REG-04 repetido: %s', v_code);

    v_code := NULL;
    BEGIN
        PERFORM core.usp_registrar_solicitud(v_org, ARRAY[v_a], ARRAY[0]);
        RAISE EXCEPTION 'REG-04 falló: aceptó cantidad 0';
    EXCEPTION WHEN SQLSTATE 'P0036' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0036', format('REG-04 cantidad: %s', v_code);

    RAISE NOTICE 'REG-04 OK: vacía, largo, inexistente, repetido y cantidad';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_org integer; v_a integer; v_id integer; v_estado core.estado_solicitud;
BEGIN
    SELECT id_organizacion INTO v_org FROM core.organizaciones WHERE nombre = 'Albergue Norte';
    SELECT id_alimento INTO v_a FROM core.alimentos WHERE nombre = 'Frijol Negro';
    SELECT id_solicitud INTO v_id
      FROM core.usp_registrar_solicitud(v_org, ARRAY[v_a], ARRAY[2]);
    CALL core.usp_surtir_solicitud(v_id, DATE '2026-11-20');
    SELECT estado INTO v_estado FROM core.solicitudes WHERE id_solicitud = v_id;
    ASSERT v_estado = 'Confirmada', format('REG-05: quedó en %s', v_estado);
    RAISE NOTICE 'REG-05 OK: solicitud registrada y surtida';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_id_sol   integer;
    v_id_arroz integer;
    v_reg      record;
    v_salidas  integer := 0;
    v_total    numeric := 0;
    v_donantes integer := 0;
BEGIN
    SELECT id_solicitud INTO v_id_sol FROM core.solicitudes WHERE folio = 1001;
    SELECT id_alimento  INTO v_id_arroz FROM core.alimentos WHERE nombre = 'Arroz Blanco Grano Largo';
    CALL core.usp_surtir_solicitud(v_id_sol, DATE '2026-11-20');

    FOR v_reg IN
        SELECT u.*
          FROM core.salidas_lote s
          JOIN core.detalle_solicitudes d USING (id_detalle)
          CROSS JOIN LATERAL core.usp_consultar_origen_salida(s.id_salida) u
         WHERE d.id_solicitud = v_id_sol AND d.id_alimento = v_id_arroz
         ORDER BY s.id_salida
    LOOP
        v_salidas := v_salidas + 1;
        v_total := v_total + v_reg.cantidad;
        ASSERT v_reg.alimento = 'Arroz Blanco Grano Largo',
            format('ACEP-05: alimento %s', v_reg.alimento);
        ASSERT v_reg.donante IS NOT NULL AND v_reg.donante_correo IS NOT NULL,
            'ACEP-05: falta el donante de origen';
        ASSERT v_reg.organizacion = 'Comedor Comunitario Esperanza',
            format('ACEP-05: organización %s', v_reg.organizacion);
    END LOOP;

    SELECT count(DISTINCT u.donante) INTO v_donantes
      FROM core.salidas_lote s
      JOIN core.detalle_solicitudes d USING (id_detalle)
      CROSS JOIN LATERAL core.usp_consultar_origen_salida(s.id_salida) u
     WHERE d.id_solicitud = v_id_sol AND d.id_alimento = v_id_arroz;

    ASSERT v_salidas = 2, format('ACEP-05: salidas %s', v_salidas);
    ASSERT v_total = 7, format('ACEP-05: total %s', v_total);
    ASSERT v_donantes = 2, format('ACEP-05: donantes distintos %s', v_donantes);
    RAISE NOTICE 'ACEP-05 OK: 2 salidas, 7 kg, 2 donantes';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_code text;
BEGIN
    v_code := NULL;
    BEGIN
        PERFORM * FROM core.usp_consultar_origen_salida(999999);
        RAISE EXCEPTION 'TRAZ-02 falló: aceptó una salida inexistente';
    EXCEPTION WHEN SQLSTATE 'P0037' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0037', format('TRAZ-02: se esperaba P0037, fue %s', v_code);
    RAISE NOTICE 'TRAZ-02 OK: salida inexistente reportada';
END $$;
ROLLBACK;
