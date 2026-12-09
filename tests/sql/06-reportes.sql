\set ON_ERROR_STOP on
\pset pager off

DO $$
DECLARE
    v_part integer;
    v_check text;
BEGIN
    SELECT count(*) INTO v_part
      FROM pg_inherits
     WHERE inhparent = 'core.lotes_frag'::regclass;
    ASSERT v_part = 3, format('FRAG-01: se esperaban 3 particiones, hay %s', v_part);

    FOR v_check IN
        SELECT conname FROM pg_constraint
         WHERE conrelid IN ('core.lotes_frag_2026'::regclass,
                            'core.lotes_frag_2027'::regclass,
                            'core.lotes_frag_2028'::regclass)
           AND contype = 'c'
           AND conname LIKE 'ck_frag_%_rango'
    LOOP
        RAISE NOTICE 'FRAG-01 CHECK: %', v_check;
    END LOOP;

    ASSERT (SELECT count(*) FROM pg_constraint
             WHERE conrelid IN ('core.lotes_frag_2026'::regclass,
                                'core.lotes_frag_2027'::regclass,
                                'core.lotes_frag_2028'::regclass)
               AND contype = 'c'
               AND conname LIKE 'ck_frag_%_rango') = 3,
        'FRAG-01: falta el CHECK de rango en algun fragmento';
    RAISE NOTICE 'FRAG-01 OK: 3 fragmentos con CHECK explicito';
END $$;

DO $$
DECLARE r record; v_previo date := DATE '2026-01-01'; v_ini date; v_fin date;
BEGIN
    FOR r IN
        SELECT c.relname, pg_get_constraintdef(k.oid) AS def
          FROM pg_constraint k
          JOIN pg_class c ON c.oid = k.conrelid
         WHERE c.relname LIKE 'lotes_frag_20%' AND k.conname LIKE 'ck_frag_%_rango'
         ORDER BY c.relname
    LOOP
        v_ini := substring(r.def FROM $re$>= '([0-9-]+)'$re$)::date;
        v_fin := substring(r.def FROM $re$< '([0-9-]+)'$re$)::date;
        ASSERT v_ini IS NOT NULL AND v_fin IS NOT NULL,
            format('FRAG-03: no se pudo leer el rango de %s (%s)', r.relname, r.def);
        ASSERT v_ini = v_previo,
            format('FRAG-03: hueco o solape en %s (inicio %s, se esperaba %s)', r.relname, v_ini, v_previo);
        v_previo := v_fin;
    END LOOP;
    ASSERT v_previo = DATE '2029-01-01',
        format('FRAG-03: la cobertura termina en %s', v_previo);
    RAISE NOTICE 'FRAG-03 OK: 2026-01-01 a 2029-01-01 sin huecos';
END $$;

BEGIN;
INSERT INTO core.lotes_frag (id_lote, id_alimento, id_donante, fecha_recepcion,
                             caducidad, existencia_inicial, existencia)
SELECT id_lote, id_alimento, id_donante, fecha_recepcion, caducidad,
       existencia_inicial, existencia
  FROM core.lotes
 WHERE fecha_recepcion >= DATE '2026-01-01' AND fecha_recepcion < DATE '2027-01-01';
INSERT INTO core.lotes_frag (id_lote, id_alimento, id_donante, fecha_recepcion,
                             caducidad, existencia_inicial, existencia)
SELECT id_lote, id_alimento, id_donante, fecha_recepcion, caducidad,
       existencia_inicial, existencia
  FROM core.lotes
 WHERE fecha_recepcion >= DATE '2027-01-01' AND fecha_recepcion < DATE '2028-01-01';
INSERT INTO core.lotes_frag (id_lote, id_alimento, id_donante, fecha_recepcion,
                             caducidad, existencia_inicial, existencia)
SELECT id_lote, id_alimento, id_donante, fecha_recepcion, caducidad,
       existencia_inicial, existencia
  FROM core.lotes
 WHERE fecha_recepcion >= DATE '2028-01-01' AND fecha_recepcion < DATE '2029-01-01';

