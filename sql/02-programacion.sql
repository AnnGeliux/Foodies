SET search_path = core, public;

CREATE OR REPLACE PROCEDURE core.usp_surtir_solicitud(
    p_id_solicitud integer,
    p_fecha_salida date DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = core, pg_catalog, public
AS $$
DECLARE
    v_folio    integer;
    v_estado   core.estado_solicitud;
    v_det      record;
    v_elegible numeric(12,2);
    v_faltan   numeric(12,2);
    v_lotes    integer;
BEGIN

    SELECT folio, estado
      INTO v_folio, v_estado
      FROM core.solicitudes
     WHERE id_solicitud = p_id_solicitud
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La solicitud % no existe', p_id_solicitud
            USING ERRCODE = 'P0002';
    END IF;

    IF v_estado <> 'Pendiente' THEN
        RAISE EXCEPTION 'La solicitud % ya no está pendiente (estado: %)', v_folio, v_estado
            USING ERRCODE = 'P0003',
                  HINT = 'Solo se surten solicitudes en estado Pendiente';
    END IF;

    PERFORM 1 FROM core.detalle_solicitudes WHERE id_solicitud = p_id_solicitud;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'La solicitud % no tiene renglones que surtir', v_folio
            USING ERRCODE = 'P0004';
    END IF;

    FOR v_det IN
        SELECT d.id_detalle, d.id_alimento, a.nombre AS alimento, d.cantidad_solicitada
          FROM core.detalle_solicitudes d
          JOIN core.alimentos a ON a.id_alimento = d.id_alimento
         WHERE d.id_solicitud = p_id_solicitud
         ORDER BY d.id_detalle
    LOOP

        PERFORM 1
           FROM core.lotes
          WHERE id_alimento = v_det.id_alimento
            AND existencia > 0
            AND caducidad >= p_fecha_salida
          ORDER BY caducidad ASC, id_lote ASC
             FOR UPDATE;

        SELECT COALESCE(SUM(existencia), 0), COUNT(*)
          INTO v_elegible, v_lotes
          FROM core.lotes
         WHERE id_alimento = v_det.id_alimento
           AND existencia > 0
           AND caducidad >= p_fecha_salida;

        IF v_elegible < v_det.cantidad_solicitada THEN
            v_faltan := v_det.cantidad_solicitada - v_elegible;
            RAISE EXCEPTION
                'Stock insuficiente para la solicitud %: % requiere % pero solo hay % elegible (faltan %)',
                v_folio, v_det.alimento, v_det.cantidad_solicitada, v_elegible, v_faltan
                USING ERRCODE = 'P0001',
                      DETAIL  = format('Alimento %s, %s lote(s) vigente(s) al %s',
                                       v_det.alimento, v_lotes, p_fecha_salida),
                      HINT    = 'Se revierte la operación completa; no se descuenta ningún lote';
        END IF;

        WITH elegibles AS (
            SELECT id_lote, existencia, caducidad
              FROM core.lotes
             WHERE id_alimento = v_det.id_alimento
               AND existencia > 0
               AND caducidad >= p_fecha_salida
        ), reparto AS (
            SELECT id_lote,
                   LEAST(
                       existencia,
                       GREATEST(0::numeric,
                                v_det.cantidad_solicitada
                                - COALESCE(SUM(existencia) OVER (
                                      ORDER BY caducidad ASC, id_lote ASC
                                      ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0))
                   ) AS cantidad
              FROM elegibles
        ), usados AS (
            SELECT id_lote, cantidad FROM reparto WHERE cantidad > 0
        ), salidas AS (
            INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad, fecha)
            SELECT v_det.id_detalle, u.id_lote, u.cantidad, p_fecha_salida FROM usados u
            RETURNING id_lote, cantidad
        )
        UPDATE core.lotes l
           SET existencia = l.existencia - s.cantidad
          FROM salidas s
         WHERE l.id_lote = s.id_lote;
    END LOOP;

    UPDATE core.solicitudes
       SET estado = 'Confirmada',
           fecha_confirmacion = now()
     WHERE id_solicitud = p_id_solicitud;
END;
$$;

SET search_path = core, public;

CREATE OR REPLACE FUNCTION core.usp_recibir_lote(
    p_id_alimento     integer,
    p_id_donante      integer,
    p_fecha_recepcion date,
    p_caducidad       date,
    p_existencia      numeric
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = core, pg_catalog, public
AS $$
DECLARE
    v_id_lote integer;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM core.alimentos WHERE id_alimento = p_id_alimento AND activo) THEN
        RAISE EXCEPTION 'El alimento % no existe o está inactivo', p_id_alimento
            USING ERRCODE = 'P0010';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM core.donantes WHERE id_donante = p_id_donante AND activo) THEN
        RAISE EXCEPTION 'El donante % no existe o está inactivo', p_id_donante
            USING ERRCODE = 'P0011';
    END IF;

    IF p_caducidad < p_fecha_recepcion THEN
        RAISE EXCEPTION 'La caducidad (%) no puede ser anterior a la recepción (%)',
            p_caducidad, p_fecha_recepcion
            USING ERRCODE = 'P0012',
                  HINT = 'Revisa las fechas capturadas antes de registrar el lote';
    END IF;

    IF p_existencia IS NULL OR p_existencia <= 0 THEN
        RAISE EXCEPTION 'La existencia inicial debe ser mayor que cero (recibido: %)', p_existencia
            USING ERRCODE = 'P0013';
    END IF;

    INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                            existencia_inicial, existencia)
    VALUES (p_id_alimento, p_id_donante, p_fecha_recepcion, p_caducidad,
            p_existencia, p_existencia)
    RETURNING id_lote INTO v_id_lote;

    RETURN v_id_lote;
