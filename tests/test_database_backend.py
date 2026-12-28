import importlib
import os
import sqlite3
import unittest
from unittest.mock import patch


class DatabaseBackendTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls._environment = {}
        for name in ("DATABASE_URL", "VERCEL", "ADMIN_USERNAME", "ADMIN_PASSWORD"):
            cls._environment[name] = os.environ.pop(name, None)

        original_connect = sqlite3.connect

        def isolated_connect(database, *args, **kwargs):
            if str(database).endswith("vape_guard.db"):
                database = ":memory:"
            return original_connect(database, *args, **kwargs)

        sqlite3.connect = isolated_connect
        try:
            cls.app_module = importlib.import_module("app")
        finally:
            sqlite3.connect = original_connect
        cls.connection = original_connect(":memory:")
        cls.connection.row_factory = sqlite3.Row
        cls.connection.executescript(
            """
            CREATE TABLE admin_users (
                id INTEGER PRIMARY KEY,
                username TEXT UNIQUE NOT NULL,
                password TEXT NOT NULL
            );
            CREATE TABLE products (
                id INTEGER PRIMARY KEY,
                serial TEXT UNIQUE NOT NULL,
                name TEXT NOT NULL,
                batch TEXT NOT NULL,
                manufacturer TEXT NOT NULL,
                created_at TEXT DEFAULT CURRENT_TIMESTAMP
            );
            """
        )
        cls.connection.execute(
            "INSERT INTO admin_users (username, password) VALUES (?, ?)",
            ("admin", cls.app_module.generate_password_hash("admin123")),
        )
        for product in cls.app_module.INITIAL_PRODUCTS:
            cls.connection.execute(
                "INSERT INTO products (serial, name, batch, manufacturer) "
                "VALUES (?, ?, ?, ?)",
                (
                    product["serial"],
                    product["name"],
                    product["batch"],
                    product["manufacturer"],
                ),
            )
        cls.connection.commit()

    @classmethod
    def tearDownClass(cls):
        cls.connection.close()
        for name, value in cls._environment.items():
            if value is None:
                os.environ.pop(name, None)
            else:
                os.environ[name] = value

    def test_sqlite_login_and_product_query(self):
        with (
            patch.object(self.app_module, "DATABASE_URL", None),
            patch.object(
                self.app_module,
                "get_db",
                return_value=self.connection,
            ),
            self.app_module.app.test_client() as client,
        ):
            response = client.post(
                "/login",
                data={"username": "admin", "password": "admin123"},
            )

            self.assertEqual(response.status_code, 302)
            self.assertEqual(response.headers["Location"], "/admin")
            products_response = client.get("/api/products")
            self.assertEqual(products_response.status_code, 200)
            self.assertEqual(len(products_response.get_json()["products"]), 3)

    def test_postgres_queries_use_cursors_and_psycopg_placeholders(self):
        class FakeCursor:
            def execute(self, query, parameters):
                self.query = query
                self.parameters = parameters

        class FakeConnection:
            def __init__(self):
                self.cursor_instance = FakeCursor()
                self.cursor_factory = None

            def cursor(self, *, cursor_factory):
                self.cursor_factory = cursor_factory
                return self.cursor_instance

        connection = FakeConnection()
        cursor_type = object()
        with (
            patch.object(self.app_module, "DATABASE_URL", "postgresql://test"),
            patch.object(self.app_module, "RealDictCursor", cursor_type),
            patch.object(self.app_module, "get_db", return_value=connection),
        ):
            cursor = self.app_module.execute_db(
                "SELECT * FROM products WHERE serial = ? AND name = ?",
                ("SERIAL-1", "Product"),
            )

        self.assertIs(cursor, connection.cursor_instance)
        self.assertIs(connection.cursor_factory, cursor_type)
        self.assertEqual(
            cursor.query,
            "SELECT * FROM products WHERE serial = %s AND name = %s",
        )
        self.assertEqual(cursor.parameters, ("SERIAL-1", "Product"))


if __name__ == "__main__":
    unittest.main()
