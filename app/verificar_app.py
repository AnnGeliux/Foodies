import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("DJANGO_SETTINGS_MODULE", "foodies.settings")

import django

django.setup()

from django.test import Client
from tablero import db

FALLOS = 0

def ok(msg):
    print(f"OK: {msg}")

def bad(msg):
    global FALLOS
    FALLOS += 1
    print(f"FALLO: {msg}")

def entra(correo, clave):
    cliente = Client()
    respuesta = cliente.post("/login/", {"correo": correo, "clave": clave})
    return cliente, respuesta

cli_adm, r = entra("admin@foodies.test", "foodies-adm-2026")
if r.status_code == 302 and r["Location"] == "/":
    ok("APP-01: admin entra y va al panel")
else:
    bad(f"APP-01: login admin status {r.status_code}")

cli_mal = Client()
r = cli_mal.post("/login/", {"correo": "admin@foodies.test", "clave": "incorrecta"})
if r.status_code == 200 and "Credenciales incorrectas" in r.content.decode():
    ok("APP-01b: clave errónea rechazada con mensaje único")
else:
    bad(f"APP-01b: status {r.status_code}")

hash_guardado = db.escalar("SELECT hash_password FROM core.usuarios_app WHERE correo = 'admin@foodies.test'")
if hash_guardado and hash_guardado.startswith("pbkdf2_") and "foodies-adm-2026" not in hash_guardado:
    ok("APP-01c/SEG-06: la contraseña está como hash PBKDF2")
else:
    bad("APP-01c: la contraseña no está hasheada")

r = cli_adm.post(
    "/catalogo/donantes/",
    {"tipo": "donante", "nombre": "Donante Prueba App", "correo": "donante@app.test", "rfc": "PAP010101AA1"},
)
id_don = db.escalar("SELECT id_donante FROM core.donantes WHERE correo = 'donante@app.test'")
cifrado_visible = db.escalar("SELECT rfc_cifrado::text FROM core.donantes WHERE id_donante = %s", [id_don])
if id_don and cifrado_visible and "PAP010101AA1" not in cifrado_visible:
    ok("APP-02/SEG-01: donante creado y su RFC quedó cifrado")
else:
    bad(f"APP-02: donante {id_don} cifrado={cifrado_visible!r}")

cli_adm.post("/catalogo/organizaciones/", {"tipo": "organizacion", "nombre": "Organización Prueba App", "zona": "Zona Sur", "beneficiarios": "15"})
id_org_dos = db.escalar("SELECT id_organizacion FROM core.organizaciones WHERE nombre = 'Organización Prueba App'")
if id_org_dos:
    ok("APP-03: organización creada")
else:
    bad("APP-03: la organización no se creó")

cli_adm.post("/catalogo/alimentos/", {"tipo": "alimento", "nombre": "Arroz Prueba App", "unidad": "kg", "categoria": "Prueba"})
id_alim = db.escalar("SELECT id_alimento FROM core.alimentos WHERE nombre = 'Arroz Prueba App'")
if id_alim:
    ok("APP-04: alimento creado")
else:
    bad("APP-04: el alimento no se creó")

hoy = db.escalar("SELECT CURRENT_DATE")
lotes = []
for cantidad, caducidad in ((4, "2027-06-30"), (5, "2027-12-31")):
    cli_adm.post(
        "/lotes/nuevo/",
        {
            "id_alimento": id_alim,
            "id_donante": id_don,
            "fecha_recepcion": str(hoy),
            "caducidad": caducidad,
            "existencia": cantidad,
        },
    )
    lotes.append(
        db.escalar(
            "SELECT max(id_lote) FROM core.lotes WHERE id_alimento = %s", [id_alim]
        )
    )
existencias = db.escalar("SELECT sum(existencia) FROM core.lotes WHERE id_alimento = %s", [id_alim])
if len(set(lotes)) == 2 and existencias == 9:
    ok(f"APP-05: dos lotes recibidos ({lotes[0]} y {lotes[1]}) con 9 kg")
else:
    bad(f"APP-05: lotes {lotes} existencia {existencias}")

antes = db.escalar("SELECT COALESCE(max(id_solicitud), 0) FROM core.solicitudes")
cli_adm.post(
    "/solicitudes/nueva/",
    {"id_alimento": id_alim, "cantidad": 7, "id_organizacion": id_org_dos},
)
id_sol = db.escalar(
    "SELECT id_solicitud FROM core.solicitudes WHERE id_solicitud > %s ORDER BY id_solicitud LIMIT 1",
    [antes],
)
r = cli_adm.post(f"/solicitudes/{id_sol}/surtir/", {"fecha": str(hoy)})
salidas = db.consultar(
    """SELECT sl.cantidad, l.existencia
         FROM core.salidas_lote sl
         JOIN core.detalle_solicitudes d ON d.id_detalle = sl.id_detalle
         JOIN core.lotes l ON l.id_lote = sl.id_lote
        WHERE d.id_solicitud = %s ORDER BY sl.id_salida""",
    [id_sol],
)
cantidades = sorted(float(s["cantidad"]) for s in salidas)
if cantidades == [3.0, 4.0] and r.status_code == 302:
    ok("APP-06/ACEP: surtido 4 + 3 en dos salidas desde la interfaz")
