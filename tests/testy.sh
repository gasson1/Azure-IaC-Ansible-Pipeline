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
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -o BatchMode=yes)
SUMMARY=${GITHUB_STEP_SUMMARY:-/dev/stdout}

PASSED=0
FAILED=0
ROWS=""

# wynik <nr> <test> <oczekiwane> <otrzymane> <0 = zaliczony, inne = niezaliczony>
wynik() {
  local status
  if [ "$5" -eq 0 ]; then status="✅"; PASSED=$((PASSED + 1)); else status="❌"; FAILED=$((FAILED + 1)); fi
  echo "[$1] $2: $4 -> $status"
  ROWS="${ROWS}| $1 | $2 | $3 | $4 | $status |"$'\n'
}

# 1. HTTP przekierowuje na HTTPS
ODP=$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' --max-time 10 "http://$WEB/")
[[ "$ODP" == "301 https://"* ]]
wynik 1 "Przekierowanie HTTP → HTTPS" "301 na https://" "$ODP" $?

# 2. Aplikacja odpowiada przez HTTPS (certyfikat samopodpisany, stąd -k)
KOD=$(curl -sk -o /tmp/strona.html -w '%{http_code}' --max-time 10 "https://$WEB/")
grep -q "odwiedzin" /tmp/strona.html 2>/dev/null && [ "$KOD" = "200" ]
wynik 2 "Aplikacja przez HTTPS (reverse proxy)" "HTTP 200, strona aplikacji" "HTTP $KOD" $?

# 3. Endpoint /health: aplikacja łączy się z bazą danych
HEALTH=$(curl -sk --max-time 10 "https://$WEB/health")
[[ "$HEALTH" == *'"database": "ok"'* ]]
wynik 3 "Aplikacja → baza (/health)" "database: ok" "${HEALTH:-brak odpowiedzi}" $?

# 4. Idempotentność: ponowne uruchomienie Ansible niczego nie zmienia
RECAP=$(ansible-playbook -i inventory.ini playbook.yml 2>&1 | grep -E '^vm-(web|db) +:')
BEZ_ZMIAN=$(echo "$RECAP" | grep -c 'changed=0')
[ "$BEZ_ZMIAN" -eq 2 ]
wynik 4 "Idempotentność Ansible" "changed=0 na obu serwerach" "changed=0 na $BEZ_ZMIAN z 2 serwerów" $?

# 5. Jump host: dostęp administracyjny do bazy tylko przez serwer web
HOST=$(ssh "${SSH_OPTS[@]}" -J "$ADMIN@$WEB" "$ADMIN@$DB" hostname 2>/dev/null)
[ "$HOST" = "vm-db" ]
wynik 5 "Jump host (SSH przez vm-web)" "vm-db" "${HOST:-brak połączenia}" $?

# 6. Baza niedostępna z zewnątrz pod adresem prywatnym
if nc -z -w 5 "$DB" 5432 >/dev/null 2>&1; then
  wynik 6 "Baza z internetu (adres prywatny)" "brak połączenia" "połączono!" 1
else
  wynik 6 "Baza z internetu (adres prywatny)" "brak połączenia" "brak połączenia" 0
fi

# 7. Port bazy zamknięty na publicznym adresie serwera web
if nc -z -w 5 "$WEB" 5432 >/dev/null 2>&1; then
  wynik 7 "Port 5432 na publicznym IP" "brak połączenia (NSG)" "połączono!" 1
else
  wynik 7 "Port 5432 na publicznym IP" "brak połączenia (NSG)" "brak połączenia" 0
fi

# 8. Logowanie hasłem wyłączone (tylko klucz SSH)
if ssh "${SSH_OPTS[@]}" -o PubkeyAuthentication=no -o PreferredAuthentications=password \
       "$ADMIN@$WEB" true >/dev/null 2>&1; then
  wynik 8 "Logowanie hasłem wyłączone" "odmowa dostępu" "zalogowano!" 1
else
  wynik 8 "Logowanie hasłem wyłączone" "odmowa dostępu" "odmowa dostępu" 0
fi

CZAS=""
if [ -n "${START_WDROZENIA:-}" ]; then
  S=$(( $(date +%s) - START_WDROZENIA ))
  CZAS="Czas od startu wdrożenia do końca testów: **$((S / 60)) min $((S % 60)) s**"
fi

{
  echo "## Wyniki testów"
  echo
  echo "Aplikacja: \`https://$WEB\` (certyfikat samopodpisany) · baza danych: \`$DB\` (adres prywatny)"
  echo
  echo "| # | Test | Oczekiwany wynik | Otrzymany wynik | Status |"
  echo "|---|---|---|---|---|"
  printf '%s' "$ROWS"
  echo
  echo "**Zaliczone: $PASSED / $((PASSED + FAILED))**"
  echo
  echo "$CZAS"
} >> "$SUMMARY"

[ "$FAILED" -eq 0 ]
