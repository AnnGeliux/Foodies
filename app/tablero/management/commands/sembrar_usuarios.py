import os

from django.contrib.auth.hashers import make_password
from django.core.management.base import BaseCommand
from django.db import transaction

from tablero import db

CUENTAS = [

    ("admin@foodies.test", "Ana Administradora", "adm", None,
     "FOODIES_ADMIN_PASSWORD", "foodies-adm-2026"),
    ("almacen@foodies.test", "Luis Almacén", "alm", None,
     "FOODIES_ALMACEN_PASSWORD", "foodies-alm-2026"),
    ("reportes@foodies.test", "Rita Reportes", "rep", None,
     "FOODIES_REPORTES_PASSWORD", "foodies-rep-2026"),
]

class Command(BaseCommand):
    help = "Siembra las cuentas de práctica con contraseña hasheada."

    def handle(self, *args, **opciones):
        with transaction.atomic():
            for correo, nombre, rol, id_org, variable, clave_local in CUENTAS:
                clave = os.getenv(variable) or clave_local
                db.ejecutar(
                    """INSERT INTO core.usuarios_app
                           (correo, nombre, hash_password, rol, id_organizacion)
                       VALUES (%s, %s, %s, %s, %s)
                       ON CONFLICT (correo) DO UPDATE
                          SET nombre = EXCLUDED.nombre,
                              hash_password = EXCLUDED.hash_password,
                              rol = EXCLUDED.rol,
                              id_organizacion = EXCLUDED.id_organizacion,
                              activo = true""",
                    [correo, nombre, make_password(clave), rol, id_org],
                )
                self.stdout.write(f"  {correo} ({rol})")
        self.stdout.write(self.style.SUCCESS("Cuentas listas."))
