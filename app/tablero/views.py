import re
from datetime import date
from functools import wraps

from django.conf import settings
from django.contrib.auth.hashers import check_password, make_password
from django.db import DatabaseError, transaction
from django.shortcuts import redirect, render
from django.views.decorators.http import require_http_methods

from . import db

ZONAS = ["Zona Sur", "Zona Norte", "Zona Oriente", "Zona Poniente"]
RFC_RE = re.compile(r"^[A-ZÑ&]{3,4}[0-9]{6}[A-Z0-9]{3}$")
CORREO_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")

def _inicio(rol):
    return {"don": "portal_donante", "org": "portal_organizacion"}.get(rol, "panel")

def _usuario(request):
    return request.session.get("usuario")

def requiere(*roles):

    def decorador(vista):
        @wraps(vista)
        def envuelta(request, *args, **kwargs):
            usuario = _usuario(request)
            if usuario is None:
                return redirect("login")
            if roles and usuario["rol"] not in roles:
                return render(request, "tablero/403.html", status=403)
            db.ejecutar("SELECT set_config('foodies.usuario_app', %s, false)", [usuario["correo"]])

            cuenta = str(usuario["id_usuario"]) if usuario["rol"] in ("don", "org") else ""
            db.ejecutar("SELECT set_config('foodies.cuenta', %s, false)", [cuenta])
            return vista(request, *args, **kwargs)

        return envuelta

    return decorador

def _error_legible(exc):
    texto = str(exc).strip()
    return texto.splitlines()[0] if texto else "Error de base de datos"

def _sqlstate(exc):
    visto = set()
    while exc is not None and id(exc) not in visto:
        visto.add(id(exc))
        codigo = getattr(exc, "sqlstate", None) or getattr(
            getattr(exc, "diag", None), "sqlstate", None
        )
        if codigo:
            return str(codigo)
        exc = exc.__cause__ or exc.__context__
    return ""

def _registrar_error(procedimiento, exc):
    codigo = _sqlstate(exc)
    destino = (
        "SELECT portal.fn_registrar_error(%s, %s, %s)"
        if procedimiento.startswith("portal.")
        else "SELECT core.registrar_error(%s, %s, %s)"
    )
    try:
        db.ejecutar(destino, [procedimiento, str(codigo), _error_legible(exc)])
    except DatabaseError:
        pass

@require_http_methods(["GET", "POST"])
def login_view(request):
    if _usuario(request):
        return redirect(_inicio(_usuario(request)["rol"]))

    error = None
    aviso = request.GET.get("registrado") and (
        "Tu cuenta quedó en revisión. El banco la aprueba y te avisa por correo."
    )
    if request.method == "POST":
        correo = (request.POST.get("correo") or "").strip()
        clave = request.POST.get("clave") or ""
        fila = db.consultar(
            """SELECT id_usuario, correo, nombre, hash_password, rol, id_organizacion
                 FROM core.usuarios_app
                WHERE correo = %s AND activo""",
            [correo],
            todas=False,
        )

        if fila and check_password(clave, fila["hash_password"]):
            request.session["usuario"] = {
                "id_usuario": fila["id_usuario"],
                "correo": str(fila["correo"]),
                "nombre": fila["nombre"],
                "rol": fila["rol"],
                "id_organizacion": fila["id_organizacion"],
            }
            return redirect(_inicio(fila["rol"]))

        cuenta = db.consultar(
            """SELECT id_cuenta, correo, nombre, entidad_nombre, hash_password,
                      tipo, estado, motivo_rechazo, id_donante, id_organizacion
                 FROM portal.cuentas
                WHERE correo = %s""",
            [correo],
            todas=False,
        )
        if cuenta and check_password(clave, cuenta["hash_password"]):
            if cuenta["estado"] == "pendiente":
                error = "Tu registro está en revisión. El banco todavía no lo aprueba."
            elif cuenta["estado"] == "rechazado":
                detalle = (cuenta["motivo_rechazo"] or "").strip()
                error = "Tu registro fue rechazado." + (f" Motivo: {detalle}" if detalle else "")
            else:
                rol = "don" if cuenta["tipo"] == "donante" else "org"
                request.session["usuario"] = {
                    "id_usuario": cuenta["id_cuenta"],
                    "correo": str(cuenta["correo"]),
                    "nombre": cuenta["nombre"],
                    "entidad": cuenta["entidad_nombre"],
                    "rol": rol,
                    "id_donante": cuenta["id_donante"],
                    "id_organizacion": cuenta["id_organizacion"],
                }
                return redirect(_inicio(rol))
        else:
            error = error or "Credenciales incorrectas."

    return render(request, "tablero/login.html", {"error": error, "aviso": aviso})

