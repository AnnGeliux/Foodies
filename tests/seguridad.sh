#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/.."

CT="${CT:-foodies-db}"
DBUSER="${DBUSER:-foodies}"
DBNAME="${DBNAME:-foodies}"

if [ -f .env ]; then
    set -a
    . ./.env
    set +a
fi
CLAVE="${FOODIES_CRYPTO_KEY:-semilla-local}"

FALLOS=0
run() { docker exec -i "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -t -A -v ON_ERROR_STOP=1 -c "$1" 2>&1; }
ok()  { echo "OK: $1"; }
bad() { echo "FALLO: $1"; FALLOS=$((FALLOS+1)); }

espera_error() {  # $1 descripción, $2 comando, $3 fragmento esperado
  local out
  out=$(run "$2")
  if echo "$out" | grep -qi "$3"; then ok "$1"; else bad "$1 -> $out"; fi
}

espera_valor() {  # $1 descripción, $2 comando, $3 valor esperado
  local out
  out=$(run "$2")
  if [[ "$out" == "$3" ]]; then ok "$1"; else bad "$1 -> esperaba [$3], obtuve [$out]"; fi
}

echo "== SEG-02/03. administración descifra RFC y documento =="
espera_valor "SEG-02: foodies_adm descifra el RFC del donante 1" \
  "SET ROLE foodies_adm; SELECT core.fn_donante_rfc(1, '$CLAVE');" \
  "DAC010101AAA"

espera_valor "SEG-03: foodies_adm descifra el documento de la organización 1" \
  "BEGIN; UPDATE core.organizaciones SET documento_cifrado = pgp_sym_encrypt('ALV020202BBB', '$CLAVE') WHERE id_organizacion = 1; SET LOCAL ROLE foodies_adm; SELECT core.fn_organizacion_documento(1, '$CLAVE'); ROLLBACK;" \
  "ALV020202BBB"

echo ""
echo "== SEG-04/13. el rol de almacén no descifra ni lee la columna =="
espera_error "SEG-04: foodies_alm no puede ejecutar fn_donante_rfc" \
  "SET ROLE foodies_alm; SELECT core.fn_donante_rfc(1, '$CLAVE');" \
  "permission denied"
espera_error "SEG-13: foodies_alm no puede leer rfc_cifrado" \
  "SET ROLE foodies_alm; SELECT rfc_cifrado FROM core.donantes LIMIT 1;" \
  "permission denied"
espera_valor "SEG-13b: foodies_alm sí ve la vista sin columnas cifradas" \
  "SET ROLE foodies_alm; SELECT count(*) FROM core.v_donantes_operativos;" \
  "3"

echo ""
echo "== SEG-10. las salidas van por la función, no por INSERT directo =="
espera_error "SEG-10: foodies_alm no inserta en salidas_lote" \
  "SET ROLE foodies_alm; INSERT INTO core.salidas_lote (id_detalle, id_lote, cantidad) VALUES (1, 1, 1);" \
  "permission denied"
espera_valor "SEG-10b: foodies_alm puede ejecutar usp_surtir_solicitud" \
  "SELECT count(*) FROM information_schema.routine_privileges WHERE grantee = 'foodies_alm' AND routine_name = 'usp_surtir_solicitud' AND privilege_type = 'EXECUTE';" \
  "1"
espera_valor "SEG-09: foodies_alm no puede falsificar la auditoría" \
  "SELECT has_table_privilege('foodies_alm', 'core.lotes_insertados', 'INSERT');" \
  "f"
espera_valor "SEG-09b: foodies_alm recibe lotes solo por usp_recibir_lote" \
  "BEGIN; SET LOCAL ROLE foodies_alm; SELECT core.usp_recibir_lote(1, 1, CURRENT_DATE, CURRENT_DATE + 30, 1) IS NOT NULL; ROLLBACK;" \
  "t"
espera_error "SEG-09c: foodies_alm no escribe lotes por fuera del procedimiento" \
  "SET ROLE foodies_alm; INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia) VALUES (1, 1, CURRENT_DATE, CURRENT_DATE + 30, 1, 1);" \
  "permission denied"

echo ""
echo "== SEG-11. el rol de reportes no escribe y sí lee las vistas =="
espera_error "SEG-11: foodies_rep no inserta en lotes" \
  "SET ROLE foodies_rep; INSERT INTO core.lotes (id_alimento, id_donante, fecha_recepcion, caducidad, existencia_inicial, existencia) VALUES (1, 1, CURRENT_DATE, CURRENT_DATE + 30, 1, 1);" \
  "permission denied"
espera_valor "SEG-11b: foodies_rep lee la tabla destino del PIVOT" \
  "SET ROLE foodies_rep; SELECT count(*) >= 0 FROM core.rpt_zona_mes;" \
  "t"
espera_error "SEG-11c: foodies_rep no toca las tablas base" \
  "SET ROLE foodies_rep; SELECT count(*) FROM core.solicitudes;" \
  "permission denied"

echo ""
echo "== SEG-14. el rol se deriva de la identidad, sin fallback =="
espera_valor "SEG-14: SET LOCAL ROLE cambia la identidad de la sesión" \
  "BEGIN; SET LOCAL ROLE foodies_rep; SELECT current_user; ROLLBACK;" \
  "foodies_rep"
espera_valor "SEG-14b: la sesión vuelve al rol de servicio al cerrar el bloque" \
  "BEGIN; SET LOCAL ROLE foodies_rep; ROLLBACK; SELECT current_user;" \
  "foodies"

echo ""
echo "== SEG-05. la clave de cifrado no queda en la sesión =="
espera_error "SEG-05: con clave incorrecta el descifrado falla" \
  "SET ROLE foodies_adm; SELECT core.fn_donante_rfc(1, 'clave-equivocada');" \
  "Wrong key"
espera_valor "SEG-05b: la clave no queda como ajuste de sesión" \
  "SET LOCAL ROLE foodies_adm; SELECT count(*) = 0 FROM pg_settings WHERE setting LIKE '%semilla-local%';" \
  "t"

echo ""
echo "== SEG-07. sin secretos en el árbol versionado =="
PW=""
if [[ -f .env ]]; then PW=$(grep -E '^POSTGRES_PASSWORD=' .env | cut -d= -f2- | tr -d '"'"'"''); fi
if [[ -z "$PW" ]]; then
  bad "SEG-07: no hay .env local para comparar (la prueba necesita la contraseña real)"
elif git grep -qF -- "$PW" 2>/dev/null; then
  bad "SEG-07: la contraseña de la base aparece en archivos versionados"
else
  ok "SEG-07: la contraseña de la base no aparece en ningún archivo versionado"
fi
if git ls-files | grep -qE '(^|/)\.env$|(^|/)secrets/'; then
  bad "SEG-07b: .env o secrets/ están versionados"
else
  ok "SEG-07b: ni .env ni secrets/ están versionados"
fi

echo ""
echo "== SEG-08. auditoría y bitácora sin texto plano sensible =="
espera_valor "SEG-08: ningún espejo contiene el RFC descifrado ni el documento" \
  "SELECT count(*) = 0 FROM (
     SELECT to_jsonb(d)::text AS t FROM core.lotes_insertados d
     UNION ALL SELECT to_jsonb(d)::text FROM core.lotes_actualizados d
     UNION ALL SELECT to_jsonb(d)::text FROM core.lotes_eliminados d
     UNION ALL SELECT to_jsonb(d)::text FROM core.solicitudes_insertados d
     UNION ALL SELECT to_jsonb(d)::text FROM core.solicitudes_actualizados d
     UNION ALL SELECT to_jsonb(d)::text FROM core.solicitudes_eliminados d
     UNION ALL SELECT to_jsonb(d)::text FROM core.salidas_lote_insertados d
     UNION ALL SELECT to_jsonb(d)::text FROM core.salidas_lote_actualizados d
     UNION ALL SELECT to_jsonb(d)::text FROM core.salidas_lote_eliminados d) x
   WHERE t LIKE '%DAC010101AAA%' OR t LIKE '%ALV020202BBB%';" \
  "t"
