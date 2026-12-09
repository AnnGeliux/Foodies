# Foodies

Trazabilidad para un banco de alimentos: donaciones, inventario por lote, solicitudes de
organizaciones y surtido FEFO con trazabilidad hasta el donante.

- Base de datos: PostgreSQL 17.
- Aplicación: Django 5.2 + psycopg 3. Todo el dominio vive en SQL; los modelos no se usan.
- Esquema: `core` (operación) y `portal` (donantes y organizaciones).

## Arranque local

```bash
cp .env.example .env
docker compose up -d
bash tests/run.sh
python -m venv .venv
.venv/Scripts/activate
pip install -r requirements.txt
python app/manage.py sembrar_usuarios
python app/manage.py runserver 8000
```

Aplicación en <http://127.0.0.1:8000/>. Adminer en <http://localhost:8081>.
`bash tests/run.sh` borra y recrea el esquema `core`.

Cuentas locales:

| Correo | Contraseña | Rol |
|---|---|---|
| `admin@foodies.test` | `foodies-adm-2026` | administración |
| `almacen@foodies.test` | `foodies-alm-2026` | almacén |
| `reportes@foodies.test` | `foodies-rep-2026` | solo lectura |

Las cuentas externas se registran en `/registro/` y quedan pendientes hasta que administración
las aprueba en Portal → Cuentas por aprobar.

## Base de datos

Los scripts están en `sql/` y se cargan en orden con `sql/00-instalar.sql`:

| Archivo | Contenido |
|---|---|
| `01-esquema.sql` | esquema, tipos, dominios, tablas, índices, auditoría y fragmentación |
| `02-programacion.sql` | procedimientos `usp_`, funciones y triggers |
| `03-consultas.sql` | vistas y reportes |
| `04-seguridad.sql` | roles, usuarios de aplicación y cifrado |
| `05-portal.sql` | portal de donantes y organizaciones |
| `06-datos.sql` | datos de prueba |
| `demos/` | ejemplos ejecutables de cada operación |

```bash
psql "postgresql://foodies:CLAVE@localhost:5433/foodies" -f sql/00-instalar.sql
```

`01-esquema.sql` empieza con `DROP SCHEMA core CASCADE`: reinicia el entorno local.

## Pruebas

```bash
bash tests/run.sh          # esquema desde cero, suites SQL, seguridad, concurrencia y errores
bash tests/entrega.sh      # carga limpia, idempotencia y convenciones
bash tests/benchmark.sh    # planes de ejecución de los índices FEFO
.venv/Scripts/python.exe app/verificar_app.py
.venv/Scripts/python.exe app/verificar_portal.py
```

## Despliegue

El contenedor arranca con `docker/entrypoint.sh`: espera la base, carga `sql/00-instalar.sql` solo
si el esquema `core` no existe, otorga los roles al usuario de conexión, siembra las cuentas y
lanza gunicorn. `render.yaml` describe la base y el servicio web.
