#!/usr/bin/env bash
set -euo pipefail

: "${DATABASE_URL:?falta DATABASE_URL}"
: "${FOODIES_CRYPTO_KEY:?falta FOODIES_CRYPTO_KEY}"
: "${DJANGO_SECRET_KEY:?falta DJANGO_SECRET_KEY}"

echo "== esperando la base =="
python - <<'PY'
import os, sys, time
import psycopg

url = os.environ["DATABASE_URL"]
for intento in range(1, 61):
    try:
        with psycopg.connect(url, connect_timeout=3) as conexion:
            conexion.execute("select 1")
        print("base lista")
        break
    except Exception as exc:
        print(f"  {intento}/60: {exc}", file=sys.stderr)
        time.sleep(2)
else:
    sys.exit("la base no respondió en 120 s")
PY

ESQUEMA=$(psql "$DATABASE_URL" -tAc \
  "select 1 from information_schema.schemata where schema_name = 'core'" | tr -d '[:space:]')

if [ "$ESQUEMA" != "1" ]; then
  echo "== cargando esquema y seed (primer arranque) =="
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
       -v crypto_key="$FOODIES_CRYPTO_KEY" \
       -f /app/sql/00-instalar.sql
else
  echo "== esquema core ya existe: no se recarga =="
fi

PORTAL=$(psql "$DATABASE_URL" -tAc \
  "select 1 from information_schema.tables where table_schema = 'portal' and table_name = 'cuentas'" | tr -d '[:space:]')
if [ "$PORTAL" != "1" ]; then
  echo "== cargando el portal de donantes y organizaciones =="
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
       -f /app/sql/05-portal.sql
fi

echo "== otorgando los roles al usuario de conexión =="
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 <<'SQL'
DO $$
DECLARE
    r text;
BEGIN
    FOREACH r IN ARRAY ARRAY['foodies_adm', 'foodies_alm', 'foodies_rep', 'foodies_ext'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('GRANT %I TO %I', r, current_user);
        END IF;
    END LOOP;
END $$;
SQL

echo "== cuentas de práctica =="
python manage.py sembrar_usuarios

echo "== refrescando el reporte por zona y mes =="
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -c "SELECT core.usp_refrescar_rpt_zona_mes();" >/dev/null || true

echo "== gunicorn =="
exec gunicorn foodies.wsgi:application \
  --bind "0.0.0.0:${PORT:-8000}" \
  --workers "${WEB_CONCURRENCY:-2}" \
  --threads 4 \
  --timeout 60 \
  --access-logfile - \
  --error-logfile -