DO $$
DECLARE v_padre integer; v_frag integer; v_vista integer; v_unicos integer; v_en_rango integer;
BEGIN
    SELECT count(*) INTO v_padre FROM core.lotes;
    SELECT count(*) INTO v_frag  FROM core.lotes_frag;
    SELECT count(*) INTO v_vista FROM core.v_lotes_fragmentos;
    SELECT count(DISTINCT id_lote) INTO v_unicos FROM core.v_lotes_fragmentos;
    SELECT count(*) INTO v_en_rango FROM core.lotes
     WHERE fecha_recepcion >= DATE '2026-01-01' AND fecha_recepcion < DATE '2029-01-01';

    ASSERT v_frag  = v_en_rango, format('FRAG-07: cargadas %s, en rango %s', v_frag, v_en_rango);
    ASSERT v_vista = v_frag,     format('FRAG-04: UNION ALL %s vs fragmentos %s', v_vista, v_frag);
    ASSERT v_unicos = v_vista,   format('FRAG-06: %s ids distintos de %s filas', v_unicos, v_vista);
    ASSERT (SELECT sum(existencia) FROM core.v_lotes_fragmentos)
           = (SELECT sum(existencia) FROM core.lotes
               WHERE fecha_recepcion >= DATE '2026-01-01' AND fecha_recepcion < DATE '2029-01-01'),
        'FRAG-05: la suma de existencias no coincide';
    RAISE NOTICE 'FRAG-02/04/05/06/07 OK: % filas en rango, reconstruidas sin duplicar (origen total %)', v_vista, v_padre;
END $$;

DO $$
DECLARE v_alim integer; v_don integer; v_code text;
BEGIN
    SELECT id_alimento INTO v_alim FROM core.alimentos WHERE nombre = 'Atun en Agua';
    IF v_alim IS NULL THEN
        SELECT id_alimento INTO v_alim FROM core.alimentos ORDER BY id_alimento LIMIT 1;
    END IF;
    SELECT id_donante INTO v_don FROM core.donantes ORDER BY id_donante LIMIT 1;
    v_code := NULL;
    BEGIN
        INSERT INTO core.lotes_frag (id_lote, id_alimento, id_donante, fecha_recepcion,
                                     caducidad, existencia_inicial, existencia)
        VALUES (999001, v_alim, v_don, DATE '2030-01-15', DATE '2030-06-01', 5, 5);
        RAISE EXCEPTION 'FRAG-02b fallo: se acepto una fecha sin fragmento';
    EXCEPTION WHEN check_violation THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = '23514', format('FRAG-02b: se esperaba 23514, fue %s', v_code);
    RAISE NOTICE 'FRAG-02b OK: fecha sin fragmento rechazada';
END $$;

DO $$
DECLARE v_id_lote integer; v_alim integer; v_don integer; v_code text;
BEGIN
    SELECT id_lote INTO v_id_lote FROM core.lotes ORDER BY id_lote LIMIT 1;
    SELECT id_alimento INTO v_alim FROM core.alimentos ORDER BY id_alimento LIMIT 1;
    SELECT id_donante  INTO v_don  FROM core.donantes ORDER BY id_donante LIMIT 1;
    v_code := NULL;
    BEGIN
        INSERT INTO core.lotes_frag (id_lote, id_alimento, id_donante, fecha_recepcion,
                                     caducidad, existencia_inicial, existencia)
        VALUES (v_id_lote, v_alim, v_don, DATE '2027-05-01', DATE '2027-06-01', 3, 3);
        RAISE EXCEPTION 'FRAG-05b fallo: se repitio id_lote entre fragmentos';
    EXCEPTION WHEN SQLSTATE 'P0040' THEN v_code := SQLSTATE;
    END;
    ASSERT v_code = 'P0040', format('FRAG-05b: se esperaba P0040, fue %s', v_code);
    RAISE NOTICE 'FRAG-05b OK: id_lote unico entre fragmentos';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_alim integer; v_don integer;
    v_vencido integer; v_hoy integer; v_proximo integer; v_vigente integer;
    v_etiqueta text;
