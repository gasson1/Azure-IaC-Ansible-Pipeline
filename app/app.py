#!/usr/bin/env python3
"""Minimalna aplikacja webowa warstwy web.

/        - zapisuje odwiedziny w PostgreSQL i pokazuje ich liczbę
/health  - sprawdza połączenie z bazą (200 = działa, 503 = baza niedostępna)

Aplikacja słucha tylko na 127.0.0.1:8000. Z internetu dostępna jest wyłącznie
przez Nginx (reverse proxy z TLS). Dane logowania do bazy pochodzą ze zmiennych
środowiskowych ustawianych przez systemd (plik /etc/webapp/webapp.env).

Połączenia z bazą są brane z puli (ThreadedConnectionPool) i używane ponownie,
zamiast otwierać nowe połączenie TCP + uwierzytelnianie przy każdym zapytaniu.
Tabelę "odwiedziny" tworzy Ansible, więc aplikacja wykonuje tylko INSERT i SELECT.
"""
import json
import os
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg2
from psycopg2 import pool

DB = {
    "host": os.environ["DB_HOST"],
    "dbname": os.environ["DB_NAME"],
    "user": os.environ["DB_USER"],
    "password": os.environ["DB_PASSWORD"],
    "connect_timeout": 3,
}

_pula = None
_blokada = threading.Lock()


def pula():
    """Tworzy pulę przy pierwszym użyciu - baza nie musi działać w chwili startu aplikacji."""
    global _pula
    with _blokada:
        if _pula is None:
            _pula = pool.ThreadedConnectionPool(minconn=1, maxconn=5, **DB)
        return _pula


def zapytanie(sql):
    """Jedno połączenie z puli na całe zapytanie; zwraca wynik ostatniej instrukcji."""
    p = pula()
    polaczenie = p.getconn()
    zepsute = False
    try:
        with polaczenie, polaczenie.cursor() as kursor:   # transakcja: commit albo rollback
            kursor.execute(sql)
            return kursor.fetchone()
    except psycopg2.OperationalError:
        zepsute = True        # np. restart bazy - takiego połączenia nie oddajemy do puli
        raise
    finally:
        p.putconn(polaczenie, close=zepsute)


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
                zapytanie("SELECT 1")
                self.odpowiedz(200, "application/json",
                               json.dumps({"status": "ok", "database": "ok"}))
            except Exception:
                self.odpowiedz(503, "application/json",
                               json.dumps({"status": "error", "database": "unavailable"}))
        elif self.path == "/":
            try:
                # jedno połączenie i jedna transakcja: zapis odwiedzin + odczyt licznika
                (liczba,) = zapytanie(
                    "INSERT INTO odwiedziny DEFAULT VALUES; SELECT count(*) FROM odwiedziny;"
                )
                self.odpowiedz(200, "text/html; charset=utf-8", strona(liczba))
            except Exception:
                self.odpowiedz(503, "text/plain; charset=utf-8", "Baza danych niedostępna")
        else:
            self.odpowiedz(404, "text/plain; charset=utf-8", "Nie znaleziono")


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8000), Obsluga).serve_forever()
