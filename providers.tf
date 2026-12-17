# Konfiguracja Terraforma i dostawcy (providera) Azure.
# Provider to "wtyczka", która tłumaczy kod Terraforma na wywołania API Azure.
terraform {
  required_version = ">= 1.5.0"

  # Stan infrastruktury przechowywany w Azure Storage, a nie na dysku.
  # Dzięki temu ten sam stan widzi administrator i pipeline GitHub Actions.
  # Konto magazynu tworzone jest jednorazowo poza Terraformem (setup/README.md).
  backend "azurerm" {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "tfstatedyplomib"
    container_name       = "tfstate"
    key                  = "dyplom.tfstate"
  }

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    # Provider "local" zapisuje pliki na dysku - używamy go do
    # automatycznego wygenerowania inwentarza Ansible (ansible.tf).
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

provider "azurerm" {
  features {}

  # Od wersji 4.x provider wymaga jawnego ID subskrypcji.
  # null = odczyt ze zmiennej środowiskowej ARM_SUBSCRIPTION_ID (tak działa pipeline).
  subscription_id = var.subscription_id
}