BEGIN
    SELECT id_alimento INTO v_alim FROM core.alimentos ORDER BY id_alimento LIMIT 1;
    SELECT id_donante  INTO v_don  FROM core.donantes ORDER BY id_donante LIMIT 1;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 200, CURRENT_DATE - 1, 5, 5) RETURNING id_lote INTO v_vencido;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 200, CURRENT_DATE,     5, 5) RETURNING id_lote INTO v_hoy;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 200, CURRENT_DATE + 15, 5, 5) RETURNING id_lote INTO v_proximo;
    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia)
    VALUES (v_alim, v_don, CURRENT_DATE - 200, CURRENT_DATE + 100, 5, 5) RETURNING id_lote INTO v_vigente;

    SELECT vigencia INTO v_etiqueta FROM core.v_lotes_vigencia WHERE id_lote = v_vencido;
    ASSERT v_etiqueta = 'Vencido',   format('RPT-09: vencido dio %s', v_etiqueta);
    SELECT vigencia INTO v_etiqueta FROM core.v_lotes_vigencia WHERE id_lote = v_hoy;
    ASSERT v_etiqueta = 'Vence hoy', format('RPT-09: hoy dio %s', v_etiqueta);
    SELECT vigencia INTO v_etiqueta FROM core.v_lotes_vigencia WHERE id_lote = v_proximo;
    ASSERT v_etiqueta = 'Próximo a vencer', format('RPT-09b: limite +15 dio %s', v_etiqueta);
    SELECT vigencia INTO v_etiqueta FROM core.v_lotes_vigencia WHERE id_lote = v_vigente;
    ASSERT v_etiqueta = 'Vigente',   format('RPT-10: vigente dio %s', v_etiqueta);

    RAISE NOTICE 'RPT-09/10 OK: Vencido, Vence hoy, Proximo a vencer y Vigente';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_sur integer; v_norte integer; v_nueva integer;
    v_ene_prev integer; v_feb_prev integer; v_mar_prev integer;
    v_ene integer; v_feb integer; v_mar integer;
    v_cols text[]; v_dif integer; v_zonas integer; v_id_sol integer;
BEGIN
    SELECT id_organizacion INTO v_sur   FROM core.organizaciones WHERE zona = 'Zona Sur' ORDER BY id_organizacion LIMIT 1;
    SELECT id_organizacion INTO v_norte FROM core.organizaciones WHERE zona = 'Zona Norte' ORDER BY id_organizacion LIMIT 1;

    SELECT COALESCE(enero,0), COALESCE(febrero,0), COALESCE(marzo,0)
      INTO v_ene_prev, v_feb_prev, v_mar_prev
      FROM core.v_rpt_zona_mes WHERE zona = 'Zona Sur';
    v_ene_prev := COALESCE(v_ene_prev,0); v_feb_prev := COALESCE(v_feb_prev,0); v_mar_prev := COALESCE(v_mar_prev,0);

    INSERT INTO core.organizaciones (nombre, zona, beneficiarios_activos)
    VALUES ('Comedor Vecinal Sur', 'Zona Sur', 10)
    RETURNING id_organizacion INTO v_nueva;

    INSERT INTO core.solicitudes (id_organizacion, fecha_captura, estado, fecha_confirmacion)
    VALUES (v_sur, TIMESTAMPTZ '2026-01-30 10:00', 'Confirmada', TIMESTAMPTZ '2026-02-02 10:00')
    RETURNING id_solicitud INTO v_id_sol;

    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    SELECT v_id_sol, id_alimento, 1 FROM core.alimentos ORDER BY id_alimento LIMIT 3;

    INSERT INTO core.solicitudes (id_organizacion, fecha_captura, estado, fecha_confirmacion)
    VALUES (v_nueva, TIMESTAMPTZ '2026-02-10 10:00', 'Confirmada', TIMESTAMPTZ '2026-02-11 10:00');

    INSERT INTO core.solicitudes (id_organizacion, fecha_captura, estado)
    VALUES (v_norte, TIMESTAMPTZ '2026-03-05 10:00', 'Pendiente');
    INSERT INTO core.solicitudes (id_organizacion, fecha_captura, estado)
    VALUES (v_norte, TIMESTAMPTZ '2026-03-06 10:00', 'Cancelada');

    SELECT COALESCE(enero,0), COALESCE(febrero,0), COALESCE(marzo,0)
      INTO v_ene, v_feb, v_mar
      FROM core.v_rpt_zona_mes WHERE zona = 'Zona Sur';

    ASSERT v_ene = v_ene_prev,
        format('RPT-01: la confirmacion de febrero conto en enero (%s vs %s)', v_ene, v_ene_prev);
    ASSERT v_feb = v_feb_prev + 2,
        format('RPT-05: febrero subio %s, se esperaban 2', v_feb - v_feb_prev);

    SELECT COALESCE(marzo,0) INTO v_mar FROM core.v_rpt_zona_mes WHERE zona = 'Zona Norte';
    ASSERT COALESCE(v_mar,0) = 0,
        format('RPT-04: marzo conto %s con pendiente y cancelada', v_mar);

    SELECT array_agg(column_name::text ORDER BY ordinal_position) INTO v_cols
      FROM information_schema.columns
     WHERE table_schema = 'core' AND table_name = 'v_rpt_zona_mes';
    ASSERT v_cols = ARRAY['zona','enero','febrero','marzo','abril','mayo','junio',
                          'julio','agosto','septiembre','octubre','noviembre','diciembre'],
        format('RPT-06: columnas %s', v_cols);

    SELECT core.usp_refrescar_rpt_zona_mes() INTO v_zonas;
    SELECT count(*) INTO v_dif FROM (
        SELECT zona, enero, febrero, marzo, abril, mayo, junio, julio, agosto,
               septiembre, octubre, noviembre, diciembre FROM core.rpt_zona_mes
        EXCEPT
        SELECT zona, enero, febrero, marzo, abril, mayo, junio, julio, agosto,
               septiembre, octubre, noviembre, diciembre FROM core.v_rpt_zona_mes
    ) x;
    ASSERT v_dif = 0, format('RPT-07: %s zonas distintas entre tabla destino y vista', v_dif);

    ASSERT (SELECT octubre FROM core.v_rpt_zona_mes WHERE zona = 'Zona Sur') IS NULL,
        'RPT-08: octubre debia quedar NULL';

    RAISE NOTICE 'RPT-01..08 OK: Sur febrero +2 (enero intacto), Norte 0, %s zonas en la tabla destino', v_zonas;
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE
    v_sur integer; v_norte integer;
    v_pos_sur integer; v_pos_norte integer; v_pos_resto integer;
    v_sols integer; v_renglones integer;
