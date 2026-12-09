from django.urls import path

from . import views

urlpatterns = [
    path("", views.panel, name="panel"),
    path("login/", views.login_view, name="login"),
    path("registro/", views.registro, name="registro"),
    path("logout/", views.logout_view, name="logout"),
    path("portal/donante/", views.portal_donante, name="portal_donante"),
    path("portal/organizacion/", views.portal_organizacion, name="portal_organizacion"),
    path("portal/cuentas/", views.portal_cuentas, name="portal_cuentas"),
    path("portal/donativos/", views.portal_donativos, name="portal_donativos"),
    path("inventario/", views.inventario, name="inventario"),
    path("catalogo/<str:tipo>/", views.catalogo, name="catalogo"),
    path("lotes/nuevo/", views.recepcion, name="recepcion"),
    path("solicitudes/", views.solicitudes, name="solicitudes"),
    path("solicitudes/nueva/", views.solicitud_nueva, name="solicitud_nueva"),
    path("solicitudes/<int:id_solicitud>/", views.solicitud_detalle, name="solicitud_detalle"),
    path("solicitudes/<int:id_solicitud>/surtir/", views.surtir, name="surtir"),
    path("salidas/<int:id_salida>/origen/", views.trazabilidad, name="trazabilidad"),
    path("reportes/", views.reportes, name="reportes"),
    path("auditoria/", views.auditoria, name="auditoria"),
    path("mapa/", views.mapa, name="mapa"),
]