@require_http_methods(["GET", "POST"])
def registro(request):
    if _usuario(request):
        return redirect(_inicio(_usuario(request)["rol"]))

    tipo = request.POST.get("tipo") or request.GET.get("tipo") or "donante"
    if tipo not in ("donante", "organizacion"):
        tipo = "donante"
    error = None
    hecho = False

    if request.method == "POST":
        contacto = (request.POST.get("nombre") or "").strip()
        entidad = (request.POST.get("entidad") or "").strip()
        correo = (request.POST.get("correo") or "").strip()
        telefono = (request.POST.get("telefono") or "").strip()
        clave = request.POST.get("clave") or ""
        clave2 = request.POST.get("clave2") or ""
        nota = (request.POST.get("nota") or "").strip()
        rfc = (request.POST.get("rfc") or "").strip().upper()
        zona = request.POST.get("zona") or ""
        beneficiarios = request.POST.get("beneficiarios") or "0"

        if not contacto or not entidad:
            error = "Faltan el nombre de contacto o el de la entidad."
        elif not CORREO_RE.match(correo):
            error = "El correo no tiene un formato válido."
        elif len(clave) < 8:
            error = "La contraseña debe tener al menos 8 caracteres."
        elif clave != clave2:
            error = "Las dos contraseñas no coinciden."
        elif tipo == "donante" and not RFC_RE.match(rfc):
            error = "El RFC no tiene la forma esperada (12 o 13 caracteres)."
        elif tipo == "organizacion" and zona not in ZONAS:
            error = "Elige una zona."
        elif tipo == "organizacion" and not str(beneficiarios).isdigit():
            error = "Los beneficiarios deben ser un número entero."

        if error is None:
            if db.escalar("SELECT 1 FROM portal.cuentas WHERE correo = %s", [correo]) or db.escalar(
                "SELECT 1 FROM core.usuarios_app WHERE correo = %s", [correo]
            ):
                error = "Ese correo ya está registrado."
            elif tipo == "donante" and db.escalar(
                "SELECT 1 FROM core.donantes WHERE rfc_huella = digest(%s, 'sha256')", [rfc]
            ):
                error = "Ese RFC ya está dado de alta como donante. Escríbenos para vincularte."
            elif tipo == "donante" and db.escalar(
                "SELECT 1 FROM core.donantes WHERE correo = %s", [correo]
            ):
                error = "Ese correo ya pertenece a un donante registrado."

        if error is None:
            hash_clave = make_password(clave)
            try:
                if tipo == "donante":
                    db.ejecutar(
                        """INSERT INTO portal.cuentas
                               (correo, nombre, hash_password, tipo, telefono, entidad_nombre,
                                rfc_cifrado, rfc_huella, nota)
                           VALUES (%s, %s, %s, 'donante', %s, %s,
                                   pgp_sym_encrypt(%s, %s, 'cipher-algo=aes256'), digest(%s, 'sha256'), %s)""",
                        [correo, contacto, hash_clave, telefono or None, entidad,
                         rfc, settings.FOODIES_CRYPTO_KEY, rfc, nota or None],
                    )
                else:
                    db.ejecutar(
                        """INSERT INTO portal.cuentas
                               (correo, nombre, hash_password, tipo, telefono, entidad_nombre,
                                zona, beneficiarios, nota)
                           VALUES (%s, %s, %s, 'organizacion', %s, %s, %s, %s, %s)""",
                        [correo, contacto, hash_clave, telefono or None, entidad,
                         zona, int(beneficiarios), nota or None],
                    )
                hecho = True
            except DatabaseError as exc:
                error = _error_legible(exc)

    return render(
        request,
        "tablero/registro.html",
        {"tipo": tipo, "error": error, "hecho": hecho, "zonas": ZONAS},
    )

def logout_view(request):
    request.session.flush()
    return redirect("login")

