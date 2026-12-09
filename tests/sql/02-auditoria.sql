\set ON_ERROR_STOP on
\pset pager off

BEGIN;
DO $$
DECLARE v_id_lote integer; v_reg record; v_antes numeric;
BEGIN
    SELECT id_lote, existencia INTO v_id_lote, v_antes FROM core.lotes
     WHERE id_alimento = (SELECT id_alimento FROM core.alimentos WHERE nombre = 'Frijol Negro')
     ORDER BY caducidad LIMIT 1;
    UPDATE core.lotes SET existencia = existencia - 1 WHERE id_lote = v_id_lote;
    SELECT * INTO v_reg FROM core.lotes_actualizados ORDER BY id_registro DESC LIMIT 1;
    ASSERT v_reg.id_lote = v_id_lote, 'El registro de actualización apunta a otro lote';
    ASSERT v_reg.existencia_anterior = v_antes,
        format('Anterior incorrecto: %s (se esperaba %s)', v_reg.existencia_anterior, v_antes);
    ASSERT v_reg.existencia_actual = v_antes - 1,
        format('Actual incorrecto: %s (se esperaba %s)', v_reg.existencia_actual, v_antes - 1);
    RAISE NOTICE 'A1 OK: existencia % -> % registrada', v_antes, v_antes - 1;
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_id_lote integer; v_antes integer; v_despues integer;
BEGIN
    SELECT id_lote INTO v_id_lote FROM core.lotes
     WHERE id_alimento = (SELECT id_alimento FROM core.alimentos WHERE nombre = 'Atún en Agua');
    v_antes := (SELECT count(*) FROM core.lotes_actualizados);
    UPDATE core.lotes SET id_donante = id_donante WHERE id_lote = v_id_lote;
    v_despues := (SELECT count(*) FROM core.lotes_actualizados);
    ASSERT v_antes = v_despues, 'El trigger WHEN no filtró un UPDATE irrelevante';
    RAISE NOTICE 'A2 OK: sin filas de ruido';
END $$;
ROLLBACK;

BEGIN;
DO $$
DECLARE v_id_lote integer; v_reg record; v_id_alim integer; v_cad date;
BEGIN
    SELECT id_lote, id_alimento, caducidad INTO v_id_lote, v_id_alim, v_cad
      FROM core.lotes WHERE id_alimento = (SELECT id_alimento FROM core.alimentos WHERE nombre = 'Atún en Agua')
     LIMIT 1;
    DELETE FROM core.lotes WHERE id_lote = v_id_lote;
    SELECT * INTO v_reg FROM core.lotes_eliminados ORDER BY id_registro DESC LIMIT 1;
    ASSERT v_reg.id_lote = v_id_lote AND v_reg.id_alimento = v_id_alim AND v_reg.caducidad = v_cad,
        'La tabla espejo no conservó los datos de la fila eliminada';
    ASSERT NOT EXISTS (SELECT 1 FROM core.lotes WHERE id_lote = v_id_lote), 'El lote sigue existiendo';
    RAISE NOTICE 'A3 OK: fila respaldada y eliminada';
END $$;
ROLLBACK;

DO $$
DECLARE v_cols text;
BEGIN
    SELECT string_agg(column_name, ', ') INTO v_cols
      FROM information_schema.columns
     WHERE table_schema = 'core'
       AND (table_name LIKE '%_eliminados' OR table_name LIKE '%_actualizados');
    ASSERT v_cols IS NULL OR v_cols NOT LIKE '%rfc%',
        format('Una tabla espejo expone el RFC: %s', v_cols);
    RAISE NOTICE 'A4 OK: ninguna tabla espejo copia rfc_cifrado ni rfc_huella';
END $$;
