#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/.."

CT="${CT:-foodies-db}"
DBUSER="${DBUSER:-foodies}"
DBNAME="${DBNAME:-foodies}"

FALLOS=0
ok()  { echo "OK: $1"; }
bad() { echo "FALLO: $1"; FALLOS=$((FALLOS+1)); }
run() { docker exec -i "$CT" psql -U "$DBUSER" -d "${2:-$DBNAME}" -q -t -A -v ON_ERROR_STOP=1 -c "$1" 2>&1; }

echo "== carga limpia en base desechable =="
SB="foodies_sandbox_entrega"
run "DROP DATABASE IF EXISTS $SB;" postgres >/dev/null 2>&1
run "CREATE DATABASE $SB;" postgres >/dev/null 2>&1
if [[ "$(run "SELECT count(*) FROM pg_database WHERE datname='$SB';" postgres)" == "1" ]]; then
  docker cp sql "$CT:/tmp/sql_sandbox" >/dev/null 2>&1
  if docker exec -i "$CT" psql -U "$DBUSER" -d "$SB" -q -v ON_ERROR_STOP=1 -f /tmp/sql_sandbox/00-instalar.sql >/dev/null 2>&1; then
    TABLAS=$(run "SELECT count(*) FROM information_schema.tables WHERE table_schema='core' AND table_type='BASE TABLE';" "$SB")
    ok "la carga completa funciona en la base desechable ($TABLAS tablas)"
  else
    bad "la carga falló en la base desechable"
  fi
  run "DROP DATABASE IF EXISTS $SB;" postgres >/dev/null 2>&1
else
  bad "no se pudo crear la base desechable"
fi

echo ""
echo "== segunda ejecución idempotente =="
antes_t=$(run "SELECT count(*) FROM information_schema.tables WHERE table_schema='core';")
antes_i=$(run "SELECT count(*) FROM pg_indexes WHERE schemaname='core';")
antes_c=$(run "SELECT count(*) FROM pg_constraint c JOIN pg_namespace n ON n.oid=c.connamespace WHERE n.nspname='core';")
docker cp sql "$CT:/tmp/sql_entrega" >/dev/null 2>&1
if docker exec -i "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -v ON_ERROR_STOP=1 -f /tmp/sql_entrega/00-instalar.sql >/dev/null 2>&1; then
  despues_t=$(run "SELECT count(*) FROM information_schema.tables WHERE table_schema='core';")
  despues_i=$(run "SELECT count(*) FROM pg_indexes WHERE schemaname='core';")
  despues_c=$(run "SELECT count(*) FROM pg_constraint c JOIN pg_namespace n ON n.oid=c.connamespace WHERE n.nspname='core';")
  if [[ "$antes_t" == "$despues_t" && "$antes_i" == "$despues_i" && "$antes_c" == "$despues_c" ]]; then
    ok "segunda carga idéntica ($despues_t tablas, $despues_i índices, $despues_c constraints)"
  else
    bad "la segunda carga cambió objetos ($antes_t/$despues_t tablas, $antes_i/$despues_i índices, $antes_c/$despues_c constraints)"
  fi
else
  bad "la segunda ejecución falló"
fi

echo ""
echo "== sin GO en los scripts =="
if grep -rqiE '^[[:space:]]*GO[[:space:]]*$' sql/ 2>/dev/null; then
  bad "hay sentencias GO en sql/"
else
  ok "ningún script de sql/ usa GO"
fi

echo ""
echo "== demostraciones =="
N_DEMOS=$(ls sql/demos/*.sql 2>/dev/null | wc -l)
if [[ "$N_DEMOS" -ge 4 ]]; then
  ok "$N_DEMOS demostraciones en sql/demos/"
else
  bad "se esperaban al menos 4 demostraciones, hay $N_DEMOS"
fi
if [[ -s sql/demos/05-error-rollback.sql ]]; then
  ok "la demostración de error y rollback está presente"
else
  bad "falta la demostración de error y rollback"
fi

echo ""
echo "== datos de prueba =="
if [[ -s sql/06-datos.sql ]]; then
  ok "datos de prueba en sql/06-datos.sql"
else
  bad "faltan los datos de prueba"
fi

echo ""
echo "== convenciones de rutinas =="
if run "SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname='core' AND p.proname LIKE 'sp\_%';" | grep -qx "0"; then
  ok "los procedimientos usan usp_, ninguno usa el prefijo sp_"
else
  bad "hay rutinas con prefijo sp_"
fi

POS_PROC=$(grep -n "02-programacion" sql/00-instalar.sql | cut -d: -f1)
POS_ROLES=$(grep -n "04-seguridad" sql/00-instalar.sql | cut -d: -f1)
if [[ -n "$POS_PROC" && -n "$POS_ROLES" && "$POS_PROC" -lt "$POS_ROLES" ]]; then
  ok "los GRANT se ejecutan después de crear los procedimientos ($POS_PROC < $POS_ROLES)"
else
  bad "los GRANT están antes de crear los procedimientos"
fi

echo ""
if [[ "$FALLOS" -eq 0 ]]; then
  echo "TODO VERDE"
else
  echo "FALLARON $FALLOS COMPROBACIONES"
  exit 1
fi
