#!/usr/bin/env bash
# ------------------------------------------------------------------
# Automatyczne testy funkcjonalne i bezpieczeństwa wdrożonego środowiska.
# Uruchamiane przez pipeline po konfiguracji serwerów (Ansible).
# Wynik trafia do podsumowania przebiegu w GitHub Actions ($GITHUB_STEP_SUMMARY).
# ------------------------------------------------------------------
set -u

WEB=$(terraform output -raw web_public_ip)
DB=$(terraform output -raw db_private_ip)
ADMIN=$(terraform output -raw admin_username)
SSH_OPTS="-o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -o BatchMode=yes"
SUMMARY=${GITHUB_STEP_SUMMARY:-/dev/stdout}

PASSED=0
FAILED=0
ROWS=""

# wynik <nr> <test> <oczekiwane> <otrzymane> <0=zaliczony, inne=niezaliczony>
wynik() {
  local status
  if [ "$5" -eq 0 ]; then status="✅"; PASSED=$((PASSED + 1)); else status="❌"; FAILED=$((FAILED + 1)); fi
  echo "[$1] $2: $4 -> $status"
  ROWS="${ROWS}| $1 | $2 | $3 | $4 | $status |"$'\n'
}

# 1. Serwer WWW odpowiada
KOD=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "http://$WEB")
SERWER=$(curl -sI --max-time 10 "http://$WEB" | grep -i '^server:' | cut -d' ' -f2 | tr -d '\r')
[ "$KOD" = "200" ]; wynik 1 "Serwer WWW działa" "HTTP 200" "HTTP $KOD ($SERWER)" $?

# 2. Idempotentność: ponowne uruchomienie Ansible niczego nie zmienia
RECAP=$(ansible-playbook -i inventory.ini playbook.yml 2>&1 | grep -E '^vm-(web|db) +:')
BEZ_ZMIAN=$(echo "$RECAP" | grep -c 'changed=0')
[ "$BEZ_ZMIAN" -eq 2 ]; wynik 2 "Idempotentność Ansible" "changed=0 na obu serwerach" "changed=0 na $BEZ_ZMIAN z 2 serwerów" $?

# 3. Serwer web łączy się z bazą danych
WERSJA=$(ssh $SSH_OPTS "$ADMIN@$WEB" "PGPASSWORD='$DB_PASSWORD' psql -h $DB -U appuser -d appdb -tAc 'SELECT version()'" 2>/dev/null | cut -d' ' -f1-2)
[[ "$WERSJA" == PostgreSQL* ]]; wynik 3 "Połączenie web → baza (5432)" "odpowiedź PostgreSQL" "${WERSJA:-brak odpowiedzi}" $?

# 4. Jump host: dostęp do bazy tylko przez serwer web
HOST=$(ssh $SSH_OPTS -J "$ADMIN@$WEB" "$ADMIN@$DB" hostname 2>/dev/null)
[ "$HOST" = "vm-db" ]; wynik 4 "Jump host (SSH przez vm-web)" "vm-db" "${HOST:-brak połączenia}" $?

# 5. Baza niedostępna z zewnątrz pod adresem prywatnym
if nc -z -w 5 "$DB" 5432 >/dev/null 2>&1; then
  wynik 5 "Baza z internetu (adres prywatny)" "brak połączenia" "połączono!" 1
else
  wynik 5 "Baza z internetu (adres prywatny)" "brak połączenia" "brak połączenia" 0
fi

# 6. Port bazy zamknięty na publicznym adresie serwera web
if nc -z -w 5 "$WEB" 5432 >/dev/null 2>&1; then
  wynik 6 "Port 5432 na publicznym IP" "brak połączenia (NSG)" "połączono!" 1
else
  wynik 6 "Port 5432 na publicznym IP" "brak połączenia (NSG)" "brak połączenia" 0
fi

# 7. Logowanie hasłem wyłączone (tylko klucz SSH)
if ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -o BatchMode=yes \
       -o PubkeyAuthentication=no -o PreferredAuthentications=password "$ADMIN@$WEB" true >/dev/null 2>&1; then
  wynik 7 "Logowanie hasłem wyłączone" "odmowa dostępu" "zalogowano!" 1
else
  wynik 7 "Logowanie hasłem wyłączone" "odmowa dostępu" "odmowa dostępu" 0
fi

{
  echo "## Wyniki testów"
  echo
  echo "Serwer web: \`http://$WEB\` · baza danych: \`$DB\` (adres prywatny)"
  echo
  echo "| # | Test | Oczekiwany wynik | Otrzymany wynik | Status |"
  echo "|---|---|---|---|---|"
  printf '%s' "$ROWS"
  echo
  echo "**Zaliczone: $PASSED / $((PASSED + FAILED))**"
} >> "$SUMMARY"

[ "$FAILED" -eq 0 ]