else:
    bad(f"APP-06: salidas {cantidades} status {r.status_code}")

id_salida = db.escalar(
    """SELECT sl.id_salida FROM core.salidas_lote sl
         JOIN core.detalle_solicitudes d ON d.id_detalle = sl.id_detalle
        WHERE d.id_solicitud = %s ORDER BY sl.id_salida LIMIT 1""",
    [id_sol],
)

r = cli_adm.get(f"/salidas/{id_salida}/origen/")
cuerpo = r.content.decode()
if r.status_code == 200 and "Donante Prueba App" in cuerpo and "Arroz Prueba App" in cuerpo:
    ok("APP-07: la trazabilidad llega al donante desde la interfaz")
else:
    bad(f"APP-07: status {r.status_code}")

cli_rep, _ = entra("reportes@foodies.test", "foodies-rep-2026")
r = cli_rep.get("/lotes/nuevo/")
if r.status_code == 403:
    ok("APP-08/SEG-09: el rol de reportes recibe 403 en recepción")
else:
    bad(f"APP-08: status {r.status_code}")

r = cli_adm.post("/solicitudes/3/surtir/", {"fecha": str(hoy)})
if r.status_code == 409 and "insuficiente" in r.content.decode().lower():
    ok("APP-09/TX-07: el error de stock se muestra controlado (409), no 500")
else:
    bad(f"APP-09: status {r.status_code}")

cli_alm, _ = entra("almacen@foodies.test", "foodies-alm-2026")
id_ajena = db.escalar(
    "SELECT id_solicitud FROM core.solicitudes WHERE id_organizacion <> 1 ORDER BY id_solicitud LIMIT 1"
)
if id_ajena:
    r = cli_alm.get(f"/solicitudes/{id_ajena}/")
    if r.status_code == 200:
        ok("APP-10: el almacén atiende solicitudes de cualquier organización (ámbito del banco)")
    else:
        bad(f"APP-10: status {r.status_code}")
else:
    bad("APP-10: no hay solicitud de otra organización para probar")

r = cli_rep.get("/reportes/")
if r.status_code == 200 and "Discrepancia" not in r.content.decode():
    ok("APP-11: la pantalla de reportes coincide con la consulta de control")
else:
    bad(f"APP-11: status {r.status_code}")

from django.core.management import call_command

try:
    call_command("check", verbosity=0)
    ok("APP-12: manage.py check sin errores de configuración")
except SystemExit as exc:
    bad(f"APP-12: manage.py check devolvió {exc.code}")

def n_conexiones():
    return int(db.escalar(
        "SELECT count(*) FROM pg_stat_activity "
        "WHERE datname = current_database() AND pid <> pg_backend_pid()"
    ))

antes_conn = n_conexiones()
for _ in range(5):
    cli_rep.get("/reportes/")
despues_conn = n_conexiones()
if despues_conn - antes_conn <= 1:
    ok(f"APP-13: 5 peticiones no dejan conexiones colgadas ({antes_conn} -> {despues_conn})")
else:
    bad(f"APP-13: las conexiones crecieron de {antes_conn} a {despues_conn}")

antes_conn = n_conexiones()
cli_adm.get("/salidas/999999/origen/")
despues_conn = n_conexiones()
if despues_conn - antes_conn <= 1:
    ok("APP-13b: la conexión se cierra también cuando la petición falla")
else:
    bad(f"APP-13b: fuga de conexiones tras una petición fallida ({antes_conn} -> {despues_conn})")

errores_antes = int(db.escalar("SELECT count(*) FROM core.bitacora_errores"))
cli_adm.post("/solicitudes/999999/surtir/", {"fecha_salida": "2026-11-26"})
errores_despues = int(db.escalar("SELECT count(*) FROM core.bitacora_errores"))
if errores_despues > errores_antes:
    ultimo = db.consultar(
        "SELECT procedimiento, numero_error, usuario_app FROM core.bitacora_errores "
        "ORDER BY id_error DESC LIMIT 1"
    )[0]
    if ultimo["usuario_app"]:
        ok(f"APP-14: el error quedó en la bitácora ({ultimo['numero_error']}) con usuario {ultimo['usuario_app']}")
    else:
        bad("APP-14: la bitácora no registró la identidad de aplicación")
else:
    bad("APP-14: el error no llegó a bitacora_errores (no sobrevivió al rollback)")

from pathlib import Path as _Path

fuentes = [_Path("tablero/views.py"), _Path("tablero/db.py")]
texto = "\n".join(f.read_text(encoding="utf-8") for f in fuentes if f.exists())

if ".rollback(" not in texto:
    ok("APP-15: la aplicación no llama rollback() como sustituto de la transacción del procedimiento")
else:
    bad("APP-15: hay un rollback() explícito en la capa de aplicación")

if "INSERT INTO core.salidas_lote" not in texto:
    ok("APP-15b: la aplicación no escribe salidas_lote por su cuenta")
else:
    bad("APP-15b: la aplicación inserta directamente en salidas_lote")

