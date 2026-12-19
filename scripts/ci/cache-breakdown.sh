#!/bin/sh
# Summarize GitHub Actions caches from `repos/$GH_REPO/actions/caches` JSON
# by ref (refs/heads/main vs others) and by key prefix (root ADR 0750).
#
#   cache-breakdown.sh [--help] < caches.json
#
# Warns when refs/heads/main exceeds 5.5 GB (5500000000 bytes) or when
# multiple ghc-wasm-* keys exist.
set -eu

usage() {
  echo "usage: cache-breakdown.sh [--help] < caches.json"
}

if [ $# -gt 0 ]; then
  if [ "$#" -eq 1 ] && [ "$1" = --help ]; then
    usage
    exit 0
  fi
  usage >&2
  exit 2
fi

command -v jq >/dev/null 2>&1 || { echo "cache-breakdown: jq is needed" >&2; exit 1; }

# Support both a single JSON object and concatenated paginated responses.
jq -rs '
  def prefix:
    if startswith("dist-wasm-") then "dist-wasm-"
    elif startswith("dist-") then "dist-"
    elif startswith("ghc-wasm-") then "ghc-wasm-"
    elif startswith("cabal-store-") then "cabal-store-"
    elif startswith("downloads-") then "downloads-"
    elif startswith("hackage-index-") then "hackage-index-"
    elif startswith("ghc-") then "ghc-"
    else "other"
    end;

  [ .[] | (.actions_caches // [])[] ] as $caches
  | ($caches | map(.size_in_bytes // 0) | add // 0) as $total
  | ($caches | map(select(.ref == "refs/heads/main"))) as $main_caches
  | ($main_caches | map(.size_in_bytes // 0) | add // 0) as $main_total
  | ($caches | map(select(.ref != "refs/heads/main"))) as $other_caches
  | ($other_caches | map(.size_in_bytes // 0) | add // 0) as $other_total
  | ($caches | map(select(.key | startswith("ghc-wasm-"))) | map(.key) | unique) as $wasm_keys
  | (
      ["## Actions キャッシュ内訳", ""],
      ["### ref 別", "", "| ref | 件数 | 合計バイト |", "| --- | ---: | ---: |"],
      ["| `refs/heads/main` | \($main_caches | length) | \($main_total) |"],
      ["| その他 | \($other_caches | length) | \($other_total) |"],
      ["| 合計 | \($caches | length) | \($total) |", ""],
      ["### 接頭辞別", "", "| 接頭辞 | 件数 | 合計バイト |", "| --- | ---: | ---: |"],
      [
        ($caches | group_by(.key | prefix) | sort_by(.[0].key | prefix))[]
        | "| `\(.[0].key | prefix)` | \(length) | \(map(.size_in_bytes // 0) | add // 0) |"
      ],
      ["| 合計 | \($caches | length) | \($total) |"],
      (if $main_total > 5500000000 then
        ["", "警告: refs/heads/main のキャッシュ合計が 5.5 GB を超えています (\($main_total) bytes)"]
       else [] end),
      (if ($wasm_keys | length) > 1 then
        ["", "警告: ghc-wasm- のキーが複数存在します (\($wasm_keys | length) 件)"]
       else [] end)
    )
  | .[]
'
