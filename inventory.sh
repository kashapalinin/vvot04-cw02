#!/bin/sh
set -eu
cd "$(dirname "$0")"

ip=$(terraform output -raw vm_public_ip)
domain=$(terraform output -raw domain)
if [ -z "$ip" ] || [ -z "$domain" ]; then
    echo "В состоянии нет адреса или домена ВМ. Сначала завершите terraform apply." >&2
    exit 1
fi

printf '[nextcloud]\n%s nextcloud_domain=%s\n' "$ip" "$domain" > inventory.ini
cat inventory.ini
