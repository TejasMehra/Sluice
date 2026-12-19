#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=build/Sluice.app/Contents/MacOS/Sluice
if [[ "${1:-}" == "--check-archive" ]]; then
  app=build/relocated/Sluice.app/Contents/MacOS/Sluice
  archive=1
  set -- --check
else
for input in build.sh Cargo.toml Cargo.lock src/lib.rs Mac/*.swift Mac/Bridge.h assets/mark.svg; do
  if [[ ! -x "$app" || "$input" -nt "$app" ]]; then
    bash build.sh
    break
  fi
done
fi
export PATH="$(brew --prefix postgresql@17)/bin:$PATH"
unset PGHOSTADDR PGSERVICE PGSERVICEFILE PGOPTIONS PGSSLMODE PGPASSWORD PGTARGETSESSIONATTRS PGREQUIREAUTH
dir=$(mktemp -d /tmp/sluice.XXXXXX)
initdb -D "$dir/data" -A trust -E UTF8 --locale=C >/dev/null
pg_ctl -D "$dir/data" -l "$dir/log" -o "-k $dir -c listen_addresses=''" -w start
trap 'pg_ctl -D "$dir/data" -m fast stop && rm -rf "$dir"' EXIT
export PGHOST="$dir" PGPORT=5432 PGDATABASE=postgres PGUSER="$(id -un)"
psql -X -v ON_ERROR_STOP=1 <<'SQL'
CREATE TABLE deliveries AS SELECT n AS id,
  (ARRAY['Northwind','Juniper','Orbital','Meridian','Lumen'])[1+n%5] AS account,
  CASE WHEN n%7=0 THEN 'failed' WHEN n%4=0 THEN 'pending' ELSE 'delivered' END AS status,
  20+n%310 AS latency_ms, jsonb_build_object('attempt',1+n%3,'event','invoice.paid','invoice',n+12000) AS payload
FROM generate_series(1,10000) n;
ALTER TABLE deliveries ADD PRIMARY KEY (id);
CREATE ROLE explorer LOGIN;
GRANT SELECT ON deliveries TO explorer;
SQL
PGUSER=explorer SluiceDemo=1 "$app" "$@"
if [[ "${archive:-}" == 1 ]]; then
  PGUSER=explorer SluiceDemo=1 "$app" --check-welcome
  PGUSER=explorer SluiceDemo=0 SluiceTestClient=1 "$app" --check-client
fi
