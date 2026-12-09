SECCIONES = {
    "panel": "panel",
    "inventario": "inventario",
    "recepcion": "recepcion",
    "solicitudes": "solicitudes",
    "solicitud_detalle": "solicitudes",
    "surtir": "solicitudes",
    "solicitud_nueva": "nueva",
    "trazabilidad": "inventario",
    "reportes": "reportes",
    "mapa": "mapa",
    "auditoria": "auditoria",
    "portal_cuentas": "portal_cuentas",
    "portal_donativos": "portal_donativos",
    "portal_donante": "portal_donante",
    "portal_organizacion": "portal_organizacion",
}

def usuario_actual(request):
    datos = {"usuario": request.session.get("usuario"), "seccion": ""}
    coincidencia = getattr(request, "resolver_match", None)
    if coincidencia:
        nombre = coincidencia.url_name
        datos["seccion"] = SECCIONES.get(nombre, "")
        if nombre == "catalogo":
            datos["seccion"] = coincidencia.kwargs.get("tipo", "")
    return datos
