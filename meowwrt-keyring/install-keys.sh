#!/bin/sh
set -eu

for key in ./files/*.pem; do
	if [ "$(sed -n '/^-----BEGIN /{s/\r$//;p;}' "$key")" != '-----BEGIN PUBLIC KEY-----' ]; then
		echo "Expected one PEM public key in $key" >&2
		exit 1
	fi
	name=${key##*/}
	if [ "$name" = MeowWrt-Public-key.pem ]; then
		name="MeowWrt-$3.pem"
		if [ -e "./files/$name" ]; then
			echo "Two public keys would be installed as $name" >&2
			exit 1
		fi
	fi
	dest="$2/$name"
	"$1" pkey -pubin -in "$key" -pubout -out "$dest"
	chmod 0644 "$dest"
done
