# Развёртывание Nextcloud в Yandex Cloud

Контрольная работа № 2, вариант `vvot04`. [Terraform](main.tf) создаёт сеть, подсеть, группу безопасности, ВМ Ubuntu 24.04 LTS и A-запись `files.vvot04.itiscl.ru.` с TTL 600. Все пять ресурсов управляются из одного каталога. Существующая DNS-зона читается по имени `vvot04`.

[Ansible](playbook.yml) устанавливает **Nextcloud 30.0.17** из [официального архива](https://download.nextcloud.com/server/releases/nextcloud-30.0.17.tar.bz2) с проверкой SHA-256, Apache 2.4, PHP 8.3 и PostgreSQL 16. Каталог приложения — `/var/www/nextcloud`, данные хранятся в `/var/www/nextcloud-data`. Приложение настраивается через `occ`, веб-мастер не нужен.

## 1. Подготовка после клонирования

На Linux или macOS понадобятся Git, Terraform 1.5+, настроенный CLI `yc`, Python 3.12–3.14 с `venv`, OpenSSH, OpenSSL, curl и dig. Выполняйте команды из корня проекта в одной сессии терминала.

```bash
git clone https://github.com/kashapalinin/vvot04-cw02.git
cd vvot04-cw02
python3 -m venv .venv
source .venv/bin/activate
python -m pip install 'ansible-core==2.20.12'
ansible-galaxy collection install --timeout 120 -r requirements.yml -p ./collections
```

Используйте профиль `yc` с правами на создание сети и ВМ и на управление записями в существующей зоне `vvot04`. Для проверки в другом каталоге в нём должна быть доступна соответствующая DNS-зона. Если выделена другая зона, замените `dns_zone` и `prefix` в блоке `locals` файла [main.tf](main.tf) и подставьте имя своей зоны в команды `yc`.

```bash
export TF_VAR_folder_id="$(yc config get folder-id)"
export YC_TOKEN="$(yc iam create-token)"
unset TF_VAR_zone
yc dns zone list-records vvot04 --folder-id "$TF_VAR_folder_id"
yc vpc subnet list --folder-id "$TF_VAR_folder_id"
```

Проверьте, что имя `files` свободно и подсеть `10.104.2.0/24` не пересекается с существующими. Нужна квота в `ru-central1-d` для прерываемой ВМ с 4 vCPU, 8 ГБ ОЗУ, SSD на 20 ГБ и публичным IPv4.

Terraform ищет открытый ключ сначала в `~/.ssh/id_rsa.pub`, затем в `~/.ssh/id_ed25519.pub`. SSH должен иметь доступ к парному закрытому ключу. Если ключа ещё нет, создайте пару командой `ssh-keygen -t ed25519`, сохранив существующие ключи.

Для ключа с нестандартным именем укажите путь к открытому ключу в `TF_VAR_ssh_public_key_path` и к закрытому в `ANSIBLE_PRIVATE_KEY_FILE`. Например, для пары `course` и `course.pub` раскомментируйте строки и выполните их перед запуском Terraform.

```bash
# export TF_VAR_ssh_public_key_path="$HOME/.ssh/course.pub"
# export ANSIBLE_PRIVATE_KEY_FILE="$HOME/.ssh/course"
```

## 2. Создание инфраструктуры

```bash
terraform init
terraform validate
terraform apply
./inventory.sh
```

Проверьте план и подтвердите создание словом `yes`. Если реестр Terraform недоступен, используйте зеркало Yandex Cloud. Если файла `~/.terraformrc` ещё нет, создайте его с таким содержимым. После этого повторите `terraform init`.

```hcl
provider_installation {
  network_mirror {
    url     = "https://terraform-mirror.yandexcloud.net/"
    include = ["registry.terraform.io/yandex-cloud/yandex"]
  }
  direct {
    exclude = ["registry.terraform.io/yandex-cloud/yandex"]
  }
}
```

[Скрипт](inventory.sh) читает IP и домен из выходных значений Terraform и создаёт `inventory.ini` с одним хостом. После смены публичного IP повторите `terraform apply` и `./inventory.sh`. Сохраняйте локальный `terraform.tfstate` до удаления ресурсов.

## 3. Установка Nextcloud

Сгенерируйте пароли один раз для новой ВМ. Сохраните значение `NC_ADMIN_PASSWORD` для входа. Приложение доступно по HTTP без TLS, поэтому используйте одноразовые пароли и учебные файлы.

```bash
export NC_DB_PASSWORD="$(openssl rand -hex 24)"
export NC_ADMIN_PASSWORD="$(openssl rand -hex 24)"
ansible-playbook playbook.yml
```

Ansible ждёт готовности SSH и cloud-init. При тайм-ауте проверьте статус ВМ и её IP через `yc compute instance list`, сравните с `terraform output -raw vm_public_ip`. Короткая проверка доступа — `ansible nextcloud -m ping -T 10`. При успешном подключении ответ содержит `pong`.

## 4. Проверка

```bash
IP="$(terraform output -raw vm_public_ip)"
DOMAIN="$(terraform output -raw domain)"
dig +short "$DOMAIN"
yc dns zone list-records vvot04 --folder-id "$TF_VAR_folder_id"
curl -sI "http://$DOMAIN/"
curl -sI "http://$IP/"
ansible-playbook verify.yml
```

Адрес в ответе DNS должен совпасть с `IP`. При смене адреса резолвер может выдавать прежнее значение до 600 секунд. Оба HTTP-запроса должны вернуть `200` или `302`. [Проверочный playbook](verify.yml) проверяет каталоги, PostgreSQL, версию Nextcloud и доступ по обоим адресам, выводит настройки Apache. Если задана `NC_ADMIN_PASSWORD`, он также проверяет вход администратора через локальный API на ВМ.

Откройте [страницу входа](http://files.vvot04.itiscl.ru/) и войдите как `admin` с паролем из `NC_ADMIN_PASSWORD`. Для проверки идемпотентности запустите команды ещё раз без изменения параметров.

```bash
terraform apply
ansible-playbook playbook.yml
```

Ожидаемый результат — `No changes` у Terraform, `changed=0` и `failed=0` у Ansible. Если уже есть `config/config.php`, установка и создание базы и учётных записей пропускаются.

## 5. Удаление стенда

Выполните из того же каталога. Если начали новую сессию, повторно задайте `TF_VAR_folder_id` и переменные для нестандартного SSH-ключа, если использовали их. Перед подтверждением проверьте план. Удаление ВМ уничтожит диск, базу и загруженные файлы.

```bash
export YC_TOKEN="$(yc iam create-token)"
terraform destroy
terraform state list
yc dns zone list-records vvot04 --folder-id "$TF_VAR_folder_id"
unset YC_TOKEN NC_DB_PASSWORD NC_ADMIN_PASSWORD TF_VAR_folder_id
```

После удаления список ресурсов Terraform пуст, в исходной DNS-зоне отсутствует созданная A-запись.
