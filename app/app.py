#!/usr/bin/env python3
"""Minimalna aplikacja webowa warstwy web.

/        - zapisuje odwiedziny w PostgreSQL i pokazuje ich liczbę
/health  - sprawdza połączenie z bazą (200 = działa, 503 = baza niedostępna)

Aplikacja słucha tylko na 127.0.0.1:8000. Z internetu dostępna jest wyłącznie
przez Nginx (reverse proxy z TLS). Dane logowania do bazy pochodzą ze zmiennych
środowiskowych ustawianych przez systemd (plik /etc/webapp/webapp.env).
"""
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg2

DB = {
    "host": os.environ["DB_HOST"],
    "dbname": os.environ["DB_NAME"],
    "user": os.environ["DB_USER"],
    "password": os.environ["DB_PASSWORD"],
    "connect_timeout": 3,
}


def zapytanie(sql, z_wynikiem=False):
    """Wykonuje zapytanie w osobnym połączeniu i zawsze je zamyka."""
    polaczenie = psycopg2.connect(**DB)
    try:
        with polaczenie, polaczenie.cursor() as kursor:
            kursor.execute(sql)
            return kursor.fetchone() if z_wynikiem else None
    finally:
        polaczenie.close()


def strona(liczba):
    return (
        "<!DOCTYPE html><html lang='pl'><head><meta charset='utf-8'>"
        "<title>Praca dyplomowa</title></head><body style='font-family:sans-serif'>"
        "<h1>Aplikacja działa</h1>"
        "<p>Infrastruktura utworzona przez Terraform, skonfigurowana przez Ansible "
        "i wdrożona przez GitHub Actions.</p>"
        f"<p>Liczba odwiedzin zapisanych w bazie PostgreSQL: <b>{liczba}</b></p>"
        "</body></html>"
    )


class Obsluga(BaseHTTPRequestHandler):
    def odpowiedz(self, kod, typ, tresc):
        dane = tresc.encode("utf-8")
        self.send_response(kod)
        self.send_header("Content-Type", typ)
        self.send_header("Content-Length", str(len(dane)))
        self.end_headers()
        self.wfile.write(dane)

    def do_GET(self):
        if self.path == "/health":
            try:
                zapytanie("SELECT 1", z_wynikiem=True)
                self.odpowiedz(200, "application/json",
                               json.dumps({"status": "ok", "database": "ok"}))
            except Exception:
                self.odpowiedz(503, "application/json",
                               json.dumps({"status": "error", "database": "unavailable"}))
        elif self.path == "/":
            try:
                zapytanie(
                    "CREATE TABLE IF NOT EXISTS odwiedziny ("
                    "id serial PRIMARY KEY, czas timestamptz NOT NULL DEFAULT now());"
                    "INSERT INTO odwiedziny DEFAULT VALUES;"
                )
                (liczba,) = zapytanie("SELECT count(*) FROM odwiedziny", z_wynikiem=True)
                self.odpowiedz(200, "text/html; charset=utf-8", strona(liczba))
            except Exception:
                self.odpowiedz(503, "text/plain; charset=utf-8", "Baza danych niedostępna")
        else:
            self.odpowiedz(404, "text/plain; charset=utf-8", "Nie znaleziono")


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8000), Obsluga).serve_forever()
