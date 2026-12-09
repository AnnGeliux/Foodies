from contextlib import contextmanager

from django.db import connection

ROLES_BD = {
    "adm": "foodies_adm",
    "alm": "foodies_alm",
    "rep": "foodies_rep",

    "don": "foodies_ext",
    "org": "foodies_ext",
}

@contextmanager
def rol_bd(rol):
    nombre = ROLES_BD.get(rol)
    if nombre is None:
        raise ValueError(f"Rol desconocido: {rol!r}")

    with connection.cursor() as cursor:
        cursor.execute(f"SET ROLE {nombre}")
    try:
        yield nombre
    finally:
        with connection.cursor() as cursor:
            cursor.execute("RESET ROLE")

def consultar(sql, params=None, todas=True):
    with connection.cursor() as cursor:
        cursor.execute(sql, params or [])
        columnas = [c[0] for c in cursor.description] if cursor.description else []
        if not todas:
            fila = cursor.fetchone()
            return dict(zip(columnas, fila)) if fila else None
        return [dict(zip(columnas, fila)) for fila in cursor.fetchall()]

def escalar(sql, params=None):
    with connection.cursor() as cursor:
        cursor.execute(sql, params or [])
        fila = cursor.fetchone()
        return fila[0] if fila else None

def ejecutar(sql, params=None):
    with connection.cursor() as cursor:
        cursor.execute(sql, params or [])
        if cursor.description:
            return cursor.fetchall()
        return None

def llamar_funcion(sql, params=None):
    with connection.cursor() as cursor:
        cursor.execute(sql, params or [])
        return cursor.fetchone()
