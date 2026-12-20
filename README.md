# Контрольная работа № 2. Развёртывание Nextcloud

Автоматическое развёртывание Nextcloud в Yandex Cloud с использованием Terraform и Ansible.

## Функционал

### Инфраструктура Terraform

- Виртуальная сеть и подсеть.
- Группа безопасности с открытыми портами 22 и 80.
- Виртуальная машина Ubuntu 24.04 LTS (4 vCPU, 8 ГБ RAM, 20 ГБ SSD).
- DNS-запись для `files.vvot04.itiscl.ru`.

### Установка и настройка через Ansible

- Nextcloud 30.0.17.
- Apache 2.4.
- PostgreSQL 16.
- PHP 8.3 и необходимые расширения.

Повторный запуск не приводит к переустановке Nextcloud.

## Требования

- Terraform 1.5+
- Yandex Cloud CLI
- Python 3.12–3.14
- SSH-ключ
- Существующая DNS-зона `vvot04`

Зона доступности — `ru-central1-d`.

## Запуск

### 1. Клонирование репозитория

```bash
git clone https://github.com/kashapalinin/vvot04-cw02.git
cd vvot04-cw02
```

### 2. Установка зависимостей

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install ansible-core==2.20.12
ansible-galaxy collection install -r requirements.yml -p ./collections
```

### 3. Создание инфраструктуры

```bash
export TF_VAR_folder_id="$(yc config get folder-id)"
export YC_TOKEN="$(yc iam create-token)"

terraform init
terraform apply
./inventory.sh
```

### 4. Установка Nextcloud

```bash
export NC_DB_PASSWORD="$(openssl rand -hex 24)"
export NC_ADMIN_PASSWORD="$(openssl rand -hex 24)"

ansible-playbook playbook.yml
```

## Проверка

```bash
dig +short files.vvot04.itiscl.ru
yc dns zone list-records vvot04
curl -sI http://files.vvot04.itiscl.ru/
curl -sI "http://$(terraform output -raw vm_public_ip)/"
ansible-playbook verify.yml
```

Веб-интерфейс доступен по адресу [http://files.vvot04.itiscl.ru](http://files.vvot04.itiscl.ru).

- Логин — `admin`
- Пароль — значение переменной `NC_ADMIN_PASSWORD`

## Удаление инфраструктуры

```bash
terraform destroy
```
