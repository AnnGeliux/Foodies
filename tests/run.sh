#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

CT="${CT:-foodies-db}"
DBUSER="${DBUSER:-foodies}"
DBNAME="${DBNAME:-foodies}"

if [ -f .env ]; then
    set -a
    . ./.env
    set +a
fi
CRYPTO="${FOODIES_CRYPTO_KEY:-semilla-local}"

echo "== copiando el arbol de SQL al contenedor =="
docker exec "$CT" rm -rf /tmp/sql /tmp/tests
docker cp sql "$CT":/tmp/sql  >/dev/null
docker cp tests    "$CT":/tmp/tests >/dev/null

echo "== cargando la base desde cero =="
docker exec "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -v ON_ERROR_STOP=1 \
    -v crypto_key="$CRYPTO" -f /tmp/sql/00-instalar.sql

for f in tests/sql/*.sql; do
  echo "== $f =="
  docker exec "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -v ON_ERROR_STOP=1 -f "/tmp/$f"
done

echo ""
echo "== seguridad y roles =="
bash tests/seguridad.sh

echo ""
echo "== concurrencia (dos sesiones) =="
bash tests/concurrencia.sh

echo ""
echo "== errores (dos conexiones) =="
bash tests/errores.sh

echo ""
echo "TODO VERDE"
