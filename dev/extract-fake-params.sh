#!/bin/sh
# Extracts the Goodix anti-spoof model the goodixqsee libfprint driver needs
# (g_default_fake_params, from the stock vendor's libgf_ud_hal.so).
#
#   extract-fake-params.sh libgf_ud_hal.so > gfp9508-fake-params.bin
#
# Needs readelf (binutils). Checked against a working file on a OnePlus 6T.
set -eu
lib=$1
set -- $(readelf -sW "$lib" | awk '$8=="g_default_fake_params"{print $2, $3; exit}')
[ $# -eq 2 ] || { echo "g_default_fake_params not found in $lib" >&2; exit 1; }
addr=$((0x$1)); size=$(($2))
# The symbol's address is virtual: find the LOAD segment holding it for the file offset
readelf -lW "$lib" | awk '$1=="LOAD"{print $2, $3, $5}' | while read off vaddr filesz; do
	off=$((off)); vaddr=$((vaddr)); filesz=$((filesz))
	if [ "$addr" -ge "$vaddr" ] && [ "$addr" -lt $((vaddr + filesz)) ]; then
		tail -c +$((addr - vaddr + off + 1)) "$lib" | head -c "$size"
		exit 0
	fi
done
