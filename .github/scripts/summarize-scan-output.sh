#!/usr/bin/env bash
# Summarize Gitleaks or Checkov text for job summary / PR comments.
set -euo pipefail

mode="${1:?mode: gitleaks|checkov}"
input="${2:?input file}"

strip_ansi() {
  sed -E 's/\x1B\[[0-9;]*[mK]//g'
}

drop_docker_noise() {
  grep -vE \
    -e '^Unable to find image' \
    -e '^[a-f0-9]{12}: (Pulling|Pull complete|Download complete|Verifying|Waiting|Already exists)' \
    -e '^[a-z0-9.]+: Pulling from ' \
    -e '^Digest: sha256:' \
    -e '^Status: Downloaded' \
    -e '^Status: Image is up to date' || true
}

findings_from_sarif() {
  local sarif="${1:-results.sarif}"
  if [[ -f "$sarif" ]] && command -v jq >/dev/null 2>&1; then
    jq '[.runs[]? | .results[]?] | length' "$sarif" 2>/dev/null || echo 0
  else
    echo 0
  fi
}

read_clean_lines() {
  local file="$1"
  strip_ansi <"$file" | drop_docker_noise | sed '/^[[:space:]]*$/d'
}

if [[ ! -f "$input" ]]; then
  echo "_Sin salida de scan._"
  exit 0
fi

case "$mode" in
  gitleaks)
    leaks=""
    info=""
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      if grep -qE 'no leaks found|commits scanned' <<<"$line"; then
        clean="$(sed -E 's/^.*INF[[:space:]]+//' <<<"$line")"
        grep -qE 'scanned ~.*bytes' <<<"$clean" && continue
        info+="${clean}"$'\n'
      elif grep -qE 'leaks found|Secret:|Fingerprint:' <<<"$line"; then
        leaks+="${line}"$'\n'
      fi
    done < <(read_clean_lines "$input")

    if [[ -n "$leaks" ]]; then
      printf '%s\n' "$info"
      echo ""
      printf '%b' "$leaks"
    elif [[ -n "$info" ]]; then
      printf '%b' "$info"
    elif [[ -f gitleaks.json ]] && command -v jq >/dev/null 2>&1; then
      count="$(jq 'length' gitleaks.json 2>/dev/null || echo 0)"
      if [[ "$count" == "0" ]]; then
        echo "Sin secretos detectados."
      else
        echo "${count} posible(s) secreto(s). Ver artefacto gitleaks-output."
      fi
    else
      echo "Sin secretos detectados."
    fi
    ;;

  checkov)
    findings="$(findings_from_sarif results.sarif)"
    failed=""
    filtered=""
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      grep -qE '^By Prisma Cloud|^checkov -d |^running checkov on|^BC_' <<<"$line" && continue
      grep -qE '^[_|/\\]|Prisma Cloud|version: 3\.' <<<"$line" && continue
      if grep -qE '^(Failed checks:|Check:|ERROR|Failed resource:|Check: CKV)' <<<"$line"; then
        failed+="${line}"$'\n'
      else
        filtered+="${line}"$'\n'
      fi
    done < <(read_clean_lines "$input")

    if [[ "$findings" -gt 0 ]] || [[ -n "$failed" ]]; then
      echo "${findings} hallazgo(s) fallido(s)."
      echo ""
      if [[ -n "$failed" ]]; then
        printf '%b' "$failed"
      elif [[ -n "$filtered" ]]; then
        printf '%b' "$filtered"
      else
        echo "Ver artefacto checkov-output (results.sarif)."
      fi
    else
      echo "Terraform IaC: sin hallazgos fallidos."
    fi
    ;;

  *)
    echo "Modo no soportado: $mode" >&2
    exit 1
    ;;
esac