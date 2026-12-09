import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("DJANGO_SETTINGS_MODULE", "foodies.settings")

import django

django.setup()

from django.db import DatabaseError
from django.test import Client
from tablero import db

FALLOS = 0
ADMIN_CLAVE = os.getenv("FOODIES_ADMIN_PASSWORD") or "foodies-adm-2026"
SUF = str(int(time.time()))
CORREO_D = f"donante{SUF}@portal.test"
CORREO_O = f"comedor{SUF}@portal.test"
RFC_D = "PAP" + (SUF[-6:]).zfill(6) + "AB1"
CLAVE = "portal-2026"

def ok(msg):
    print(f"OK: {msg}")

def bad(msg):
    global FALLOS
    FALLOS += 1
    print(f"FALLO: {msg}")

def entra(correo, clave, cliente=None):
    cliente = cliente or Client()
    return cliente, cliente.post("/login/", {"correo": correo, "clave": clave})

def texto(r):
    return r.content.decode("utf-8", "replace")

r = Client().get("/login/")
if r.status_code == 200 and "Crea tu cuenta" in texto(r):
    ok("PORTAL-01: el login ofrece crear cuenta de donante u organización")
else:
    bad(f"PORTAL-01: login status {r.status_code}")

r = Client().get("/registro/?tipo=organizacion")
if r.status_code == 200 and "Beneficiarios activos" in texto(r):
    ok("PORTAL-02: el registro cambia de formulario según el tipo")
else:
    bad(f"PORTAL-02: registro status {r.status_code}")

r = Client().post(
    "/registro/",
    {"tipo": "donante", "entidad": "Panadería Prueba Portal", "nombre": "Patricia Prueba",
     "correo": CORREO_D, "telefono": "5551234567", "rfc": RFC_D,
     "clave": CLAVE, "clave2": CLAVE, "nota": "Pan del día"},
)
if r.status_code == 200 and "Registro recibido" in texto(r):
    ok("PORTAL-03: el donante se registra y queda en revisión")
else:
    bad(f"PORTAL-03: registro donante status {r.status_code}")

cuenta = db.consultar(
    "SELECT id_cuenta, estado, id_donante, rfc_cifrado IS NOT NULL AS con_rfc "
    "FROM portal.cuentas WHERE correo = %s", [CORREO_D], todas=False)
if cuenta and cuenta["estado"] == "pendiente" and cuenta["id_donante"] is None and cuenta["con_rfc"]:
    ok("PORTAL-04: la cuenta nace pendiente, con RFC cifrado y sin tocar core.donantes")
else:
    bad(f"PORTAL-04: cuenta {cuenta}")

n = db.escalar("SELECT count(*) FROM core.donantes WHERE correo = %s", [CORREO_D])
if n == 0:
    ok("PORTAL-05: el donante no contamina el catálogo antes de la aprobación")
else:
    bad("PORTAL-05: el donante ya existe en core.donantes sin aprobar")

_, r = entra(CORREO_D, CLAVE)
if r.status_code == 200 and "en revisión" in texto(r):
    ok("PORTAL-06: una cuenta pendiente no puede entrar")
else:
    bad(f"PORTAL-06: login pendiente status {r.status_code}")

_, r = entra(CORREO_D, "clave-equivocada")
if r.status_code == 200 and "Credenciales incorrectas" in texto(r):
    ok("PORTAL-07: clave errónea con mensaje único")
else:
    bad("PORTAL-07: la clave errónea no dio el mensaje único")

admin, r = entra("admin@foodies.test", ADMIN_CLAVE)
if r.status_code == 302 and r["Location"] == "/":
    ok("PORTAL-08: administración sigue entrando al panel")
else:
    bad(f"PORTAL-08: login admin status {r.status_code}")

r = admin.get("/portal/cuentas/")
if r.status_code == 200 and CORREO_D in texto(r):
    ok("PORTAL-09: la bandeja de cuentas muestra la solicitud")
else:
    bad(f"PORTAL-09: bandeja status {r.status_code}")

r = admin.post("/portal/cuentas/", {"id_cuenta": cuenta["id_cuenta"], "accion": "aprobar"})
if r.status_code == 200 and "Cuenta aprobada" in texto(r):
    ok("PORTAL-10: administración aprueba la cuenta")
else:
    bad(f"PORTAL-10: aprobar status {r.status_code}")

fila = db.consultar(
    """SELECT c.estado, c.id_donante, d.id_donante AS donante_creado,
              encode(d.rfc_huella, 'hex') AS huella
         FROM portal.cuentas c JOIN core.donantes d ON d.id_donante = c.id_donante
        WHERE c.correo = %s""", [CORREO_D], todas=False)
