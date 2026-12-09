#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/.."

CT="${CT:-foodies-db}"
DBUSER="${DBUSER:-foodies}"
DBNAME="${DBNAME:-foodies}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FALLOS=0
run() { docker exec -i "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -t -A -v ON_ERROR_STOP=1 -c "$1" 2>&1; }
ok()  { echo "OK: $1"; }
num_eq() { awk -v a="$1" -v b="$2" 'BEGIN{exit !(a==b)}'; }
bad() { echo "FALLO: $1"; FALLOS=$((FALLOS+1)); }

ID_ARROZ=$(run "INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('Prueba Concurrencia Arroz', 'kg', 'Prueba') ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento;")
ID_FRIJOL=$(run "INSERT INTO core.alimentos (nombre, unidad, categoria) VALUES ('Prueba Concurrencia', 'kg', 'Prueba') ON CONFLICT (nombre) DO UPDATE SET activo = true RETURNING id_alimento;")
ID_DON=$(run "SELECT id_donante FROM core.donantes ORDER BY id_donante LIMIT 1;")
ID_ORG=$(run "SELECT id_organizacion FROM core.organizaciones ORDER BY id_organizacion LIMIT 1;")
HOY=$(date +%Y-%m-%d)

echo "== preparando lotes y solicitudes =="
LOTE_ARROZ=$(run "SELECT core.usp_recibir_lote($ID_ARROZ, $ID_DON, DATE '$HOY', DATE '2027-12-31', 100);")
LOTE_FRIJOL=$(run "SELECT core.usp_recibir_lote($ID_FRIJOL, $ID_DON, DATE '$HOY', DATE '2027-12-31', 10);")
echo "lote de arroz $LOTE_ARROZ, lote de frijol $LOTE_FRIJOL"
FRIJOL_ANTES=$(run "SELECT COALESCE(sum(existencia),0) FROM core.lotes WHERE id_alimento = $ID_FRIJOL;")

SOL_A=$(run "SELECT id_solicitud FROM core.usp_registrar_solicitud($ID_ORG, ARRAY[$ID_ARROZ]::integer[], ARRAY[10]::integer[]);")
SOL_B=$(run "SELECT id_solicitud FROM core.usp_registrar_solicitud($ID_ORG, ARRAY[$ID_FRIJOL]::integer[], ARRAY[8]::integer[]);")
SOL_C=$(run "SELECT id_solicitud FROM core.usp_registrar_solicitud($ID_ORG, ARRAY[$ID_FRIJOL]::integer[], ARRAY[8]::integer[]);")
echo "solicitudes de arroz $SOL_A, frijol $SOL_B y $SOL_C"

echo ""
echo "== TX-09. dos sesiones surten la solicitud $SOL_A =="
docker exec -i "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -t -A -c \
  "BEGIN; CALL core.usp_surtir_solicitud($SOL_A, DATE '$HOY'); SELECT pg_sleep(2); COMMIT;" \
  > "$TMP/tx09_a.txt" 2>&1 &
PID_A=$!
sleep 0.7
docker exec -i "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -t -A -c \
  "BEGIN; CALL core.usp_surtir_solicitud($SOL_A, DATE '$HOY'); COMMIT;" \
  > "$TMP/tx09_b.txt" 2>&1 &
PID_B=$!
wait $PID_A $PID_B

SALIDAS_A=$(run "SELECT count(*) FROM core.salidas_lote s JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle WHERE d.id_solicitud = $SOL_A;")
KG_A=$(run "SELECT COALESCE(sum(s.cantidad),0) FROM core.salidas_lote s JOIN core.detalle_solicitudes d ON d.id_detalle = s.id_detalle WHERE d.id_solicitud = $SOL_A;")
ESTADO_A=$(run "SELECT estado FROM core.solicitudes WHERE id_solicitud = $SOL_A;")

num_eq "$KG_A" 10 && ok "TX-09: se descontaron 10 kg, no 20 (en $SALIDAS_A lotes)" || bad "TX-09: se descontaron $KG_A kg"
[[ "$ESTADO_A" == "Confirmada" ]] && ok "TX-09b: la solicitud quedó Confirmada" || bad "TX-09b: estado $ESTADO_A"
if grep -qi "no está pendiente\|P0003" "$TMP/tx09_b.txt"; then
  ok "TX-09c: la segunda sesión reportó el estado, no duplicó"
else
  bad "TX-09c: la segunda sesión no reportó rechazo: $(tr '\n' ' ' < "$TMP/tx09_b.txt" | cut -c1-160)"
fi

echo ""
echo "== TX-10. dos sesiones compiten por 10 kg de frijol =="
docker exec -i "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -t -A -c \
  "BEGIN; CALL core.usp_surtir_solicitud($SOL_B, DATE '$HOY'); SELECT pg_sleep(2); COMMIT;" \
  > "$TMP/tx10_a.txt" 2>&1 &
PID_A=$!
sleep 0.7
docker exec -i "$CT" psql -U "$DBUSER" -d "$DBNAME" -q -t -A -c \
  "BEGIN; CALL core.usp_surtir_solicitud($SOL_C, DATE '$HOY'); COMMIT;" \
  > "$TMP/tx10_b.txt" 2>&1 &
PID_B=$!
wait $PID_A $PID_B

EXIST_FRIJOL=$(run "SELECT COALESCE(sum(existencia),0) FROM core.lotes WHERE id_alimento = $ID_FRIJOL;")
CONFIRMADAS=$(run "SELECT count(*) FROM core.solicitudes WHERE id_solicitud IN ($SOL_B, $SOL_C) AND estado = 'Confirmada';")
NEGATIVAS=$(run "SELECT count(*) FROM core.lotes WHERE existencia < 0;")

CONSUMIDO=$(awk -v a="$FRIJOL_ANTES" -v b="$EXIST_FRIJOL" 'BEGIN{printf "%.2f", a-b}')
num_eq "$CONSUMIDO" 8 && ok "TX-10: se consumieron 8 kg (una sola solicitud), quedan $EXIST_FRIJOL" \
  || bad "TX-10: se consumieron $CONSUMIDO kg de $FRIJOL_ANTES"
num_eq "$CONFIRMADAS" 1 && ok "TX-10b: solo una solicitud se surtió" || bad "TX-10b: $CONFIRMADAS confirmadas"
num_eq "$NEGATIVAS" 0 && ok "TX-11: ninguna existencia negativa" || bad "TX-11: $NEGATIVAS lotes negativos"
if grep -qi "insuficiente\|P0001" "$TMP/tx10_b.txt"; then
  ok "TX-10c: la segunda sesión reportó stock insuficiente"
else
  bad "TX-10c: la segunda sesión no reportó falta de stock: $(tr '\n' ' ' < "$TMP/tx10_b.txt" | cut -c1-160)"
fi

echo ""
if [[ "$FALLOS" -eq 0 ]]; then
  echo "TODAS LAS PRUEBAS DE CONCURRENCIA PASARON"
else
  echo "FALLARON $FALLOS PRUEBAS DE CONCURRENCIA"
  exit 1
fi
