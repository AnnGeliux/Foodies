SET search_path = core, public;

\if :{?crypto_key}
\else
  \set crypto_key semilla-local
\endif

INSERT INTO core.donantes (nombre, correo, rfc_cifrado, rfc_huella) VALUES
 ('Distribuidora Alimentaria del Centro', 'contacto@dac-centro.org',
  pgp_sym_encrypt('DAC010101AAA', :'crypto_key', 'cipher-algo=aes256'), digest('DAC010101AAA', 'sha256')),
 ('Agropecuaria Los Valles', 'logistica@losvalles.org',
  pgp_sym_encrypt('ALV020202BBB', :'crypto_key', 'cipher-algo=aes256'), digest('ALV020202BBB', 'sha256')),
 ('Lácteos del Bajío', 'donativos@lacteosbajio.org',
  pgp_sym_encrypt('LDB030303CCC', :'crypto_key', 'cipher-algo=aes256'), digest('LDB030303CCC', 'sha256'));

INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES
 ('Arroz Blanco Grano Largo', 'kg', 'Abarrotes'),
 ('Leche Entera',             'litro', 'Lácteos'),
 ('Frijol Negro',             'kg', 'Abarrotes'),
 ('Atún en Agua',             'pieza', 'Enlatados');

INSERT INTO core.organizaciones (nombre, zona, beneficiarios_activos, documento_cifrado) VALUES
 ('Comedor Comunitario Esperanza', 'Zona Sur',      120, pgp_sym_encrypt('ACTA-CE-2019-014', :'crypto_key', 'cipher-algo=aes256')),
 ('Albergue Norte',                'Zona Norte',     80, pgp_sym_encrypt('ACTA-AN-2021-207', :'crypto_key', 'cipher-algo=aes256')),
 ('Casa del Migrante Oriente',     'Zona Oriente',   45, pgp_sym_encrypt('ACTA-CMO-2018-031', :'crypto_key', 'cipher-algo=aes256')),
 ('Centro Vecinal Poniente',       'Zona Poniente',  60, pgp_sym_encrypt('ACTA-CVP-2022-118', :'crypto_key', 'cipher-algo=aes256'));

INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                        existencia_inicial, existencia)
SELECT a.id_alimento, d.id_donante, CURRENT_DATE - 30, CURRENT_DATE + 12, 4, 4
  FROM core.alimentos a, core.donantes d
 WHERE a.nombre = 'Arroz Blanco Grano Largo' AND d.correo = 'contacto@dac-centro.org';

INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                        existencia_inicial, existencia)
SELECT a.id_alimento, d.id_donante, CURRENT_DATE - 28, CURRENT_DATE + 40, 5, 5
  FROM core.alimentos a, core.donantes d
 WHERE a.nombre = 'Arroz Blanco Grano Largo' AND d.correo = 'logistica@losvalles.org';

INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                        existencia_inicial, existencia)
SELECT a.id_alimento, d.id_donante, CURRENT_DATE - 26, CURRENT_DATE + 75, 10, 10
  FROM core.alimentos a, core.donantes d
 WHERE a.nombre = 'Leche Entera' AND d.correo = 'donativos@lacteosbajio.org';

INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                        existencia_inicial, existencia)
SELECT a.id_alimento, d.id_donante, CURRENT_DATE - 24, CURRENT_DATE + 110, 6, 6
  FROM core.alimentos a, core.donantes d
 WHERE a.nombre = 'Frijol Negro' AND d.correo = 'logistica@losvalles.org';

INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad,
                        existencia_inicial, existencia)
SELECT a.id_alimento, d.id_donante, CURRENT_DATE - 22, CURRENT_DATE + 180, 24, 24
  FROM core.alimentos a, core.donantes d
 WHERE a.nombre = 'Atún en Agua' AND d.correo = 'contacto@dac-centro.org';

INSERT INTO core.solicitudes (id_organizacion)
SELECT id_organizacion FROM core.organizaciones WHERE nombre = 'Comedor Comunitario Esperanza';

INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
SELECT s.id_solicitud, a.id_alimento, 7
  FROM core.solicitudes s, core.alimentos a
 WHERE s.folio = 1001 AND a.nombre = 'Arroz Blanco Grano Largo';

INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
SELECT s.id_solicitud, a.id_alimento, 3
  FROM core.solicitudes s, core.alimentos a
 WHERE s.folio = 1001 AND a.nombre = 'Leche Entera';

INSERT INTO core.solicitudes (id_organizacion)
SELECT id_organizacion FROM core.organizaciones WHERE nombre = 'Albergue Norte';

INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
SELECT s.id_solicitud, a.id_alimento, 4
  FROM core.solicitudes s, core.alimentos a
 WHERE s.folio = 1002 AND a.nombre = 'Frijol Negro';

INSERT INTO core.solicitudes (id_organizacion)
SELECT id_organizacion FROM core.organizaciones WHERE nombre = 'Casa del Migrante Oriente';

INSERT INTO core.detalle_solicitudes (id_solicitud, id_alimento, cantidad_solicitada)
SELECT s.id_solicitud, a.id_alimento, 50
  FROM core.solicitudes s, core.alimentos a
 WHERE s.folio = 1003 AND a.nombre = 'Arroz Blanco Grano Largo';

SELECT (SELECT count(*) FROM core.donantes)        AS donantes,
       (SELECT count(*) FROM core.alimentos)       AS alimentos,
       (SELECT count(*) FROM core.organizaciones)  AS organizaciones,
       (SELECT count(*) FROM core.lotes)           AS lotes,
       (SELECT count(*) FROM core.solicitudes)     AS solicitudes;