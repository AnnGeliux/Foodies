#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

CT="${CT:-foodies-db}"
DBUSER="${DBUSER:-foodies}"
DBNAME="${DBNAME:-foodies}"

echo "== TX-06/TX-13. error sobrevive al rollback (dos conexiones) =="

set +e
docker exec "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -v ON_ERROR_STOP=1 \
  -c "DO \$\$ DECLARE v_id integer; BEGIN
        SELECT id_solicitud INTO v_id FROM core.solicitudes WHERE folio = 1003;
        CALL core.usp_surtir_solicitud(v_id, DATE '2026-11-20');
      END \$\$;" \
  >/tmp/foodies-error-a.log 2>&1
CODIGO=$?
set -e

if [ "$CODIGO" -eq 0 ]; then
  echo "FALLO: el surtido del folio 1003 debía fallar por stock insuficiente"
  exit 1
fi

if ! grep -q "Stock insuficiente para la solicitud 1003" /tmp/foodies-error-a.log; then
  echo "FALLO: la conexión A no reportó el faltante del folio 1003"
  cat /tmp/foodies-error-a.log
  exit 1
fi

docker exec "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -v ON_ERROR_STOP=1 \
  -c "SELECT core.registrar_error('usp_surtir_solicitud', 'P0001', 'Stock insuficiente para el folio 1003');" \
  >/dev/null

FILAS=$(docker exec "$CT" psql -U "$DBUSER" -d "$DBNAME" -t -A -c \
  "SELECT count(*) FROM core.bitacora_errores
    WHERE numero_error = 'P0001' AND mensaje_error LIKE '%1003%'
      AND usuario_bd IS NOT NULL;")

if [ "$FILAS" != "1" ]; then
  echo "FALLO: se esperaba 1 fila en bitacora_errores, hay $FILAS"
  exit 1
fi

echo "TX-06/TX-13 OK: el error del folio 1003 sobrevivió al rollback y quedó con usuario"