espera_valor "SEG-08b: la bitácora no guarda datos fiscales" \
  "SELECT count(*) = 0 FROM core.bitacora_errores WHERE mensaje_error LIKE '%DAC010101%' OR mensaje_error LIKE '%ALV020202%';" \
  "t"

echo ""
echo "== SEG-12. el almacén no administra usuarios =="
espera_error "SEG-12: foodies_alm no puede insertar usuarios de la aplicación" \
  "SET ROLE foodies_alm; INSERT INTO core.usuarios_app (correo, nombre, hash_password, rol, activo) VALUES ('x@y.z', 'X', 'h', 'adm', true);" \
  "permission denied"
espera_error "SEG-12b: foodies_alm no puede cambiar el rol de una cuenta" \
  "SET ROLE foodies_alm; UPDATE core.usuarios_app SET rol = 'adm';" \
  "permission denied"

echo ""
echo "== SEG-15. cada rol solo ejecuta las operaciones de su matriz =="
espera_valor "SEG-15: foodies_adm sí inserta donantes" \
  "BEGIN; SET LOCAL ROLE foodies_adm; INSERT INTO core.donantes (nombre, correo, rfc_cifrado, rfc_huella) VALUES ('Prov SEG15', 'prov.seg15@ejemplo.test', pgp_sym_encrypt('XAXX010101000','$CLAVE'), digest('XAXX010101000','sha256')); SELECT 'ok'; ROLLBACK;" \
  "ok"