@requiere("don")
def portal_donante(request):
    usuario = _usuario(request)
    aviso = error = None
    with db.rol_bd(usuario["rol"]):
        if request.method == "POST":
            try:
                db.escalar(
                    "SELECT portal.fn_crear_intencion(%s, %s, %s, %s, %s)",
                    [
                        usuario["id_usuario"],
                        request.POST.get("id_alimento"),
                        request.POST.get("cantidad"),
                        request.POST.get("fecha_estimada") or date.today(),
                        request.POST.get("nota"),
                    ],
                )
                aviso = "Donativo propuesto. El almacén lo recibe y entonces aparece como entregado."
            except DatabaseError as exc:
                error = _error_legible(exc)

        cuenta = db.consultar("SELECT * FROM portal.v_mi_cuenta", todas=False)
        alimentos = db.consultar("SELECT id_alimento, nombre, unidad FROM portal.v_alimentos")
        filas = db.consultar(
            """SELECT id_intencion, alimento, unidad, cantidad, fecha_estimada,
                      nota, estado, id_lote, creado_en
                 FROM portal.v_mis_intenciones
                ORDER BY id_intencion DESC"""
        )
        resumen = db.consultar(
            """SELECT count(*) FILTER (WHERE estado = 'Pendiente') AS pendientes,
                      count(*) FILTER (WHERE estado = 'Recibida') AS recibidas,
                      count(*) FILTER (WHERE estado = 'Rechazada') AS rechazadas
                 FROM portal.v_mis_intenciones""",
            todas=False,
        )

    return render(
        request,
        "tablero/portal_donante.html",
        {"cuenta": cuenta, "alimentos": alimentos, "filas": filas,
         "resumen": resumen, "aviso": aviso, "error": error, "hoy": date.today()},
    )

@requiere("org")
def portal_organizacion(request):
    usuario = _usuario(request)
    aviso = error = None
    with db.rol_bd(usuario["rol"]):
        if request.method == "POST":
            try:
                ids = [int(x) for x in request.POST.getlist("id_alimento") if x]
                cantidades = [int(x or 0) for x in request.POST.getlist("cantidad")]
            except ValueError:
                ids, cantidades = [], []
                error = "Cantidad inválida: usa números enteros."
            if not ids and not error:
                error = "Agrega al menos un alimento a la solicitud."
            if not error:
                try:
                    with transaction.atomic():
                        fila = db.llamar_funcion(
                            """SELECT id_solicitud, folio
                                 FROM portal.fn_registrar_solicitud(%s::integer[],
                                                                    %s::integer[])""",
                            [ids, cantidades],
                        )
                    aviso = f"Solicitud registrada con folio {fila[1]}."
                except DatabaseError as exc:
                    error = _error_legible(exc)
                    _registrar_error("portal.fn_registrar_solicitud", exc)

        cuenta = db.consultar("SELECT * FROM portal.v_mi_cuenta", todas=False)
        alimentos = db.consultar("SELECT id_alimento, nombre, unidad FROM portal.v_alimentos")
        solicitudes = db.consultar("SELECT * FROM portal.v_mis_solicitudes")
        detalle = db.consultar(
            """SELECT id_solicitud, alimento, cantidad_solicitada, surtido
                 FROM portal.v_mi_detalle ORDER BY id_solicitud DESC, id_detalle"""
        )
        salidas = db.consultar(
            """SELECT id_solicitud, folio, alimento, cantidad, fecha, donante
                 FROM portal.v_mis_salidas ORDER BY id_salida DESC LIMIT 25"""
        )
        resumen = db.consultar(
            """SELECT count(*) AS total,
                      count(*) FILTER (WHERE estado = 'Pendiente') AS pendientes,
                      count(*) FILTER (WHERE estado = 'Confirmada') AS confirmadas
                 FROM portal.v_mis_solicitudes""",
            todas=False,
        )

    return render(
        request,
        "tablero/portal_organizacion.html",
        {"cuenta": cuenta, "alimentos": alimentos, "solicitudes": solicitudes,
         "detalle": detalle, "salidas": salidas, "resumen": resumen,
         "aviso": aviso, "error": error, "hoy": date.today()},
    )

@requiere("adm")
def portal_cuentas(request):
    usuario = _usuario(request)
    aviso = error = None
    with db.rol_bd(usuario["rol"]):
        if request.method == "POST":
            id_cuenta = request.POST.get("id_cuenta")
            try:
                with transaction.atomic():
                    if request.POST.get("accion") == "aprobar":
                        fila = db.consultar(
                            "SELECT tipo, id_entidad FROM portal.fn_aprobar_cuenta(%s)",
                            [id_cuenta],
                            todas=False,
                        )
                        aviso = (
                            f"Cuenta aprobada: {fila['tipo']} #{fila['id_entidad']} "
                            "dado de alta en el catálogo."
                        )
                    else:
                        db.ejecutar(
                            "SELECT portal.fn_rechazar_cuenta(%s, %s)",
                            [id_cuenta, request.POST.get("motivo")],
                        )
                        aviso = "Cuenta rechazada. Se notificará el motivo."
            except DatabaseError as exc:
                error = _error_legible(exc)

        filas = db.consultar(
            """SELECT id_cuenta, correo, nombre, tipo, estado, entidad_nombre,
                      zona, beneficiarios, telefono, nota, motivo_rechazo, creado_en
                 FROM portal.v_cuentas
                 WHERE estado = 'pendiente'
                 ORDER BY creado_en DESC"""
        )
    return render(
        request,
        "tablero/portal_cuentas.html",
        {"filas": filas, "aviso": aviso, "error": error},
    )

