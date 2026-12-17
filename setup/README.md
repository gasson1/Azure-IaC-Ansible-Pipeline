# Jednorazowa konfiguracja (poza Terraformem)

Te kroki wykonuje się raz, przed pierwszym uruchomieniem pipeline'u.

## 1. Tożsamość dla GitHub Actions (OIDC, bez haseł)

```powershell
$APP_ID = az ad app create --display-name github-dyplom --query appId -o tsv
$SUB_ID = az account show --query id -o tsv
az ad sp create --id $APP_ID
az role assignment create --assignee $APP_ID --role Contributor --scope /subscriptions/$SUB_ID
az ad app federated-credential create --id $APP_ID --parameters setup/fic-main.json
az ad app federated-credential create --id $APP_ID --parameters setup/fic-pr.json
```

## 2. Magazyn stanu Terraform

```powershell
az group create -n rg-tfstate -l westeurope
az storage account create -n tfstatedyplomib -g rg-tfstate -l westeurope --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false
az storage container create -n tfstate --account-name tfstatedyplomib
```

## 3. Sekrety w GitHub (Settings → Secrets and variables → Actions)

| Sekret | Zawartość |
|---|---|
| `AZURE_CLIENT_ID` | appId aplikacji z kroku 1 |
| `AZURE_TENANT_ID` | `az account show --query tenantId -o tsv` |
| `AZURE_SUBSCRIPTION_ID` | `az account show --query id -o tsv` |
| `ADMIN_SSH_CIDR` | adres IP administratora z `/32` |
| `SSH_PUBLIC_KEY` | zawartość `~/.ssh/id_ed25519.pub` |
| `SSH_PRIVATE_KEY` | zawartość `~/.ssh/id_ed25519` |
| `DB_PASSWORD` | hasło użytkownika bazy danych |
