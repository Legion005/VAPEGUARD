import json
import math
import os
import sqlite3
from pathlib import Path

from flask import Flask, g, jsonify, redirect, render_template, request, session, url_for
from werkzeug.security import check_password_hash, generate_password_hash

try:
    import psycopg2
    from psycopg2.extras import RealDictCursor
except ImportError:  # pragma: no cover
    psycopg2 = None
    RealDictCursor = None

DATABASE_INTEGRITY_ERRORS = (sqlite3.IntegrityError,)
if psycopg2 is not None:
    DATABASE_INTEGRITY_ERRORS += (psycopg2.IntegrityError,)

BASE_DIR = Path(__file__).resolve().parent
IS_VERCEL = bool(os.environ.get("VERCEL"))
DB_PATH = Path("/tmp/vape_guard.db") if IS_VERCEL else BASE_DIR / "vape_guard.db"
DATABASE_URL = os.environ.get("DATABASE_URL")


def ensure_db_directory():
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)


def is_valid_face_descriptor(descriptor):
    return (
        isinstance(descriptor, list)
        and len(descriptor) == FACE_DESCRIPTOR_SIZE
        and all(
            not isinstance(value, bool)
            and isinstance(value, (int, float))
            and math.isfinite(value)
            for value in descriptor
        )
    )


app = Flask(
    __name__,
    template_folder=str(BASE_DIR / "templates"),
    static_folder=str(BASE_DIR / "static"),
)
app.config["SECRET_KEY"] = os.environ.get("SECRET_KEY", "vape-guard-demo-secret-key")

ADMIN_USERNAME = os.environ.get("ADMIN_USERNAME", "admin")
ADMIN_PASSWORD = os.environ.get("ADMIN_PASSWORD", "admin123")
FACE_MATCH_THRESHOLD = 0.48
FACE_DESCRIPTOR_SIZE = 128

INITIAL_PRODUCTS = [
    {
        "serial": "VAPE-2024-ALPHA",
        "name": "Nova Pod X",
        "batch": "B-1048",
        "manufacturer": "VaporPrime Labs",
    },
    {
        "serial": "VAPE-2024-BETA",
        "name": "Aero Mint 20",
        "batch": "M-1487",
        "manufacturer": "AeroLeaf",
    },
    {
        "serial": "VAPE-2024-GAMMA",
        "name": "CloudWave Plus",
        "batch": "C-1182",
        "manufacturer": "CloudWave",
    },
]


def get_db():
    db = getattr(g, "_database", None)
    if db is None:
        if DATABASE_URL:
            if psycopg2 is None:
                raise RuntimeError("psycopg2 is required when DATABASE_URL is set.")
            db = psycopg2.connect(DATABASE_URL)
        else:
            ensure_db_directory()
            db = sqlite3.connect(str(DB_PATH))
            db.row_factory = sqlite3.Row
        g._database = db
    return db


def execute_db(query, parameters=()):
    db = get_db()
    if DATABASE_URL:
        cursor = db.cursor(cursor_factory=RealDictCursor)
        cursor.execute(query.replace("?", "%s"), parameters)
        return cursor
    return db.execute(query, parameters)


@app.teardown_appcontext
def close_db(exception):
    db = g.pop("_database", None)
    if db is not None:
        db.close()