END;
$$;

SET search_path = core, public;

CREATE OR REPLACE FUNCTION core.usp_registrar_solicitud(
    p_id_organizacion           integer,
    p_alimentos                 integer[],
    p_cantidades                integer[],
    p_id_organizacion_permitida integer DEFAULT NULL
) RETURNS TABLE (id_solicitud integer, folio integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = core, pg_catalog, public
AS $$
DECLARE
    v_id_sol  integer;
    v_folio   integer;
    v_n       integer;
    v_dups    integer;
BEGIN

    IF p_alimentos IS NULL OR coalesce(array_length(p_alimentos, 1), 0) = 0 THEN
        RAISE EXCEPTION 'La solicitud debe tener al menos un renglón'
            USING ERRCODE = 'P0030';
    END IF;

    IF coalesce(array_length(p_alimentos, 1), 0) <> coalesce(array_length(p_cantidades, 1), 0) THEN
        RAISE EXCEPTION 'Hay % alimentos y % cantidades: deben coincidir',
            coalesce(array_length(p_alimentos, 1), 0), coalesce(array_length(p_cantidades, 1), 0)
            USING ERRCODE = 'P0031';
    END IF;

    IF p_id_organizacion_permitida IS NOT NULL
       AND p_id_organizacion <> p_id_organizacion_permitida THEN
        RAISE EXCEPTION 'La organización % no corresponde a la del usuario autenticado (%)',
            p_id_organizacion, p_id_organizacion_permitida
            USING ERRCODE = 'P0032',
                  HINT = 'La organización se toma de la sesión, nunca del formulario';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM core.organizaciones o
                    WHERE o.id_organizacion = p_id_organizacion AND o.activa) THEN
        RAISE EXCEPTION 'La organización % no existe o está inactiva', p_id_organizacion
            USING ERRCODE = 'P0033';
    END IF;

    SELECT count(*) INTO v_n
      FROM unnest(p_alimentos) AS t(id)
      JOIN core.alimentos a ON a.id_alimento = t.id AND a.activo;
    IF v_n <> array_length(p_alimentos, 1) THEN
        RAISE EXCEPTION 'Alguno de los alimentos no existe o está inactivo'
            USING ERRCODE = 'P0034';
    END IF;

    SELECT count(*) - count(DISTINCT t.id) INTO v_dups
      FROM unnest(p_alimentos) AS t(id);
    IF v_dups > 0 THEN
        RAISE EXCEPTION 'Hay % alimento(s) repetido(s) en la solicitud', v_dups
            USING ERRCODE = 'P0035';
    END IF;

    IF EXISTS (SELECT 1 FROM unnest(p_cantidades) AS c(v) WHERE c.v IS NULL OR c.v <= 0) THEN
        RAISE EXCEPTION 'Todas las cantidades deben ser mayores que cero'
            USING ERRCODE = 'P0036';
    END IF;

    INSERT INTO core.solicitudes AS s (id_organizacion)
    VALUES (p_id_organizacion)
    RETURNING s.id_solicitud, s.folio INTO v_id_sol, v_folio;

    INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
    SELECT v_id_sol, t.id, t.cant
      FROM unnest(p_alimentos, p_cantidades) AS t(id, cant);

    RETURN QUERY SELECT v_id_sol, v_folio;
