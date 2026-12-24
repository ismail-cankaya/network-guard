#!/bin/sh
# Karar dizinini dosyalardan yeniden yazar.
cd "$(dirname "$0")" || exit 1
{
	printf '# Kararlar\n\nDizin `index.sh` ile üretilir.\n\n| No | Karar |\n|---|---|\n'
	for f in 0*.md; do
		t=$(sed -n '1s/^# ADR-[0-9]*: //p' "$f")
		printf '| [%s](%s) | %s |\n' "${f%%-*}" "$f" "$t"
	done
} > README.md