espera_error "SEG-15b: foodies_alm no inserta donantes" \
  "SET ROLE foodies_alm; INSERT INTO core.donantes (nombre, correo, rfc_cifrado, rfc_huella) VALUES ('No', 'no.seg15@ejemplo.test', pgp_sym_encrypt('XAXX010101000','$CLAVE'), digest('XAXX010101000','sha256'));" \
  "permission denied"
ID_SOL_MIN=$(run "SELECT COALESCE(min(id_solicitud), 1) FROM core.solicitudes WHERE estado = 'Pendiente';")
espera_error "SEG-15c: foodies_rep no surte solicitudes" \
  "SET ROLE foodies_rep; CALL core.usp_surtir_solicitud($ID_SOL_MIN, CURRENT_DATE);" \
  "permission denied"

echo ""
echo "== SEG-16. configuración local vs producción =="
if grep -q "sslmode" .env.example 2>/dev/null; then
  ok "SEG-16: .env.example documenta sslmode (la configuración de producción se declara explícita)"
else
  bad "SEG-16: .env.example no documenta sslmode"
fi
if grep -rqi "sslmode=disable" app/ .env.example 2>/dev/null; then
  bad "SEG-16b: hay un sslmode=disable en la configuración de la aplicación"
else
  ok "SEG-16b: la aplicación no fija sslmode=disable"
fi

echo ""
echo "== SEG-17. usuario de aplicación además del login compartido =="
espera_valor "SEG-17: el espejo guarda usuario_bd y usuario_app" \
  "BEGIN; SET LOCAL foodies.usuario_app = 'almacen@foodies.test'; SET LOCAL ROLE foodies_alm; DO \$\$ BEGIN PERFORM core.usp_recibir_lote(1, 1, CURRENT_DATE, CURRENT_DATE + 40, 3); END \$\$; RESET ROLE; SELECT usuario_bd || '|' || usuario_app FROM core.lotes_insertados ORDER BY id_registro DESC LIMIT 1; ROLLBACK;" \
  "foodies_alm|almacen@foodies.test"

echo ""
echo "== SEG-18. el almacen refresca el reporte por zona =="
espera_valor "SEG-18: foodies_alm refresca el reporte sin tocar la tabla" \
  "SET ROLE foodies_alm; SELECT core.usp_refrescar_rpt_zona_mes() >= 0;" \
  "t"

echo ""
if [[ "$FALLOS" -eq 0 ]]; then
  echo "TODAS LAS PRUEBAS DE SEGURIDAD PASARON"
else
  echo "FALLARON $FALLOS PRUEBAS DE SEGURIDAD"
  exit 1
fi