END;
$$;

SET search_path = core, public;

CREATE OR REPLACE FUNCTION core.usp_consultar_origen_salida(p_id_salida integer)
RETURNS TABLE (
    id_salida      integer,
    folio          integer,
    fecha_salida   timestamptz,
    cantidad       numeric(12,2),
    id_lote        integer,
    alimento       text,
    unidad         core.unidad_inventario,
    caducidad      date,
    id_donante     integer,
    donante        text,
    donante_correo citext,
    organizacion   text,
    zona           core.zona_geografica
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    RETURN QUERY
    SELECT s.id_salida, sol.folio, s.fecha, s.cantidad::numeric(12,2),
           l.id_lote, a.nombre::text, a.unidad, l.caducidad,
           d.id_donante, d.nombre, d.correo,
           o.nombre::text, o.zona
      FROM core.salidas_lote s
      JOIN core.detalle_solicitudes ds ON ds.id_detalle = s.id_detalle
      JOIN core.solicitudes sol       ON sol.id_solicitud = ds.id_solicitud
      JOIN core.organizaciones o      ON o.id_organizacion = sol.id_organizacion
      JOIN core.lotes l               ON l.id_lote = s.id_lote
      JOIN core.alimentos a           ON a.id_alimento = l.id_alimento
      JOIN core.donantes d            ON d.id_donante = l.id_donante
     WHERE s.id_salida = p_id_salida;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La salida % no existe', p_id_salida
            USING ERRCODE = 'P0037';
    END IF;
END;
$$;

SET search_path = core, public;

CREATE OR REPLACE FUNCTION core.fn_val_salidas_lote() RETURNS trigger AS $$
DECLARE
    v_id_alimento_lote  integer;
    v_caducidad         date;
    v_existencia        numeric(12,2);
    v_id_alimento_det   integer;
    v_cantidad_det      numeric(12,2);
    v_ya_salido         numeric(12,2);
BEGIN
    SELECT l.id_alimento, l.caducidad, l.existencia
      INTO v_id_alimento_lote, v_caducidad, v_existencia
      FROM core.lotes l
     WHERE l.id_lote = NEW.id_lote;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El lote % no existe', NEW.id_lote
            USING ERRCODE = 'P0021';
    END IF;

    SELECT d.id_alimento, d.cantidad_solicitada
      INTO v_id_alimento_det, v_cantidad_det
      FROM core.detalle_solicitudes d
     WHERE d.id_detalle = NEW.id_detalle;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El detalle % no existe', NEW.id_detalle
            USING ERRCODE = 'P0022';
    END IF;

    IF v_id_alimento_lote <> v_id_alimento_det THEN
        RAISE EXCEPTION
            'El lote % es del alimento % y el detalle % pide el alimento %',
            NEW.id_lote, v_id_alimento_lote, NEW.id_detalle, v_id_alimento_det
            USING ERRCODE = 'P0020',
                  HINT = 'Una salida nunca cruza alimentos distintos';
    END IF;

    IF v_caducidad < NEW.fecha::date THEN
        RAISE EXCEPTION 'El lote % caducó el % y la salida es del %',
            NEW.id_lote, v_caducidad, NEW.fecha::date
            USING ERRCODE = 'P0023';
    END IF;

    IF v_existencia <= 0 THEN
        RAISE EXCEPTION 'El lote % no tiene existencia', NEW.id_lote
            USING ERRCODE = 'P0024';
    END IF;

    IF NEW.cantidad > v_existencia THEN
        RAISE EXCEPTION 'La salida de % excede la existencia % del lote %',
            NEW.cantidad, v_existencia, NEW.id_lote
            USING ERRCODE = 'P0024';
    END IF;

    SELECT COALESCE(SUM(s.cantidad), 0) INTO v_ya_salido
      FROM core.salidas_lote s
     WHERE s.id_detalle = NEW.id_detalle
       AND (TG_OP = 'INSERT' OR s.id_salida <> NEW.id_salida);

    IF v_ya_salido + NEW.cantidad > v_cantidad_det THEN
        RAISE EXCEPTION
            'El detalle % pide % y ya tiene %: la salida de % sobresurte',
            NEW.id_detalle, v_cantidad_det, v_ya_salido, NEW.cantidad
            USING ERRCODE = 'P0025',
                  HINT = 'Reparte el faltante, no el total';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_val_salidas_lote ON core.salidas_lote;
CREATE TRIGGER trg_val_salidas_lote
    BEFORE INSERT OR UPDATE OF cantidad, id_lote, id_detalle ON core.salidas_lote
    FOR EACH ROW EXECUTE FUNCTION core.fn_val_salidas_lote();

CREATE OR REPLACE FUNCTION core.fn_val_salidas_conjunto() RETURNS trigger AS $$
DECLARE
    v_reg record;
BEGIN
    FOR v_reg IN
        SELECT s.id_lote, SUM(s.cantidad) AS total
          FROM core.salidas_lote s
         WHERE s.id_lote IN (SELECT id_lote FROM nuevos)
         GROUP BY s.id_lote
    LOOP
        IF v_reg.total > (SELECT l.existencia_inicial FROM core.lotes l WHERE l.id_lote = v_reg.id_lote) THEN
            RAISE EXCEPTION
                'El conjunto de salidas del lote % suma % y su existencia inicial fue %',
                v_reg.id_lote, v_reg.total,
                (SELECT l.existencia_inicial FROM core.lotes l WHERE l.id_lote = v_reg.id_lote)
                USING ERRCODE = 'P0026',
                      HINT = 'Se revierte el INSERT completo';
        END IF;
    END LOOP;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_val_salidas_conjunto ON core.salidas_lote;
CREATE TRIGGER trg_val_salidas_conjunto
    AFTER INSERT ON core.salidas_lote
    REFERENCING NEW TABLE AS nuevos
    FOR EACH STATEMENT EXECUTE FUNCTION core.fn_val_salidas_conjunto();

SET search_path = core, public;

CREATE OR REPLACE FUNCTION core.fn_val_confirmacion() RETURNS trigger AS $$
DECLARE
    v_renglones  integer;
    v_pendientes integer;
    v_detalle    text;
BEGIN

    IF NEW.estado <> 'Confirmada' OR OLD.estado = 'Confirmada' THEN

        IF OLD.estado = 'Confirmada' AND NEW.estado <> 'Confirmada'
           AND EXISTS (SELECT 1 FROM core.salidas_lote s
                         JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle
                        WHERE d.id_solicitud = NEW.id_solicitud) THEN
            RAISE EXCEPTION 'La solicitud % no puede volver a % : ya tiene salidas registradas',
                NEW.folio, NEW.estado
                USING ERRCODE = 'P0042',
                      HINT = 'La trazabilidad exige que una solicitud surtida siga Confirmada';
        END IF;
        RETURN NEW;
    END IF;

    SELECT count(*) INTO v_renglones
      FROM core.detalle_solicitudes WHERE id_solicitud = NEW.id_solicitud;

    IF v_renglones = 0 THEN
        RAISE EXCEPTION 'La solicitud % no tiene renglones: no puede confirmarse', NEW.folio
            USING ERRCODE = 'P0041';
    END IF;

    SELECT count(*), min(d.id_detalle::text)
      INTO v_pendientes, v_detalle
      FROM core.detalle_solicitudes d
     WHERE d.id_solicitud = NEW.id_solicitud
       AND COALESCE((SELECT sum(s.cantidad) FROM core.salidas_lote s
                      WHERE s.id_detalle = d.id_detalle), 0) <> d.cantidad_solicitada;

    IF v_pendientes > 0 THEN
        RAISE EXCEPTION 'La solicitud % no puede confirmarse: % renglón(es) sin respaldo completo de salidas',
            NEW.folio, v_pendientes
            USING ERRCODE = 'P0040',
                  HINT = 'Cada renglón necesita SUM(salidas) = cantidad_solicitada';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_val_confirmacion ON core.solicitudes;
CREATE TRIGGER trg_val_confirmacion
    BEFORE UPDATE OF estado ON core.solicitudes
    FOR EACH ROW
    EXECUTE FUNCTION core.fn_val_confirmacion();