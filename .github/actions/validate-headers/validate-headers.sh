#!/usr/bin/env bash
# Valida que _headers declare las cabeceras de seguridad obligatorias en la ruta /*.
set -euo pipefail

HEADERS_FILE="_headers"
REQUIRED=(
  "Content-Security-Policy"
  "Strict-Transport-Security"
  "X-Content-Type-Options"
  "X-Frame-Options"
  "Referrer-Policy"
  "Permissions-Policy"
)

if [[ ! -f "$HEADERS_FILE" ]]; then
  echo "::error::_headers no encontrado en la raíz del proyecto"
  exit 1
fi

# Extrae el bloque global (/*) hasta la siguiente ruta o fin de archivo.
GLOBAL_BLOCK=$(awk '
  /^\/\*/ { in_block=1; next }
  in_block && /^[^[:space:]]/ { exit }
  in_block { print }
' "$HEADERS_FILE")

if [[ -z "$GLOBAL_BLOCK" ]]; then
  echo "::error::No se encontró el bloque /* en _headers"
  exit 1
fi

MISSING=()
for header in "${REQUIRED[@]}"; do
  if ! grep -qi "^[[:space:]]*${header}:" <<< "$GLOBAL_BLOCK"; then
    MISSING+=("$header")
  fi
done

if [[ ${#MISSING[@]} -gt 0 ]]; then
  echo "::error::Cabeceras obligatorias ausentes en _headers (bloque /*):"
  for header in "${MISSING[@]}"; do
    echo "  - $header"
  done
  exit 1
fi

# Comprobaciones de valor mínimas.
if ! grep -qi "Strict-Transport-Security:.*max-age=" <<< "$GLOBAL_BLOCK"; then
  echo "::error::HSTS debe incluir max-age"
  exit 1
fi

if ! grep -Eqi "Content-Security-Policy:[^;]*default-src[[:space:]]+'none'([[:space:]]*;|[[:space:]]*$)" <<< "$GLOBAL_BLOCK"; then
  echo "::error::CSP debe usar default-src 'none'"
  exit 1
fi

if ! grep -Eqi "Content-Security-Policy:.*frame-ancestors[[:space:]]+'self'([[:space:]]*;|[[:space:]]*$)" <<< "$GLOBAL_BLOCK"; then
  echo "::error::CSP debe limitar frame-ancestors a 'self'"
  exit 1
fi

if ! grep -Eqi "Content-Security-Policy:.*manifest-src[[:space:]]+'self'([[:space:]]*;|[[:space:]]*$)" <<< "$GLOBAL_BLOCK"; then
  echo "::error::CSP debe permitir el manifest del mismo origen"
  exit 1
fi

for directive in script-src style-src; do
  if ! grep -Eqi "Content-Security-Policy:.*${directive}[[:space:]]+'self'([[:space:]]*;|[[:space:]]*$)" <<< "$GLOBAL_BLOCK"; then
    echo "::error::CSP debe permitir ${directive} solo desde el mismo origen"
    exit 1
  fi
done

if grep -Eqi "Content-Security-Policy:.*'unsafe-(inline|eval)'" <<< "$GLOBAL_BLOCK"; then
  echo "::error::CSP no debe permitir 'unsafe-inline' ni 'unsafe-eval'"
  exit 1
fi

echo "✓ _headers válido: ${#REQUIRED[@]} cabeceras presentes y CSP estricta"
