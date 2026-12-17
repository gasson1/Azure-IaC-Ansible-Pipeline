# Zmienne wejściowe. Dzięki nim te same pliki .tf można wdrożyć
# z innymi ustawieniami (np. inny region) bez zmieniania kodu.
# Wartości podajemy w pliku terraform.tfvars (nie trafia na GitHuba).

variable "location" {
  description = "Region Azure, w którym powstanie infrastruktura"
  type        = string
  default     = "westeurope"
}

variable "prefix" {
  description = "Prefiks dodawany do nazw wszystkich zasobów"
  type        = string
  default     = "dyplom"
}

variable "vm_size" {
  description = "Rozmiar maszyn wirtualnych (B1s mieści się w darmowej subskrypcji)"
  type        = string
  default     = "Standard_B1s"
}

variable "admin_username" {
  description = "Nazwa użytkownika administratora na maszynach"
  type        = string
  default     = "azureuser"
}

variable "ssh_public_key_path" {
  description = "Ścieżka do PUBLICZNEGO klucza SSH typu Ed25519 (plik .pub)"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "allowed_ssh_cidr" {
  description = "Adres IP (w formacie CIDR, np. 1.2.3.4/32), z którego wolno łączyć się przez SSH"
  type        = string
}

variable "extra_ssh_cidrs" {
  description = "Dodatkowe adresy z dostępem SSH - pipeline dodaje tu tymczasowo adres agenta GitHub Actions"
  type        = list(string)
  default     = []
}

variable "subscription_id" {
  description = "ID subskrypcji Azure; null = wartość ze zmiennej środowiskowej ARM_SUBSCRIPTION_ID"
  type        = string
  default     = null
}
