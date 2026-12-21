import html
import os
import sqlite3
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

SAFE = os.getenv("APP_SAFE_MODE", "0") == "1"


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        q = parse_qs(url.query).get("q", [""])[0]
        status = 200
        if url.path == "/":
            body = (
                "<h1>pfSense + WAF Lab</h1>"
                "<p>Dummy data only. Safe mode: " + str(SAFE) + "</p>"
                '<form action="/search">Product: '
                '<input name="q"><button>Search</button></form>'
                '<form action="/xss">Message: '
                '<input name="q"><button>Show</button></form>'
            )
        elif url.path == "/xss":
            value = html.escape(q) if SAFE else q
            body = "<h1>Message</h1><div>" + value + "</div>"
        elif url.path == "/search":
            db = sqlite3.connect(":memory:")
            try:
                db.execute("CREATE TABLE products (id INTEGER, name TEXT)")
                db.executemany(
                    "INSERT INTO products VALUES (?, ?)",
                    [(1, "Keyboard"), (2, "Monitor"), (3, "Mouse")],
                )
                if SAFE:
                    rows = db.execute(
                        "SELECT id, name FROM products WHERE name LIKE ?",
                        ("%" + q + "%",),
                    ).fetchall()
                else:
                    sql = (
                        "SELECT id, name FROM products WHERE name LIKE '%"
                        + q + "%'"
                    )
                    rows = db.execute(sql).fetchall()
                body = "<h1>Products</h1><p>Rows: " + str(len(rows)) + "</p>"
                body += "<ul>" + "".join(
                    "<li>" + str(i) + ": " + html.escape(name) + "</li>"
                    for i, name in rows
                ) + "</ul>"
            except sqlite3.Error:
                status, body = 400, "<h1>Invalid search</h1>"
            finally:
                db.close()
        else:
            status, body = 404, "<h1>Not found</h1>"
        data = ("<!doctype html><meta charset='utf-8'>" + body).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
