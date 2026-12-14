#!/bin/bash
# Prove a backup restores: decrypt, unpack into a temp dir, run integrity_check on every SQLite copy.
#   backup/restore-test.sh <file.tar.gz.age> <age identity file>
set -euo pipefail
f=${1:?backup file} key=${2:?age identity}
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
age -d -i "$key" -o "$t/b.tar.gz" "$f"
mkdir "$t/x"
tar -xzf "$t/b.tar.gz" -C "$t/x"
n=0
for db in "$t"/x/db/*.bak; do
  [ -e "$db" ] || continue
  r=$(sqlite3 "$db" 'PRAGMA integrity_check;')
  echo "$(basename "$db"): $r"
  [ "$r" = ok ] || exit 1
  n=$((n + 1))
done
echo "restore ok: $(tar -tzf "$t/b.tar.gz" | wc -l) entries, $n databases checked"
