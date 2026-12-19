#!/bin/bash
# Run from a logged-in macOS desktop. Both versions execute the same UI test.
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d /tmp/sluice-bench.XXXXXX)
trap 'rm -rf "$dir"' EXIT
for version in 2f2d015 37507b8; do
  mkdir -p "$dir/$version/build"
  git archive "$version" | tar -x -C "$dir/$version"
  git show 2f2d015:Mac/Smoke.swift > "$dir/$version/Mac/Smoke.swift"
  sed 's|^PGUSER=explorer SluiceDemo=1 |PGUSER=explorer SluiceDemo=1 /usr/bin/time -l |' "$dir/$version/demo.sh" > "$dir/$version/measure.sh"
  bash "$dir/$version/build.sh"
done
printf 'version\trun\tmillion_rows_ms\tpeak_rss_bytes\n'
for run in 1 2 3; do
  for version in 2f2d015 37507b8; do
    log="$dir/$version/$run.log"
    bash "$dir/$version/measure.sh" --check > "$log" 2>&1 || { cat "$log"; exit 1; }
    grep -q 'Demo checks passed' "$log"
    awk -v ver="$version" -v n="$run" '/^8 .* ms$/ {ms=$(NF-1)} /maximum resident set size/ {print ver "\t" n "\t" ms "\t" $1}' "$log"
  done
done