if "autocommit" not in texto.lower():
    ok("TX-16: ninguna ruta parte la operación en sentencias autocommit independientes")
else:
    bad("TX-16: la capa de aplicación maneja autocommit por su cuenta")

r = cli_adm.post("/solicitudes/999999/surtir/", {"fecha_salida": "2026-11-26"})
cuerpo = r.content.decode()
if "999999" in cuerpo or "no existe" in cuerpo.lower():
    ok("APP-16: el mensaje de la vista proviene del error real de la base")
else:
    bad("APP-16: la vista no muestra el mensaje de la base")

ultimo_error = db.consultar(
    "SELECT numero_error FROM core.bitacora_errores ORDER BY id_error DESC LIMIT 1"
)[0]["numero_error"]
if ultimo_error == "P0002":
    ok(f"TX-14: la aplicación recibe el SQLSTATE real ({ultimo_error}) y lo conserva")
else:
    bad(f"TX-14: SQLSTATE registrado {ultimo_error}")

r = cli_alm.get("/solicitudes/nueva/")
if r.status_code == 200:
    ok("ACEP-06: la cuenta autorizada llega al formulario de solicitud")
else:
    bad(f"ACEP-06: el almacén no pudo abrir el formulario ({r.status_code})")

r = cli_rep.post(f"/solicitudes/{id_sol}/surtir/", {"fecha_salida": "2026-11-26"})
rechazado_app = r.status_code in (403, 302)
codigo = None
try:
    db.ejecutar(
        "SET ROLE foodies_rep; CALL core.usp_surtir_solicitud(%s, CURRENT_DATE); RESET ROLE",
        [id_sol],
    )
    rechazado_sql = False
except Exception as exc:
    rechazado_sql = "permission denied" in str(exc).lower()
    codigo = str(exc)[:60]
finally:
    try:
        db.ejecutar("RESET ROLE")
    except Exception:
        pass

if rechazado_app and rechazado_sql:
    ok("ACEP-07: la cuenta sin permiso no confirma ni desde la aplicación ni con su rol SQL")
else:
    bad(f"ACEP-07: app={rechazado_app} sql={rechazado_sql} {codigo}")

r = cli_alm.post("/solicitudes/nueva/", {
    "id_organizacion": 1,
    "id_alimento": [1, 2],
    "cantidad": [5, 3],
})
if r.status_code == 200:
    ult = db.consultar("SELECT max(id_solicitud) AS id FROM core.solicitudes", todas=False)["id"]
    renglones = int(db.escalar(
        "SELECT count(*) FROM core.detalle_solicitudes WHERE id_solicitud = %s", [ult]
    ))
    if renglones == 2:
        ok("APP-17: la solicitud interna guarda varios renglones en una sola captura")
    else:
        bad(f"APP-17: {renglones} renglones")
    db.ejecutar("DELETE FROM core.detalle_solicitudes WHERE id_solicitud = %s", [ult])
    db.ejecutar("DELETE FROM core.solicitudes WHERE id_solicitud = %s", [ult])
else:
    bad(f"APP-17: status {r.status_code}")

MESES = ["enero", "febrero", "marzo", "abril", "mayo", "junio",
         "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]

db.ejecutar("SELECT core.usp_refrescar_rpt_zona_mes()")
reporte = {f["zona"]: f for f in (db.consultar("SELECT * FROM core.rpt_zona_mes") or [])}
control = {f["zona"]: f for f in (db.consultar("SELECT * FROM core.fn_control_zona_mes()") or [])}
desalineadas = [
    zona
    for zona in sorted(set(reporte) | set(control))
    if any(
        (reporte.get(zona, {}).get(mes) or 0) != (control.get(zona, {}).get(mes) or 0)
        for mes in MESES
    )
]
if desalineadas:
    bad(f"APP-18: el reporte no cuadra en {', '.join(desalineadas)}")
else:
    ok("APP-18: el reporte por zona cuadra con el control en los doce meses")

db.ejecutar("DELETE FROM core.salidas_lote WHERE id_detalle IN (SELECT id_detalle FROM core.detalle_solicitudes WHERE id_solicitud = %s)", [id_sol])
db.ejecutar("DELETE FROM core.detalle_solicitudes WHERE id_solicitud = %s", [id_sol])
db.ejecutar("DELETE FROM core.solicitudes WHERE id_solicitud = %s", [id_sol])
db.ejecutar("DELETE FROM core.lotes WHERE id_alimento = %s", [id_alim])
db.ejecutar("DELETE FROM core.alimentos WHERE id_alimento = %s", [id_alim])
db.ejecutar("DELETE FROM core.organizaciones WHERE id_organizacion = %s", [id_org_dos])
db.ejecutar("DELETE FROM core.donantes WHERE id_donante = %s", [id_don])
db.ejecutar("SELECT core.usp_refrescar_rpt_zona_mes()")

print()
if FALLOS == 0:
    print("TODAS LAS PRUEBAS DE LA APLICACIÓN PASARON")
else:
    print(f"FALLARON {FALLOS} PRUEBAS DE LA APLICACIÓN")
    sys.exit(1)