@requiere("adm", "alm")
def portal_donativos(request):
    usuario = _usuario(request)
    aviso = error = None
    with db.rol_bd(usuario["rol"]):
        if request.method == "POST":
            intencion = db.consultar(
                """SELECT id_intencion, id_alimento, id_donante, cantidad, alimento
                     FROM portal.v_intenciones
                    WHERE id_intencion = %s AND estado = 'Pendiente'""",
                [request.POST.get("id_intencion")],
                todas=False,
            )
            if intencion is None:
                error = "Esa intención ya no está pendiente."
            else:
                cantidad = request.POST.get("cantidad") or intencion["cantidad"]
                try:
                    with transaction.atomic():
                        fila = db.llamar_funcion(
                            "SELECT core.usp_recibir_lote(%s, %s, %s, %s, %s)",
                            [
                                intencion["id_alimento"],
                                intencion["id_donante"],
                                date.today(),
                                (request.POST.get("caducidad") or "").strip() or None,
                                cantidad,
                            ],
                        )
                        db.ejecutar(
                            "SELECT portal.fn_confirmar_intencion(%s, %s)",
                            [intencion["id_intencion"], fila[0]],
                        )
                    aviso = f"Lote {fila[0]} recibido y donativo confirmado."
                except DatabaseError as exc:
                    error = _error_legible(exc)
                    _registrar_error("usp_recibir_lote", exc)

        filas = db.consultar(
            """SELECT id_intencion, donante, donante_entidad, correo, alimento,
                      unidad, cantidad, fecha_estimada, nota, creado_en
                 FROM portal.v_intenciones
                WHERE estado = 'Pendiente'
                ORDER BY fecha_estimada, id_intencion"""
        )
    return render(
        request,
        "tablero/portal_donativos.html",
        {"filas": filas, "aviso": aviso, "error": error, "hoy": date.today()},
    )

@requiere()
def panel(request):
    usuario = _usuario(request)
    if usuario["rol"] in ("don", "org"):
        return redirect(_inicio(usuario["rol"]))
    with db.rol_bd(usuario["rol"]):
        if usuario["rol"] == "adm":
            datos = db.consultar(
                """SELECT (SELECT count(*) FROM core.lotes) AS lotes,
                          (SELECT count(*) FROM core.solicitudes
                            WHERE estado = 'Pendiente') AS pendientes,
                          (SELECT count(*) FROM core.salidas_lote) AS salidas,
                          (SELECT count(*) FROM core.bitacora_errores) AS errores""",
                todas=False,
            )
        elif usuario["rol"] == "alm":
            datos = db.consultar(
                """SELECT (SELECT count(*) FROM core.lotes WHERE existencia > 0) AS lotes,
                          (SELECT count(*) FROM core.solicitudes
                            WHERE estado = 'Pendiente') AS pendientes,
                          (SELECT count(*) FROM core.salidas_lote) AS salidas""",
                todas=False,
            )
        else:
            datos = db.consultar(
                "SELECT (SELECT count(*) FROM core.rpt_zona_mes) AS zonas", todas=False
            )
        accesos = _accesos(usuario["rol"])
        pendientes = db.consultar(
            """SELECT id_solicitud, folio, fecha_confirmacion
                 FROM core.solicitudes
                WHERE estado = 'Pendiente'
                ORDER BY id_solicitud"""
        ) if usuario["rol"] in ("adm", "alm") else []

    return render(
        request,
        "tablero/panel.html",
        {"datos": datos, "accesos": accesos, "pendientes": pendientes},
    )

def _accesos(rol):
    todos = [
        ("inventario", "Inventario y vigencia", "adm alm rep"),
        ("recepcion", "Recibir lote", "adm alm"),
        ("solicitud_nueva", "Registrar solicitud", "adm alm"),
        ("solicitudes", "Solicitudes", "adm alm"),
        ("reportes", "Reportes por zona y mes", "adm rep"),
    ]
    return [(u, t) for u, t, r in todos if rol in r.split()]