BEGIN
    SELECT id_organizacion INTO v_sur   FROM core.organizaciones WHERE zona = 'Zona Sur' ORDER BY id_organizacion LIMIT 1;
    SELECT id_organizacion INTO v_norte FROM core.organizaciones WHERE zona = 'Zona Norte' ORDER BY id_organizacion LIMIT 1;

    INSERT INTO core.solicitudes (id_organizacion, fecha_captura, estado, fecha_confirmacion) VALUES
      (v_sur,   TIMESTAMPTZ '2026-04-01 10:00', 'Confirmada', TIMESTAMPTZ '2026-04-02 10:00'),
      (v_sur,   TIMESTAMPTZ '2026-04-02 10:00', 'Confirmada', TIMESTAMPTZ '2026-04-03 10:00'),
      (v_sur,   TIMESTAMPTZ '2026-04-03 10:00', 'Confirmada', TIMESTAMPTZ '2026-04-04 10:00'),
      (v_norte, TIMESTAMPTZ '2026-04-04 10:00', 'Confirmada', TIMESTAMPTZ '2026-04-05 10:00'),
      (v_norte, TIMESTAMPTZ '2026-04-05 10:00', 'Confirmada', TIMESTAMPTZ '2026-04-06 10:00');

    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    SELECT s.id_solicitud, a.id_alimento, 1
      FROM core.solicitudes s
      JOIN (SELECT id_alimento FROM core.alimentos ORDER BY id_alimento LIMIT 3) a ON true
     WHERE s.id_organizacion = v_sur
       AND s.estado = 'Confirmada'
       AND s.fecha_confirmacion = TIMESTAMPTZ '2026-04-02 10:00';

    SELECT solicitudes_confirmadas, renglones_surtidos, posicion
      INTO v_sols, v_renglones, v_pos_sur
      FROM core.v_ranking_organizaciones WHERE id_organizacion = v_sur;
    SELECT posicion INTO v_pos_norte FROM core.v_ranking_organizaciones WHERE id_organizacion = v_norte;
    SELECT min(posicion) INTO v_pos_resto
      FROM core.v_ranking_organizaciones WHERE id_organizacion NOT IN (v_sur, v_norte);

    ASSERT v_sols = 3,      format('RPT-12: Zona Sur conto %s solicitudes', v_sols);
    ASSERT v_renglones = 3, format('RPT-02: los 3 renglones no se reflejaron (%s)', v_renglones);
    ASSERT v_pos_sur = 1,   format('RPT-13: Zona Sur en posicion %s', v_pos_sur);
    ASSERT v_pos_norte = 2, format('RPT-13: Zona Norte en posicion %s', v_pos_norte);
    ASSERT v_pos_resto = 3, format('RPT-14: el empate debia dar posicion 3, dio %s', v_pos_resto);

    RAISE NOTICE 'RPT-12..14 OK: Sur 3 solicitudes con 3 renglones, empate denso en 3';
END $$;
ROLLBACK;