def init_db():
    if DATABASE_URL:
        if psycopg2 is None:
            raise RuntimeError("psycopg2 is required when DATABASE_URL is set.")
        conn = psycopg2.connect(DATABASE_URL)
        with conn.cursor() as cur:
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS products (
                    id SERIAL PRIMARY KEY,
                    serial TEXT UNIQUE NOT NULL,
                    name TEXT NOT NULL,
                    batch TEXT NOT NULL,
                    manufacturer TEXT NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                )
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS verification_logs (
                    id SERIAL PRIMARY KEY,
                    product_serial TEXT,
                    age INTEGER,
                    status TEXT NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                )
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS attendance_logs (
                    id SERIAL PRIMARY KEY,
                    employee_id TEXT NOT NULL,
                    employee_name TEXT NOT NULL,
                    action TEXT NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                )
                """
            )
            cur.execute(
                "CREATE INDEX IF NOT EXISTS idx_attendance_employee_time ON attendance_logs (employee_id, created_at)"
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS employees (
                    id SERIAL PRIMARY KEY,
                    employee_id TEXT UNIQUE NOT NULL,
                    employee_name TEXT NOT NULL,
                    face_descriptor TEXT NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                )
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS admin_users (
                    id SERIAL PRIMARY KEY,
                    username TEXT UNIQUE NOT NULL,
                    password TEXT NOT NULL
                )
                """
            )
            cur.execute(
                "INSERT INTO admin_users (username, password) VALUES (%s, %s) ON CONFLICT (username) DO NOTHING",
                (ADMIN_USERNAME, generate_password_hash(ADMIN_PASSWORD)),
            )
            for product in INITIAL_PRODUCTS:
                cur.execute(
                    "INSERT INTO products (serial, name, batch, manufacturer) VALUES (%s, %s, %s, %s) ON CONFLICT (serial) DO NOTHING",
                    (product["serial"], product["name"], product["batch"], product["manufacturer"]),
                )
        conn.commit()
        conn.close()
        return

    ensure_db_directory()
    with sqlite3.connect(str(DB_PATH)) as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS products (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                serial TEXT UNIQUE NOT NULL,
                name TEXT NOT NULL,
                batch TEXT NOT NULL,
                manufacturer TEXT NOT NULL,
                created_at TEXT DEFAULT CURRENT_TIMESTAMP
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS verification_logs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                product_serial TEXT,
                age INTEGER,
                status TEXT NOT NULL,
                created_at TEXT DEFAULT CURRENT_TIMESTAMP
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS attendance_logs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                employee_id TEXT NOT NULL,
                employee_name TEXT NOT NULL,
                action TEXT NOT NULL,
                created_at TEXT DEFAULT CURRENT_TIMESTAMP
            )
            """
        )
        conn.execute(
            "CREATE INDEX IF NOT EXISTS idx_attendance_employee_time ON attendance_logs (employee_id, created_at)"
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS employees (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                employee_id TEXT UNIQUE NOT NULL,
                employee_name TEXT NOT NULL,
                face_descriptor TEXT NOT NULL,
                created_at TEXT DEFAULT CURRENT_TIMESTAMP
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS admin_users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                username TEXT UNIQUE NOT NULL,
                password TEXT NOT NULL
            )
            """
        )

        conn.execute(
            "INSERT OR IGNORE INTO admin_users (username, password) VALUES (?, ?)",
            (ADMIN_USERNAME, generate_password_hash(ADMIN_PASSWORD)),
        )

        for product in INITIAL_PRODUCTS:
            conn.execute(
                "INSERT OR IGNORE INTO products (serial, name, batch, manufacturer) VALUES (?, ?, ?, ?)",
                (
                    product["serial"],
                    product["name"],
                    product["batch"],
                    product["manufacturer"],
                ),
            )
        conn.commit()


init_db()


@app.route("/")
def index():
    return render_template("index.html")


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username = (request.form.get("username") or "").strip()
        password = request.form.get("password") or ""

        user = execute_db(
            "SELECT username, password FROM admin_users WHERE username = ?",
            (username,),
        ).fetchone()

        if user and check_password_hash(user["password"], password):
            session["admin_logged_in"] = True
            session["admin_username"] = username
            return redirect(url_for("admin_dashboard"))

        return render_template("login.html", error="Username atau password salah.")

    return render_template("login.html")


@app.route("/logout")
def logout():
    session.pop("admin_logged_in", None)
    session.pop("admin_username", None)
    return redirect(url_for("login"))


@app.route("/admin")
def admin_dashboard():
    if not session.get("admin_logged_in"):
        return redirect(url_for("login"))
    return render_template("admin.html", username=session.get("admin_username", "admin"))


@app.route("/api/products")
def get_products():
    rows = execute_db(
        "SELECT serial, name, batch, manufacturer, created_at FROM products ORDER BY id DESC"
    ).fetchall()
    return jsonify({"products": [dict(row) for row in rows]})


@app.route("/api/admin/products", methods=["POST"])
def add_product():
    if not session.get("admin_logged_in"):
        return jsonify({"success": False, "message": "Anda harus login sebagai admin."}), 401

    payload = request.get_json(silent=True) or {}
    serial = (payload.get("serial") or "").strip().upper()
    name = (payload.get("name") or "").strip()
    batch = (payload.get("batch") or "").strip()
    manufacturer = (payload.get("manufacturer") or "").strip()

    if not all([serial, name, batch, manufacturer]):
        return jsonify({"success": False, "message": "Semua field produk harus diisi."}), 400

    try:
        execute_db(
            "INSERT INTO products (serial, name, batch, manufacturer) VALUES (?, ?, ?, ?)",
            (serial, name, batch, manufacturer),
        )
        get_db().commit()
    except DATABASE_INTEGRITY_ERRORS:
        return jsonify({"success": False, "message": "Serial produk sudah terdaftar."}), 409

    return jsonify({"success": True, "message": "Produk baru berhasil ditambahkan."})


@app.route("/api/admin/logs")
def get_logs():
    if not session.get("admin_logged_in"):
        return jsonify({"success": False, "message": "Anda harus login sebagai admin."}), 401

    rows = execute_db(
        "SELECT employee_id, employee_name, action, created_at FROM attendance_logs ORDER BY id DESC LIMIT 50"
    ).fetchall()
    return jsonify({"logs": [dict(row) for row in rows]})