@requiere("adm", "alm", "rep")
def inventario(request):
    usuario = _usuario(request)
    with db.rol_bd(usuario["rol"]):
        filas = db.consultar(
            """SELECT id_lote, alimento, caducidad, existencia, dias_para_caducar, vigencia
                 FROM core.v_lotes_vigencia
                ORDER BY caducidad, id_lote"""
        )
    resumen = {}
    for f in filas:
        resumen[f["vigencia"]] = resumen.get(f["vigencia"], 0) + 1
    return render(request, "tablero/inventario.html", {"filas": filas, "resumen": resumen})

@requiere("adm", "alm")
def recepcion(request):
    usuario = _usuario(request)
    aviso = error = None
    with db.rol_bd(usuario["rol"]):
        if request.method == "POST":
            try:
                fila = db.llamar_funcion(
                    "SELECT core.usp_recibir_lote(%s, %s, %s, %s, %s)",
                    [
                        request.POST.get("id_alimento"),
                        request.POST.get("id_donante"),
                        request.POST.get("fecha_recepcion"),
                        request.POST.get("caducidad"),
                        request.POST.get("existencia"),
                    ],
                )
                aviso = f"Lote {fila[0]} recibido."
            except DatabaseError as exc:
                error = _error_legible(exc)
                _registrar_error("usp_recibir_lote", exc)
        alimentos = db.consultar("SELECT id_alimento, nombre, unidad FROM core.alimentos WHERE activo ORDER BY nombre")
        donantes = db.consultar("SELECT id_donante, nombre FROM core.v_donantes_operativos WHERE activo ORDER BY nombre")

    return render(
        request,
        "tablero/recepcion.html",
        {"alimentos": alimentos, "donantes": donantes, "aviso": aviso, "error": error, "hoy": date.today()},
    )

@requiere("adm", "alm")
def solicitud_nueva(request):
    usuario = _usuario(request)
    aviso = error = None
    with db.rol_bd(usuario["rol"]):
        if request.method == "POST":
            id_org = usuario["id_organizacion"] or request.POST.get("id_organizacion")
            try:
                ids = [int(x) for x in request.POST.getlist("id_alimento") if x]
                cantidades = [int(x or 0) for x in request.POST.getlist("cantidad")]
            except ValueError:
                ids, cantidades = [], []
                error = "Cantidad inválida: usa números enteros."
            if not ids and not error:
                error = "Agrega al menos un renglón a la solicitud."
            if error is None:
                try:
                    fila = db.llamar_funcion(
                        """SELECT id_solicitud, folio
                             FROM core.usp_registrar_solicitud(%s, %s::integer[],
                                                              %s::integer[], %s)""",
                        [id_org, ids, cantidades, id_org],
                    )
                    aviso = f"Solicitud registrada con folio {fila[1]}."
                except DatabaseError as exc:
                    error = _error_legible(exc)
                    _registrar_error("usp_registrar_solicitud", exc)
        alimentos = db.consultar("SELECT id_alimento, nombre, unidad FROM core.alimentos WHERE activo ORDER BY nombre")
        organizaciones = db.consultar(
            "SELECT id_organizacion, nombre FROM core.organizaciones WHERE activa ORDER BY nombre"
        )

    return render(
        request,
        "tablero/solicitud_nueva.html",
        {"alimentos": alimentos, "organizaciones": organizaciones, "aviso": aviso, "error": error},
    )

@requiere("adm", "alm")
def solicitudes(request):
    usuario = _usuario(request)
    with db.rol_bd(usuario["rol"]):
        filas = db.consultar(
            """SELECT s.id_solicitud, s.folio, o.nombre AS organizacion, s.estado,
                      s.fecha_captura::date AS fecha_captura, s.fecha_confirmacion
                 FROM core.solicitudes s
                 JOIN core.organizaciones o ON o.id_organizacion = s.id_organizacion
                ORDER BY s.id_solicitud DESC"""
        )
    return render(request, "tablero/solicitudes.html", {"filas": filas})