if fila and fila["estado"] == "activo" and fila["donante_creado"]:
    ok("PORTAL-11: al aprobar se crea el donante y la cuenta queda activa")
else:
    bad(f"PORTAL-11: tras aprobar {fila}")

if fila and fila["huella"] == __import__("hashlib").sha256(RFC_D.encode()).hexdigest():
    ok("PORTAL-12: la huella del RFC coincide con SHA-256 (sin descifrar)")
else:
    bad("PORTAL-12: la huella del RFC no coincide")

don, r = entra(CORREO_D, CLAVE)
if r.status_code == 302 and r["Location"] == "/portal/donante/":
    ok("PORTAL-13: el donante entra a su portal")
else:
    bad(f"PORTAL-13: login donante status {r.status_code} -> {r.get('Location')}")

r = don.get("/portal/donante/")
if r.status_code == 200 and "Proponer un donativo" in texto(r):
    ok("PORTAL-14: el portal del donante carga con su formulario")
else:
    bad(f"PORTAL-14: portal donante status {r.status_code}")

alimento = db.consultar(
    """SELECT id_alimento, nombre FROM core.alimentos
        WHERE activo
          AND id_alimento NOT IN (SELECT id_alimento FROM core.detalle_solicitudes
                                   WHERE id_solicitud = 3)
        ORDER BY id_alimento DESC LIMIT 1""",
    todas=False)
r = don.post("/portal/donante/", {"id_alimento": alimento["id_alimento"], "cantidad": "24",
                                  "fecha_estimada": time.strftime("%Y-%m-%d"), "nota": "Caja"})
if r.status_code == 200 and "Donativo propuesto" in texto(r):
    ok("PORTAL-15: el donante propone un donativo")
else:
    bad(f"PORTAL-15: proponer status {r.status_code}")

r = don.get("/portal/donante/")
if "En revisión" in texto(r) or "En revisi" in texto(r):
    ok("PORTAL-16: la propuesta aparece en su historial como pendiente")
else:
    bad("PORTAL-16: la propuesta no aparece en el historial")

if don.get("/inventario/").status_code == 403:
    ok("PORTAL-17: el donante no tiene acceso al inventario")
else:
    bad("PORTAL-17: el donante entró al inventario")
if don.get("/portal/organizacion/").status_code == 403:
    ok("PORTAL-18: el donante no puede abrir el portal de organizaciones")
else:
    bad("PORTAL-18: el donante abrió el portal de organizaciones")
if don.get("/portal/cuentas/").status_code == 403:
    ok("PORTAL-19: el donante no puede aprobar cuentas")
else:
    bad("PORTAL-19: el donante vio la bandeja de cuentas")

r = admin.get("/portal/donativos/")
if r.status_code == 200 and "Panadería Prueba Portal" in texto(r):
    ok("PORTAL-20: la bandeja de donativos muestra la propuesta")
else:
    bad(f"PORTAL-20: bandeja donativos status {r.status_code}")

intencion = db.consultar(
    "SELECT id_intencion FROM portal.intenciones WHERE id_cuenta = %s AND estado = 'Pendiente'",
    [cuenta["id_cuenta"]], todas=False)
stock_antes = db.escalar("SELECT coalesce(sum(existencia), 0) FROM core.lotes")
r = admin.post("/portal/donativos/",
               {"id_intencion": intencion["id_intencion"], "cantidad": "24",
                "caducidad": "2027-12-31"})
if r.status_code == 200 and "recibido" in texto(r):
    ok("PORTAL-21: el banco recibe el donativo y crea el lote")
else:
    bad(f"PORTAL-21: recibir status {r.status_code}")

stock_despues = db.escalar("SELECT coalesce(sum(existencia), 0) FROM core.lotes")
if stock_despues == stock_antes + 24:
    ok("PORTAL-22: la existencia sube exactamente lo recibido (+24)")
else:
    bad(f"PORTAL-22: stock {stock_antes} -> {stock_despues}")

r = don.get("/portal/donante/")
if "Recibido" in texto(r):
    ok("PORTAL-23: el donante ve su donativo como recibido")
else:
    bad("PORTAL-23: el donante no ve la recepción")

r = Client().post(
    "/registro/",
    {"tipo": "organizacion", "entidad": f"Comedor Prueba {SUF}", "nombre": "Marta Prueba",
     "correo": CORREO_O, "telefono": "5559876543", "zona": "Zona Norte",
     "beneficiarios": "80", "clave": CLAVE, "clave2": CLAVE, "nota": "Despensas"},
)
if r.status_code == 200 and "Registro recibido" in texto(r):
    ok("PORTAL-24: la organización se registra")
