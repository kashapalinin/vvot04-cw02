terraform {
  required_version = ">= 1.5.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "~> 0.250.0"
    }
  }
}

variable "zone" {
  description = "Зона доступности для подсети и ВМ Nextcloud."
  type        = string
  default     = "ru-central1-d"

  validation {
    condition     = var.zone == "ru-central1-d"
    error_message = "Для контрольной используйте ru-central1-d. Уберите переопределение zone в TF_VAR_zone, .tfvars или -var."
  }
}

variable "folder_id" {
  description = "ID каталога Yandex Cloud с существующей зоной vvot04. Передайте через TF_VAR_folder_id."
  type        = string
  nullable    = false

  validation {
    condition     = length(trimspace(var.folder_id)) > 0
    error_message = "Укажите ID каталога в TF_VAR_folder_id."
  }
}

variable "ssh_public_key_path" {
  description = "Путь к открытому ключу SSH на машине, с которой запускают Terraform."
  type        = string
  default     = null

  validation {
    condition     = var.ssh_public_key_path == null ? true : endswith(var.ssh_public_key_path, ".pub")
    error_message = "Укажите файл открытого ключа с расширением .pub."
  }
}

locals {
  folder_id = trimspace(var.folder_id)
  zone      = var.zone
  prefix    = "vvot04-cw02"
  dns_zone  = "vvot04"
  domain    = "files.${local.dns_zone}.itiscl.ru"
  pub-key = pathexpand(coalesce(
    var.ssh_public_key_path,
    fileexists(pathexpand("~/.ssh/id_rsa.pub")) ? "~/.ssh/id_rsa.pub" : "~/.ssh/id_ed25519.pub"
  ))
}

# Провайдер получает IAM-токен из YC_TOKEN.
provider "yandex" {
  folder_id = local.folder_id
  zone      = local.zone
}

data "yandex_dns_zone" "student" {
  name = local.dns_zone
}

data "yandex_compute_image" "ubuntu" {
  family    = "ubuntu-2404-lts"
  folder_id = "standard-images"
}

resource "yandex_vpc_network" "nextcloud" {
  name = "${local.prefix}-network"
}

resource "yandex_vpc_subnet" "nextcloud" {
  name           = "${local.prefix}-subnet"
  network_id     = yandex_vpc_network.nextcloud.id
  zone           = local.zone
  v4_cidr_blocks = ["10.104.2.0/24"]
}

resource "yandex_vpc_security_group" "nextcloud" {
  name       = "${local.prefix}-sg"
  network_id = yandex_vpc_network.nextcloud.id

  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "nextcloud" {
  name        = "${local.prefix}-vm"
  platform_id = "standard-v3"
  zone        = local.zone

  resources {
    cores         = 4
    core_fraction = 100
    memory        = 8
  }

  scheduling_policy {
    preemptible = true
  }

  boot_disk {
    auto_delete = true
    initialize_params {
      name     = "${local.prefix}-disk"
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-ssd"
      size     = 20
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.nextcloud.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.nextcloud.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${trimspace(file(local.pub-key))}"
  }

  # Обновление образа в Marketplace не должно пересоздавать установленную ВМ.
  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }
}

locals {
  vm_public_ip = yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address
}

resource "yandex_dns_recordset" "files" {
  zone_id = data.yandex_dns_zone.student.id
  name    = "${local.domain}."
  type    = "A"
  ttl     = 600

  # При destroy провайдер проверяет data даже у остановленной ВМ без публичного IP.
  # Внутренний адрес нужен только для этой проверки. Публикацию блокирует precondition.
  data = [coalesce(local.vm_public_ip, yandex_compute_instance.nextcloud.network_interface[0].ip_address)]

  lifecycle {
    precondition {
      condition     = local.vm_public_ip != null && local.vm_public_ip != ""
      error_message = "У ВМ нет публичного IPv4. Проверьте её статус. Для удаления старого стенда выполните terraform destroy."
    }
  }
}

output "vm_public_ip" {
  value = local.vm_public_ip
}

output "domain" {
  value = local.domain
}