@requiere("adm", "alm")
def solicitud_detalle(request, id_solicitud):
    usuario = _usuario(request)
    with db.rol_bd(usuario["rol"]):
        cabecera = db.consultar(
            """SELECT s.id_solicitud, s.folio, s.estado, s.id_organizacion,
                      o.nombre AS organizacion, s.fecha_confirmacion
                 FROM core.solicitudes s
                 JOIN core.organizaciones o ON o.id_organizacion = s.id_organizacion
                WHERE s.id_solicitud = %s""",
            [id_solicitud],
            todas=False,
        )

        if cabecera is None:
            return render(request, "tablero/404.html", status=404)
        ambito = usuario["id_organizacion"]
        if ambito and cabecera["id_organizacion"] != ambito:
            return render(request, "tablero/403.html", status=403)

        detalle = db.consultar(
            """SELECT d.id_detalle, a.nombre AS alimento, d.cantidad_solicitada,
                      COALESCE((SELECT sum(sl.cantidad) FROM core.salidas_lote sl
                                 WHERE sl.id_detalle = d.id_detalle), 0) AS surtido
                 FROM core.detalle_solicitudes d
                 JOIN core.alimentos a ON a.id_alimento = d.id_alimento
                WHERE d.id_solicitud = %s
                ORDER BY d.id_detalle""",
            [id_solicitud],
        )
        salidas = db.consultar(
            """SELECT sl.id_salida, sl.cantidad, sl.fecha, l.id_lote, a.nombre AS alimento
                 FROM core.salidas_lote sl
                 JOIN core.detalle_solicitudes d ON d.id_detalle = sl.id_detalle
                 JOIN core.lotes l ON l.id_lote = sl.id_lote
                 JOIN core.alimentos a ON a.id_alimento = l.id_alimento
                WHERE d.id_solicitud = %s
                ORDER BY sl.id_salida""",
            [id_solicitud],
        )

    return render(
        request,
        "tablero/solicitud_detalle.html",
        {"cabecera": cabecera, "detalle": detalle, "salidas": salidas},
    )

@requiere("adm", "alm")
@require_http_methods(["POST"])
def surtir(request, id_solicitud):
    usuario = _usuario(request)
    with db.rol_bd(usuario["rol"]):
        try:
            db.ejecutar("CALL core.usp_surtir_solicitud(%s, %s)", [id_solicitud, request.POST.get("fecha") or date.today()])
            try:
                db.ejecutar("SELECT core.usp_refrescar_rpt_zona_mes()")
            except DatabaseError as exc:
                _registrar_error("usp_refrescar_rpt_zona_mes", exc)
            return redirect("solicitud_detalle", id_solicitud=id_solicitud)
        except DatabaseError as exc:
            _registrar_error("usp_surtir_solicitud", exc)
            cabecera = db.consultar(
                """SELECT s.id_solicitud, s.folio, s.estado, s.id_organizacion,
                          o.nombre AS organizacion, s.fecha_confirmacion
                     FROM core.solicitudes s
                     JOIN core.organizaciones o ON o.id_organizacion = s.id_organizacion
                    WHERE s.id_solicitud = %s""",
                [id_solicitud],
                todas=False,
            )
            detalle = db.consultar(
                """SELECT d.id_detalle, a.nombre AS alimento, d.cantidad_solicitada,
                          COALESCE((SELECT sum(sl.cantidad) FROM core.salidas_lote sl
                                     WHERE sl.id_detalle = d.id_detalle), 0) AS surtido
                     FROM core.detalle_solicitudes d
                     JOIN core.alimentos a ON a.id_alimento = d.id_alimento
                    WHERE d.id_solicitud = %s ORDER BY d.id_detalle""",
                [id_solicitud],
            )
            return render(
                request,
                "tablero/solicitud_detalle.html",
                {"cabecera": cabecera, "detalle": detalle, "salidas": [], "error": _error_legible(exc)},
                status=409,
            )

@requiere("adm", "alm", "rep")
def trazabilidad(request, id_salida):
    usuario = _usuario(request)
    with db.rol_bd(usuario["rol"]):
        try:
            fila = db.consultar(
                "SELECT * FROM core.usp_consultar_origen_salida(%s)", [id_salida], todas=False
            )
        except DatabaseError as exc:
            _registrar_error("usp_consultar_origen_salida", exc)
            fila = None
    if fila is None:
        return render(request, "tablero/404.html", status=404)
    return render(request, "tablero/trazabilidad.html", {"fila": fila})

@requiere("adm", "rep")
def reportes(request):
    usuario = _usuario(request)
    with db.rol_bd(usuario["rol"]):
        pivot = db.consultar(
            """SELECT zona, enero, febrero, marzo, abril, mayo, junio, julio,
                      agosto, septiembre, octubre, noviembre, diciembre
                 FROM core.rpt_zona_mes ORDER BY zona"""
        )
        control = db.consultar("SELECT * FROM core.fn_control_zona_mes() ORDER BY zona")
        ranking = db.consultar(
            """SELECT organizacion, zona, solicitudes_confirmadas, posicion
                 FROM core.v_ranking_organizaciones
                ORDER BY posicion, organizacion"""
        )

    control_por_zona = {f["zona"]: f for f in (control or [])}
    pivot_por_zona = {f["zona"]: f for f in (pivot or [])}
    diferencias = [
        zona
        for zona in sorted(set(control_por_zona) | set(pivot_por_zona))
        if any(
            (pivot_por_zona.get(zona, {}).get(mes) or 0)
            != (control_por_zona.get(zona, {}).get(mes) or 0)
            for mes in MESES
        )
    ]
    return render(
        request,
        "tablero/reportes.html",
        {"pivot": pivot, "ranking": ranking, "diferencias": diferencias, "meses": MESES},
    )