@app.route("/api/admin/employees", methods=["GET", "POST"])
def manage_employees():
    if not session.get("admin_logged_in"):
        return jsonify({"success": False, "message": "Anda harus login sebagai admin."}), 401

    if request.method == "GET":
        rows = execute_db(
            "SELECT employee_id, employee_name FROM employees ORDER BY employee_name"
        ).fetchall()
        return jsonify({"employees": [dict(row) for row in rows]})

    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return jsonify({"success": False, "message": "Data karyawan tidak valid."}), 400

    employee_id = payload.get("employee_id")
    employee_name = payload.get("employee_name")
    descriptor = payload.get("face_descriptor")

    if not isinstance(employee_id, str) or not isinstance(employee_name, str):
        return jsonify({"success": False, "message": "ID dan nama karyawan harus berupa teks."}), 400
    employee_id = employee_id.strip()
    employee_name = employee_name.strip()

    if not employee_id or len(employee_id) > 30:
        return jsonify({"success": False, "message": "ID karyawan wajib diisi (maksimal 30 karakter)."}), 400
    if not employee_name or len(employee_name) > 80:
        return jsonify({"success": False, "message": "Nama karyawan wajib diisi (maksimal 80 karakter)."}), 400
    if not is_valid_face_descriptor(descriptor):
        return jsonify({"success": False, "message": "Data template wajah tidak valid. Ambil wajah ulang dengan kamera."}), 400

    try:
        execute_db(
            "INSERT INTO employees (employee_id, employee_name, face_descriptor) VALUES (?, ?, ?)",
            (employee_id, employee_name, json.dumps(descriptor)),
        )
        get_db().commit()
    except DATABASE_INTEGRITY_ERRORS:
        return jsonify({"success": False, "message": "ID karyawan sudah terdaftar."}), 409

    return jsonify({"success": True, "message": f"Wajah {employee_name} berhasil didaftarkan."})


@app.route("/api/attendance", methods=["POST"])
def record_attendance():
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return jsonify({"success": False, "message": "Data absensi tidak valid."}), 400

    action = payload.get("action")
    descriptor = payload.get("face_descriptor")

    if action not in ("auto", "check_in", "check_out"):
        return jsonify({"success": False, "message": "Jenis absensi tidak valid."}), 400
    if not is_valid_face_descriptor(descriptor):
        return jsonify({"success": False, "message": "Wajah belum terbaca dengan jelas. Posisikan wajah di depan kamera."}), 400

    employees = execute_db(
        "SELECT employee_id, employee_name, face_descriptor FROM employees"
    ).fetchall()
    match = None
    best_distance = float("inf")
    for employee in employees:
        saved_descriptor = json.loads(employee["face_descriptor"])
        distance = math.sqrt(
            sum((current - saved) ** 2 for current, saved in zip(descriptor, saved_descriptor))
        )
        if distance < best_distance:
            best_distance = distance
            match = employee

    if match is None or best_distance > FACE_MATCH_THRESHOLD:
        return jsonify({"success": False, "message": "Wajah tidak dikenali. Daftarkan karyawan terlebih dahulu."}), 404

    employee_id = match["employee_id"]

    if DATABASE_URL:
        latest = execute_db(
            """
            SELECT action FROM attendance_logs
            WHERE employee_id = ? AND created_at::date = CURRENT_DATE
            ORDER BY id DESC LIMIT 1
            """,
            (employee_id,),
        ).fetchone()
    else:
        latest = execute_db(
            """
            SELECT action FROM attendance_logs
            WHERE employee_id = ? AND date(created_at, 'localtime') = date('now', 'localtime')
            ORDER BY id DESC LIMIT 1
            """,
            (employee_id,),
        ).fetchone()
    latest_action = latest["action"] if latest else None

    if action == "auto":
        if latest_action == "check_out":
            return jsonify({"success": False, "message": "Absensi pulang hari ini sudah tercatat."}), 409
        action = "check_out" if latest_action == "check_in" else "check_in"

    if action == "check_in" and latest_action == "check_in":
        return jsonify({"success": False, "message": "Absensi masuk hari ini sudah tercatat."}), 409
    if action == "check_out" and latest_action != "check_in":
        return jsonify({"success": False, "message": "Catat absensi masuk sebelum absensi pulang."}), 409

    execute_db(
        "INSERT INTO attendance_logs (employee_id, employee_name, action) VALUES (?, ?, ?)",
        (employee_id, match["employee_name"], action),
    )
    get_db().commit()
    message = "Absensi masuk berhasil dicatat." if action == "check_in" else "Absensi pulang berhasil dicatat."
    return jsonify(
        {
            "success": True,
            "message": message,
            "action": action,
            "employee": {"employee_id": employee_id, "employee_name": match["employee_name"]},
        }
    )


@app.route("/api/verify-product", methods=["POST"])
def verify_product():
    payload = request.get_json(silent=True) or {}
    serial = (payload.get("serial") or "").strip().upper()

    if not serial:
        return jsonify({"valid": False, "message": "Nomor seri wajib diisi."}), 400

    product = execute_db(
        "SELECT serial, name, batch, manufacturer FROM products WHERE serial = ?",
        (serial,),
    ).fetchone()

    if product is None:
        return jsonify(
            {
                "valid": False,
                "message": "Seri produk tidak terdaftar atau kemungkinan palsu.",
            }
        )

    return jsonify(
        {
            "valid": True,
            "message": "Produk terdaftar resmi dan aman untuk dipasarkan.",
            "product": {
                "name": product["name"],
                "batch": product["batch"],
                "manufacturer": product["manufacturer"],
                "serial": product["serial"],
            },
        }
    )


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=True)
