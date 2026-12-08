#!/usr/bin/env bash
# Comprueba seguridad en producción: modo canónico (cabeceras + TLS) o alias (solo redirección).
set -euo pipefail

URL="${1:?Uso: check-live-security.sh <url> <out_dir> [canonical_url]}"
OUT_DIR="${2:?Uso: check-live-security.sh <url> <out_dir> [canonical_url]}"
CANONICAL_URL="${3:-}"

HOST="${URL#https://}"
HOST="${HOST#http://}"
HOST="${HOST%%/*}"

CANONICAL_HOST=""
if [[ -n "$CANONICAL_URL" ]]; then
  CANONICAL_HOST="${CANONICAL_URL#https://}"
  CANONICAL_HOST="${CANONICAL_HOST#http://}"
  CANONICAL_HOST="${CANONICAL_HOST%%/*}"
fi

IS_ALIAS=false
if [[ -n "$CANONICAL_HOST" && "$HOST" != "$CANONICAL_HOST" ]]; then
  IS_ALIAS=true
fi

mkdir -p "$OUT_DIR"
REPORT="$OUT_DIR/live-check.md"

echo "# Comprobación en vivo: $URL" > "$REPORT"
if [[ "$IS_ALIAS" == true ]]; then
  echo "" >> "$REPORT"
  echo "> Dominio alias → debe redirigir a \`https://${CANONICAL_HOST}/\`" >> "$REPORT"
fi
echo "" >> "$REPORT"