CATALOGOS = {
    "alimentos": {
        "titulo": "Alimentos",
        "singular": "alimento",
        "columnas": ("ID", "NOMBRE", "UNIDAD", "ACTIVO"),
        "sql": """SELECT id_alimento AS id, nombre, unidad::text AS detalle, activo
                    FROM core.alimentos ORDER BY nombre""",
    },
    "donantes": {
        "titulo": "Donantes",
        "singular": "donante",
        "columnas": ("ID", "NOMBRE", "CORREO (RFC cifrado)", "ACTIVO"),
        "sql": """SELECT id_donante AS id, nombre, correo::text AS detalle, activo
                    FROM core.donantes ORDER BY nombre""",
    },
    "organizaciones": {
        "titulo": "Organizaciones",
        "singular": "organización",
        "columnas": ("ID", "NOMBRE", "ZONA", "BENEFICIARIOS", "DOCUMENTO", "ACTIVA"),
        "extra": True,
        "documento": True,
        "sql": """SELECT id_organizacion AS id, nombre, zona::text AS detalle,
                         beneficiarios_activos AS extra,
                         CASE WHEN documento_cifrado IS NULL THEN NULL
                              ELSE core.fn_organizacion_documento(id_organizacion, %s)
                         END AS documento,
                         activa AS activo
                    FROM core.organizaciones
                   ORDER BY beneficiarios_activos DESC, nombre""",
    },
}

@requiere("adm")
def catalogo(request, tipo="alimentos"):
    usuario = _usuario(request)
    if tipo not in CATALOGOS:
        return render(request, "tablero/404.html", status=404)
    ficha = CATALOGOS[tipo]
    aviso = error = None

    with db.rol_bd(usuario["rol"]):
        if request.method == "POST":
            try:
                if tipo == "donantes":
                    db.ejecutar(
                        """INSERT INTO core.donantes (nombre, correo, rfc_cifrado, rfc_huella)
                           VALUES (%s, %s, pgp_sym_encrypt(%s, %s, 'cipher-algo=aes256'), digest(%s, 'sha256'))""",
                        [
                            request.POST.get("nombre"),
                            request.POST.get("correo"),
                            request.POST.get("rfc"),
                            settings.FOODIES_CRYPTO_KEY,
                            request.POST.get("rfc"),
                        ],
                    )
                    aviso = "Donante agregado con su RFC cifrado (AES-256)."
                elif tipo == "organizaciones":
                    db.ejecutar(
                        """INSERT INTO core.organizaciones
                               (nombre, zona, beneficiarios_activos, documento_cifrado)
                           VALUES (%s, %s, %s,
                                   CASE WHEN %s = '' THEN NULL
                                        ELSE pgp_sym_encrypt(%s, %s, 'cipher-algo=aes256')
                                   END)""",
                        [
                            request.POST.get("nombre"),
                            request.POST.get("zona"),
                            request.POST.get("beneficiarios") or 0,
                            (request.POST.get("documento") or "").strip(),
                            (request.POST.get("documento") or "").strip(),
                            settings.FOODIES_CRYPTO_KEY,
                        ],
                    )
                    aviso = "Organización agregada con su documento cifrado (AES-256)."
                else:
                    db.ejecutar(
                        """INSERT INTO core.alimentos (nombre, unidad, categoria)
                           VALUES (%s, %s, %s)""",
                        [
                            request.POST.get("nombre"),
                            request.POST.get("unidad"),
                            request.POST.get("categoria") or None,
                        ],
                    )
                    aviso = "Alimento agregado."
            except DatabaseError as exc:
                error = _error_legible(exc)

        filas = db.consultar(
            ficha["sql"],
            [settings.FOODIES_CRYPTO_KEY] if ficha.get("documento") else None,
        )

    return render(
        request,
        "tablero/catalogo.html",
        {
            "tipo": tipo,
            "ficha": ficha,
            "filas": filas,
            "aviso": aviso,
            "error": error,
        },
    )

