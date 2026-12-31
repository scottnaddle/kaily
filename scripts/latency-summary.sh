#!/usr/bin/env bash
set -euo pipefail

LOG="${1:-/dev/stdin}"

grep -o 'total=[0-9.]*ms' "$LOG" \
  | sed 's/^total=//; s/ms$//' \
  | sort -n \
  | awk '
      { values[NR] = $1 }
      END {
        if (NR == 0) {
          print "no latency samples"
          exit 0
        }
        p50 = values[int((NR + 1) / 2)]
        p90 = values[int((NR * 9 + 9) / 10)]
        printf "samples=%d p50=%.1fms p90=%.1fms\n", NR, p50, p90
      }
    '
