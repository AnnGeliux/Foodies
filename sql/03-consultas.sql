SET search_path = core, public;

CREATE OR REPLACE VIEW core.v_lotes_vigencia AS
SELECT l.id_lote,
       l.id_alimento,
       a.nombre::text          AS alimento,
       a.unidad,
       l.caducidad,
       l.existencia,
       (l.caducidad - CURRENT_DATE) AS dias_para_caducar,
       CASE
           WHEN l.caducidad < CURRENT_DATE                 THEN 'Vencido'
           WHEN l.caducidad = CURRENT_DATE                 THEN 'Vence hoy'
           WHEN l.caducidad <= CURRENT_DATE + 30           THEN 'Próximo a vencer'
           WHEN l.caducidad >  CURRENT_DATE + 30           THEN 'Vigente'
       END AS vigencia
  FROM core.lotes l
  JOIN core.alimentos a ON a.id_alimento = l.id_alimento;

SET search_path = core, public;

CREATE OR REPLACE VIEW core.v_rpt_zona_mes AS
SELECT *
  FROM crosstab(
        $$SELECT o.zona::text AS zona,
                 EXTRACT(MONTH FROM s.fecha_confirmacion)::int AS mes,
                 count(DISTINCT s.id_solicitud)::int AS solicitudes
            FROM core.solicitudes s
            JOIN core.organizaciones o ON o.id_organizacion = s.id_organizacion
           WHERE s.estado = 'Confirmada'
             AND s.fecha_confirmacion IS NOT NULL
           GROUP BY 1, 2
           ORDER BY 1, 2$$,
        $$SELECT generate_series(1, 12) AS mes ORDER BY 1$$
       ) AS ct (zona text,
                enero int, febrero int, marzo int, abril int,
                mayo int, junio int, julio int, agosto int,
                septiembre int, octubre int, noviembre int, diciembre int);

DROP TABLE IF EXISTS core.rpt_zona_mes;
CREATE TABLE core.rpt_zona_mes (
    zona       text PRIMARY KEY,
    enero      integer,
    febrero    integer,
    marzo      integer,
    abril      integer,
    mayo       integer,
    junio      integer,
    julio      integer,
    agosto     integer,
    septiembre integer,
    octubre    integer,
    noviembre  integer,
    diciembre  integer
);

CREATE OR REPLACE FUNCTION core.usp_refrescar_rpt_zona_mes()
RETURNS integer AS $fn$
DECLARE
    v_filas integer;
BEGIN
    DELETE FROM core.rpt_zona_mes;

    INSERT INTO core.rpt_zona_mes
    SELECT *
      FROM crosstab(
            $$SELECT o.zona::text AS zona,
                     EXTRACT(MONTH FROM s.fecha_confirmacion)::int AS mes,
                     count(DISTINCT s.id_solicitud)::int AS solicitudes
                FROM core.solicitudes s
                JOIN core.organizaciones o ON o.id_organizacion = s.id_organizacion
               WHERE s.estado = 'Confirmada'
                 AND s.fecha_confirmacion IS NOT NULL
               GROUP BY 1, 2
               ORDER BY 1, 2$$,
            $$SELECT generate_series(1, 12) AS mes ORDER BY 1$$
           ) AS ct (zona text,
                    enero int, febrero int, marzo int, abril int,
                    mayo int, junio int, julio int, agosto int,
                    septiembre int, octubre int, noviembre int, diciembre int);

    GET DIAGNOSTICS v_filas = ROW_COUNT;
    RETURN v_filas;
END;
$fn$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = core, pg_catalog, public;

CREATE OR REPLACE VIEW core.v_rpt_zona_mes_filter AS
SELECT o.zona::text AS zona,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  1)::int AS enero,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  2)::int AS febrero,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  3)::int AS marzo,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  4)::int AS abril,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  5)::int AS mayo,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  6)::int AS junio,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  7)::int AS julio,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  8)::int AS agosto,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  9)::int AS septiembre,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) = 10)::int AS octubre,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) = 11)::int AS noviembre,
       count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) = 12)::int AS diciembre
  FROM core.solicitudes s
  JOIN core.organizaciones o ON o.id_organizacion = s.id_organizacion
 WHERE s.estado = 'Confirmada'
   AND s.fecha_confirmacion IS NOT NULL
 GROUP BY 1;

SET search_path = core, public;

CREATE OR REPLACE VIEW core.v_ranking_organizaciones AS
SELECT o.id_organizacion,
       o.nombre::text                    AS organizacion,
       o.zona,
       count(DISTINCT s.id_solicitud)    AS solicitudes_confirmadas,
       count(d.id_detalle)               AS renglones_surtidos,
       COALESCE(sum(d.cantidad_solicitada), 0) AS unidades_solicitadas,
       DENSE_RANK() OVER (ORDER BY count(DISTINCT s.id_solicitud) DESC) AS posicion
  FROM core.organizaciones o
  LEFT JOIN core.solicitudes s
         ON s.id_organizacion = o.id_organizacion
        AND s.estado = 'Confirmada'
  LEFT JOIN core.detalle_solicitudes d
         ON d.id_solicitud = s.id_solicitud
 GROUP BY o.id_organizacion, o.nombre, o.zona;

SET search_path = core, public;

CREATE OR REPLACE FUNCTION core.fn_control_zona_mes()
RETURNS TABLE (
    zona       text,
    enero      integer,
    febrero    integer,
    marzo      integer,
    abril      integer,
    mayo       integer,
    junio      integer,
    julio      integer,
    agosto     integer,
    septiembre integer,
    octubre    integer,
    noviembre  integer,
    diciembre  integer
) AS $fn$
    SELECT o.zona::text,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  1)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  2)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  3)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  4)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  5)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  6)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  7)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  8)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) =  9)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) = 10)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) = 11)::int,
           count(DISTINCT s.id_solicitud) FILTER (WHERE EXTRACT(MONTH FROM s.fecha_confirmacion) = 12)::int
      FROM core.solicitudes s
      JOIN core.organizaciones o ON o.id_organizacion = s.id_organizacion
     WHERE s.estado = 'Confirmada'
       AND s.fecha_confirmacion IS NOT NULL
     GROUP BY 1;
$fn$ LANGUAGE sql SECURITY DEFINER SET search_path = core, pg_catalog, public;

REVOKE ALL ON FUNCTION core.fn_control_zona_mes() FROM PUBLIC;