check_redirect() {
  local source_url="$1"
  local label="$2"

  local status location
  status=$(curl -sS -o /dev/null -w '%{http_code}' "$source_url" || echo "000")
  location=$(curl -sS -o /dev/null -w '%{redirect_url}' "$source_url" || echo "")

  echo "## $label" >> "$REPORT"
  echo "- URL probada: \`$source_url\`" >> "$REPORT"
  echo "- Código HTTP: **$status**" >> "$REPORT"
  echo "- Destino: \`$location\`" >> "$REPORT"
  echo "" >> "$REPORT"

  local ok=true
  if [[ ! "$status" =~ ^30[1278]$ ]]; then
    echo "::error::$label: se esperaba 301/302/307/308, recibido $status"
    ok=false
  fi

  if [[ "$IS_ALIAS" == true ]]; then
    if [[ "$location" != "https://${CANONICAL_HOST}/" && "$location" != "https://${CANONICAL_HOST}" ]]; then
      echo "::error::$label: debe redirigir a https://${CANONICAL_HOST}/, recibido $location"
      ok=false
    fi
  elif [[ "$label" == "Redirección HTTP → HTTPS" ]]; then
    if [[ "$location" != https://* ]]; then
      echo "::error::$label: debe redirigir a HTTPS"
      ok=false
    fi
  fi

  if [[ "$ok" == true ]]; then
    echo "✓ $label correcta"
  else
    return 1
  fi
}

if [[ "$IS_ALIAS" == true ]]; then
  HTTP_STATUS=$(curl -sS -o /dev/null -w '%{http_code}' "http://${HOST}/" || echo "000")
  HTTP_LOCATION=$(curl -sS -o /dev/null -w '%{redirect_url}' "http://${HOST}/" || echo "")
  echo "## Redirección HTTP (mismo host → HTTPS)" >> "$REPORT"
  echo "- URL probada: \`http://${HOST}/\`" >> "$REPORT"
  echo "- Código HTTP: **$HTTP_STATUS**" >> "$REPORT"
  echo "- Destino: \`$HTTP_LOCATION\`" >> "$REPORT"
  echo "" >> "$REPORT"
  if [[ ! "$HTTP_STATUS" =~ ^30[1278]$ ]] || [[ "$HTTP_LOCATION" != "https://${HOST}/" && "$HTTP_LOCATION" != "https://${HOST}" ]]; then
    echo "::error::Redirección HTTP: se esperaba 301/302/307/308 a https://${HOST}/, recibido $HTTP_STATUS → $HTTP_LOCATION"
    exit 1
  fi

  check_redirect "https://${HOST}/" "Redirección HTTPS (alias → canónico)"
else
  check_redirect "http://${HOST}/" "Redirección HTTP → HTTPS"
fi

# Certificado TLS (también en alias: el dominio debe tener cert válido antes de redirigir)
CERT_INFO=$(echo | openssl s_client -servername "$HOST" -connect "${HOST}:443" 2>/dev/null \
  | openssl x509 -noout -dates -subject -issuer 2>/dev/null || true)

echo "## Certificado TLS" >> "$REPORT"
echo "" >> "$REPORT"
if [[ -n "$CERT_INFO" ]]; then
  echo '```' >> "$REPORT"
  echo "$CERT_INFO" >> "$REPORT"
  echo '```' >> "$REPORT"

  NOT_AFTER=$(echo "$CERT_INFO" | grep notAfter | cut -d= -f2-)
  if [[ -n "$NOT_AFTER" ]]; then
    EXPIRY_EPOCH=$(date -d "$NOT_AFTER" +%s 2>/dev/null || date -j -f "%b %e %T %Y %Z" "$NOT_AFTER" +%s 2>/dev/null || echo 0)
    NOW_EPOCH=$(date +%s)
    DAYS_LEFT=$(( (EXPIRY_EPOCH - NOW_EPOCH) / 86400 ))
    echo "" >> "$REPORT"
    echo "- Días hasta caducidad: **$DAYS_LEFT**" >> "$REPORT"
    if [[ "$DAYS_LEFT" -lt 30 ]]; then
      echo "::warning::Certificado de $HOST caduca en menos de 30 días"
    fi
  fi
else
  echo "No se pudo obtener información del certificado." >> "$REPORT"
  echo "::warning::No se pudo verificar el certificado TLS de $HOST"
fi
echo "" >> "$REPORT"

if [[ "$IS_ALIAS" == true ]]; then
  echo "## Cabeceras de seguridad" >> "$REPORT"
  echo "" >> "$REPORT"
  echo "_No aplican en dominio alias: la respuesta es un 301 hacia el dominio canónico._" >> "$REPORT"
  curl -sS -D "$OUT_DIR/response-headers.txt" -o /dev/null "$URL" || true
  echo "Informe en vivo generado: $REPORT"
  exit 0
fi

# Modo canónico: comprobar cabeceras en la respuesta final (sin seguir redirects externos)
HEADERS=$(curl -sS -D - -o /dev/null "$URL" || true)

REQUIRED=(
  "content-security-policy"
  "strict-transport-security"
  "x-content-type-options"
  "x-frame-options"
  "referrer-policy"
  "permissions-policy"
)

echo "## Cabeceras de seguridad (respuesta real)" >> "$REPORT"
echo "" >> "$REPORT"
echo "| Cabecera | Estado | Valor |" >> "$REPORT"
echo "|----------|--------|-------|" >> "$REPORT"

MISSING_LIVE=()
for header in "${REQUIRED[@]}"; do
  VALUE=$(grep -i "^${header}:" <<< "$HEADERS" | head -1 | cut -d: -f2- | sed 's/^[[:space:]]*//' || true)
  if [[ -n "$VALUE" ]]; then
    SAFE_VALUE=$(echo "$VALUE" | sed 's/|/\\|/g' | cut -c1-120)
    echo "| \`$header\` | ✅ | $SAFE_VALUE |" >> "$REPORT"
  else
    echo "| \`$header\` | ❌ | — |" >> "$REPORT"
    MISSING_LIVE+=("$header")
  fi
done
echo "" >> "$REPORT"

if [[ ${#MISSING_LIVE[@]} -gt 0 ]]; then
  echo "::error::Cabeceras ausentes en producción ($URL): ${MISSING_LIVE[*]}"
  exit 1
fi

CSP_VALUE=$(grep -i '^content-security-policy:' <<< "$HEADERS" | head -1 | cut -d: -f2- | tr -d '\r' || true)
has_csp_value() {
  local directive="$1"
  local value="$2"
  grep -Eiq "(^|;)[[:space:]]*${directive}[[:space:]]+${value}([[:space:]]*(;|$))" <<< "$CSP_VALUE"
}

echo "## Directivas CSP" >> "$REPORT"
echo "" >> "$REPORT"
echo "| Directiva | Estado | Valor esperado |" >> "$REPORT"
echo "|-----------|--------|----------------|" >> "$REPORT"

CSP_FAILURES=()
for directive in \
  "default-src|'none'" \
  "script-src|'self'" \
  "style-src|'self'" \
  "frame-ancestors|'self'" \
  "manifest-src|'self'"; do
  IFS='|' read -r name value <<< "$directive"
  if has_csp_value "$name" "$value"; then
    echo "| \`$name\` | ✅ | $value |" >> "$REPORT"
  else
    echo "| \`$name\` | ❌ | esperado $value |" >> "$REPORT"
    CSP_FAILURES+=("$name")
  fi
done

if grep -Eiq "(script-src|style-src)[^;]*'unsafe-(inline|eval)'" <<< "$CSP_VALUE"; then
  echo "| Directivas script/style | ❌ | no deben permitir unsafe-inline ni unsafe-eval |" >> "$REPORT"
  CSP_FAILURES+=("unsafe-inline/unsafe-eval")
else
  echo "| Directivas script/style | ✅ | sin unsafe-inline ni unsafe-eval |" >> "$REPORT"
fi

if [[ ${#CSP_FAILURES[@]} -gt 0 ]]; then
  echo "::error::CSP débil o incompleta en producción ($URL): ${CSP_FAILURES[*]}"
  exit 1
fi

curl -sS -D "$OUT_DIR/response-headers.txt" -o /dev/null "$URL" || true
echo "Informe en vivo generado: $REPORT"