else:
    bad(f"PORTAL-24: registro organización status {r.status_code}")

cuenta_o = db.consultar("SELECT id_cuenta FROM portal.cuentas WHERE correo = %s",
                        [CORREO_O], todas=False)
r = admin.post("/portal/cuentas/", {"id_cuenta": cuenta_o["id_cuenta"], "accion": "aprobar"})
if r.status_code == 200 and "organizacion" in texto(r):
    ok("PORTAL-25: administración aprueba la organización")
else:
    bad(f"PORTAL-25: aprobar organización status {r.status_code}")

org, r = entra(CORREO_O, CLAVE)
if r.status_code == 302 and r["Location"] == "/portal/organizacion/":
    ok("PORTAL-26: la organización entra a su portal")
else:
    bad(f"PORTAL-26: login organización status {r.status_code}")

r = org.post("/portal/organizacion/",
             {"id_alimento": [str(alimento["id_alimento"])], "cantidad": ["12"]})
if r.status_code == 200 and "folio" in texto(r).lower():
    ok("PORTAL-27: la organización registra una solicitud con folio")
else:
    bad(f"PORTAL-27: solicitud status {r.status_code}")

n = db.escalar(
    """SELECT count(*) FROM core.solicitudes s
         JOIN portal.cuentas c ON c.id_organizacion = s.id_organizacion
        WHERE c.correo = %s""", [CORREO_O])
if n == 1:
    ok("PORTAL-28: la solicitud quedó ligada a su organización")
else:
    bad(f"PORTAL-28: solicitudes ligadas = {n}")

otra = db.escalar("SELECT id_organizacion FROM core.organizaciones WHERE id_organizacion <> "
                  "(SELECT id_organizacion FROM portal.cuentas WHERE correo = %s) LIMIT 1",
                  [CORREO_O])
n_otra_antes = db.escalar("SELECT count(*) FROM core.solicitudes WHERE id_organizacion = %s", [otra])
org.post("/portal/organizacion/",
         {"id_alimento": [str(alimento["id_alimento"])], "cantidad": ["5"],
          "id_organizacion": str(otra)})
n_otra = db.escalar("SELECT count(*) FROM core.solicitudes WHERE id_organizacion = %s", [otra])
if n_otra == n_otra_antes:
    ok("PORTAL-29: el formulario no puede crear solicitudes para otra organización")
else:
    bad(f"PORTAL-29: se creó una solicitud ajena ({n_otra_antes} -> {n_otra})")

try:
    db.ejecutar("SET ROLE foodies_ext")
    try:
        db.escalar("SELECT count(*) FROM core.donantes")
        bad("PORTAL-30: foodies_ext pudo leer core.donantes")
    except DatabaseError:
        ok("PORTAL-30: foodies_ext no tiene acceso a core.donantes")
    try:
        db.escalar("SELECT hash_password FROM portal.cuentas LIMIT 1")
        bad("PORTAL-31: foodies_ext pudo leer hash_password")
    except DatabaseError:
        ok("PORTAL-31: foodies_ext no puede leer los hashes del portal")
    if db.escalar("SELECT count(*) FROM portal.v_alimentos") > 0:
        ok("PORTAL-32: foodies_ext sí ve el catálogo de alimentos activos")
    else:
        bad("PORTAL-32: foodies_ext no ve el catálogo")
finally:
    db.ejecutar("RESET ROLE")

db.ejecutar(
    """DELETE FROM core.detalle_solicitudes
        WHERE id_solicitud IN (SELECT s.id_solicitud FROM core.solicitudes s
                                JOIN portal.cuentas c ON c.id_organizacion = s.id_organizacion
                               WHERE c.correo LIKE '%%@portal.test')"""
)
db.ejecutar(
    """DELETE FROM core.solicitudes
        WHERE id_organizacion IN (SELECT id_organizacion FROM portal.cuentas
                                   WHERE correo LIKE '%%@portal.test')"""
)
db.ejecutar("DELETE FROM portal.intenciones WHERE id_cuenta IN "
            "(SELECT id_cuenta FROM portal.cuentas WHERE correo LIKE '%%@portal.test')")
db.ejecutar("DELETE FROM portal.cuentas WHERE correo LIKE '%%@portal.test'")

print()
if FALLOS:
    print(f"{FALLOS} comprobación(es) del portal fallaron.")
    sys.exit(1)
print("PORTAL VERDE: todas las comprobaciones pasaron.")
