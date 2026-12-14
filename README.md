# Automatyzacja wdrażania wielowarstwowej infrastruktury webowej w Microsoft Azure (IaC + CI/CD)

Repozytorium części praktycznej pracy dyplomowej (ZUT, Teleinformatyka).
Autor: Ivan Birkovskyi

Cała infrastruktura jest opisana w kodzie: **Terraform** tworzy zasoby w Azure,
**Ansible** konfiguruje serwery, a **GitHub Actions** po każdym `git push` sprawdza kod
i samodzielnie wdraża całe środowisko. Pipeline loguje się do Azure przez OIDC,
bez żadnego hasła zapisanego w repozytorium, a stan Terraforma przechowuje w Azure Storage.

## Pipeline CI/CD

```
git push → walidacja (fmt, validate, składnia playbooka) → terraform apply
        → ansible-playbook → test HTTP → zamknięcie SSH dla agenta
```

- **push do `main`** – walidacja i pełne wdrożenie,
- **pull request** – walidacja i `terraform plan` (podgląd zmian bez wdrażania),
- **uruchomienie ręczne** (Actions → Run workflow) – `wdrozenie` albo `usuniecie` infrastruktury.

Na czas wdrożenia pipeline dopisuje do reguły SSH adres IP agenta GitHub Actions,
a po zakończeniu (także po błędzie) usuwa go z zapory. Jednorazowa konfiguracja
Azure i sekretów GitHub: [`setup/README.md`](setup/README.md).

## Architektura

```
                 Internet
        HTTP :80  │   │  SSH :22 (tylko adres IP administratora)
                  ▼   ▼
┌──────────── Grupa zasobów rg-dyplom-prod ─────────────────────────────┐
│  Sieć wirtualna 10.0.0.0/16                                           │
│  ┌── Podsieć web 10.0.1.0/24 ──┐      ┌── Podsieć db 10.0.2.0/24 ──┐  │
│  │  NSG: nsg-web               │      │  NSG: nsg-db               │  │
│  │  vm-web (Ubuntu 22.04)      │ 5432 │  vm-db (Ubuntu 22.04)      │  │
│  │  Nginx, publiczny IP        │ ───▶ │  PostgreSQL 14             │  │
│  │                             │  22  │  tylko prywatny IP         │  │
│  └─────────────────────────────┘      └────────────────────────────┘  │
└───────────────────────────────────────────────────────────────────────┘
```

- **Warstwa web** – serwer Nginx z publicznym adresem IP.
- **Warstwa bazy danych** – PostgreSQL bez publicznego adresu IP, niewidoczny z internetu.
- Administrator łączy się z bazą przez serwer web, który pełni rolę **jump hosta**.

## Bezpieczeństwo

| Zapora | Port | Źródło | Decyzja |
|---|---|---|---|
| nsg-web | 80 (HTTP) | Internet | zezwól |
| nsg-web | 22 (SSH) | adres IP administratora | zezwól |
| nsg-db | 5432 (PostgreSQL) | podsieć web | zezwól |
| nsg-db | 22 (SSH) | podsieć web (jump host) | zezwól |
| nsg-db | pozostałe | dowolne | zablokuj |

Dodatkowo:
- logowanie na maszyny wyłącznie kluczem SSH (hasła wyłączone),
- PostgreSQL przyjmuje logowanie użytkownika aplikacji tylko z podsieci web (`pg_hba.conf`),
- hasło do bazy nie jest zapisane w kodzie – pochodzi ze zmiennej środowiskowej `DB_PASSWORD`,
- pliki z danymi wrażliwymi (`terraform.tfvars`, `*.tfstate`) są wykluczone w `.gitignore`.

## Struktura repozytorium

| Plik | Opis |
|---|---|
| `providers.tf` | wersje Terraforma i providerów (azurerm, local) |
| `variables.tf` | zmienne wejściowe (region, rozmiar maszyn, adres IP administratora…) |
| `main.tf` | sieć, podsieci, zapory NSG, maszyny wirtualne |
| `outputs.tf` | adresy IP wyświetlane po wdrożeniu |
| `ansible.tf`, `inventory.tftpl` | automatyczne generowanie inwentarza Ansible po `terraform apply` |
| `playbook.yml` | konfiguracja serwerów: Nginx (web) oraz PostgreSQL (db) |
| `requirements.yml` | kolekcje Ansible potrzebne do playbooka |
| `.github/workflows/deploy.yml` | pipeline CI/CD: walidacja, wdrożenie, usuwanie |
| `setup/` | jednorazowa konfiguracja OIDC i magazynu stanu |

## Uruchomienie

Wymagania: konto Azure, Azure CLI (`az login`), Terraform ≥ 1.5, Ansible (np. w WSL/Ubuntu),
para kluczy SSH (`~/.ssh/id_rsa`, `~/.ssh/id_rsa.pub`).

```bash
# 1. Konfiguracja: skopiuj przykład i wpisz swój adres IP
cp terraform.tfvars.example terraform.tfvars

# 2. Utworzenie infrastruktury
terraform init
terraform plan
terraform apply          # tworzy zasoby i plik inventory.ini

# 3. Konfiguracja serwerów
ansible-galaxy collection install -r requirements.yml
export DB_PASSWORD='hasło_do_bazy'
ansible-playbook -i inventory.ini playbook.yml

# 4. Usunięcie wszystkich zasobów
terraform destroy
```

## Testy

| Test | Polecenie | Oczekiwany wynik |
|---|---|---|
| Idempotentność Ansible | ponowne `ansible-playbook` | `changed=0` |
| Działanie serwera WWW | `curl -I http://<web_public_ip>` | `HTTP/1.1 200 OK` |
| Połączenie web → baza | z vm-web: `psql -h <db_private_ip> -U appuser -d appdb` | połączenie udane |
| Brak dostępu do bazy z internetu | z zewnątrz: `nc -zv <db_private_ip> 5432` | brak połączenia |

## Stan prac

- [x] Infrastruktura w Terraformie (sieć, podsieci, NSG, maszyny wirtualne)
- [x] Konfiguracja Nginx i PostgreSQL przez Ansible (baza przez jump host)
- [x] Automatyczny inwentarz Ansible generowany przez Terraform
- [x] Zdalny stan Terraform (Azure Storage)
- [x] Logowanie GitHub Actions do Azure przez OIDC
- [x] Pełne wdrażanie z pipeline'u (walidacja → apply → Ansible → test)
- [x] Testy funkcjonalne i bezpieczeństwa z pomiarem czasu