MAPA = [
    ("V00", "Mapa / RBAC", "/mapa/", "adm", "—", "Esta pantalla"),
    ("V01", "Login", "/login/", "todos", "core.usuarios_app + portal.cuentas", "Sesión + PBKDF2"),
    ("V02", "Alimentos", "/catalogo/alimentos/", "adm", "core.alimentos", "CRUD de catálogo"),
    ("V03", "Donantes (AES)", "/catalogo/donantes/", "adm", "core.donantes", "RFC cifrado con pgcrypto"),
    ("V04", "Organizaciones", "/catalogo/organizaciones/", "adm", "core.organizaciones", "Catálogo de beneficiarios"),
    ("V05", "Auditoría", "/auditoria/", "adm", "9 tablas espejo + bitácora", "Rastro de cada cambio"),
    ("V06", "Inventario", "/inventario/", "adm, alm, rep", "core.v_lotes_vigencia", "Clasificación CASE de vigencia"),
    ("V07", "Recepción", "/lotes/nuevo/", "adm, alm", "core.usp_recibir_lote", "Alta de lote"),
    ("V08", "Consola FEFO", "/solicitudes/<id>/surtir/", "adm, alm", "core.usp_surtir_solicitud", "Reparto por caducidad"),
    ("V09", "Trazabilidad", "/salidas/<id>/origen/", "adm, alm", "core.usp_consultar_origen_salida", "Salida → donante"),
    ("V10", "Nueva solicitud", "/solicitudes/nueva/", "adm, alm", "core.usp_registrar_solicitud", "Captura de pedido"),
    ("V11", "Historial", "/solicitudes/", "adm, alm", "core.v_solicitudes", "Solicitudes y estado"),
    ("V12", "Reportes", "/reportes/", "adm, rep", "core.rpt_zona_mes", "PIVOT y DENSE_RANK"),
    ("V13", "Registro público", "/registro/", "público", "portal.cuentas", "Alta en revisión"),
    ("V14", "Portal del donante", "/portal/donante/", "don", "portal.v_mis_intenciones", "Propuesta de donativo"),
    ("V15", "Portal organización", "/portal/organizacion/", "org", "portal.v_mis_solicitudes", "Solicitud y entregas propias"),
    ("V16", "Cuentas por aprobar", "/portal/cuentas/", "adm", "portal.fn_aprobar_cuenta", "Alta real en core"),
    ("V17", "Donativos por recibir", "/portal/donativos/", "adm, alm", "core.usp_recibir_lote", "Propuesta → lote"),
]

@requiere("adm")
def mapa(request):
    usuario = _usuario(request)
    return render(request, "tablero/mapa.html", {"filas": MAPA, "usuario": usuario})

@requiere("adm")
def auditoria(request):
    usuario = _usuario(request)
    with db.rol_bd(usuario["rol"]):
        conteos = db.consultar(
            """SELECT 'lotes_insertados' AS tabla, count(*) AS n FROM core.lotes_insertados
               UNION ALL SELECT 'lotes_actualizados', count(*) FROM core.lotes_actualizados
               UNION ALL SELECT 'lotes_eliminados', count(*) FROM core.lotes_eliminados
               UNION ALL SELECT 'solicitudes_insertados', count(*) FROM core.solicitudes_insertados
               UNION ALL SELECT 'solicitudes_actualizados', count(*) FROM core.solicitudes_actualizados
               UNION ALL SELECT 'solicitudes_eliminados', count(*) FROM core.solicitudes_eliminados
               UNION ALL SELECT 'salidas_insertados', count(*) FROM core.salidas_lote_insertados
               UNION ALL SELECT 'salidas_actualizados', count(*) FROM core.salidas_lote_actualizados
               UNION ALL SELECT 'salidas_eliminados', count(*) FROM core.salidas_lote_eliminados"""
        )
        lotes = db.consultar(
            """SELECT id_lote, existencia_anterior, existencia_actual,
                      fecha_actualizacion, usuario_app
                 FROM core.lotes_actualizados ORDER BY fecha_actualizacion DESC LIMIT 8"""
        )
        solicitudes = db.consultar(
            """SELECT folio, estado_anterior, estado_actual, fecha_actualizacion, usuario_app
                 FROM core.solicitudes_actualizados ORDER BY fecha_actualizacion DESC LIMIT 8"""
        )
        errores = db.consultar(
            """SELECT fecha_hora, procedimiento, numero_error, mensaje_error, usuario_app
                 FROM core.bitacora_errores ORDER BY fecha_hora DESC LIMIT 10"""
        )
    for fila in conteos:
        fila["tabla"] = fila["tabla"].replace("_", " ")

    return render(
        request,
        "tablero/auditoria.html",
        {
            "conteos": conteos,
            "lotes": lotes,
            "solicitudes": solicitudes,
            "errores": errores,
        },
    )

MESES = [
    "enero", "febrero", "marzo", "abril", "mayo", "junio",
    "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre",
]
