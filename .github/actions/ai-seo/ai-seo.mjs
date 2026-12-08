#!/usr/bin/env node
/**
 * Genera cambios SEO (robots.txt, sitemap.xml, _headers, _redirects)
 * a partir de una GitHub Issue usando GitHub Models.
 *
 * Env:
 *   GITHUB_TOKEN   - token con models:read (GITHUB_TOKEN del workflow)
 *   ISSUE_TITLE    - titulo de la issue
 *   ISSUE_BODY     - cuerpo de la issue
 *   ISSUE_NUMBER   - numero de la issue
 *   MODEL          - opcional (default: openai/gpt-4o-mini)
 *   GITHUB_MODELS_ORG - opcional, atribucion a org
 */
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';

const ROOT = process.cwd();
const SEO_FILES = ['robots.txt', 'sitemap.xml', '_headers', '_redirects'];
const GUIDE_FILE = 'redirects-guide.md';
const SECTION_IDS = ['inicio', 'nosotros', 'eventos', 'normativa', 'contacto'];
const MODEL = process.env.MODEL || 'openai/gpt-4o-mini';
const RESULT_PATH = join(ROOT, '.github', 'ai-seo-result.json');

const token = process.env.GITHUB_TOKEN;
const issueTitle = process.env.ISSUE_TITLE || '';
const issueBody = process.env.ISSUE_BODY || '';
const issueNumber = process.env.ISSUE_NUMBER || '';

if (!token) {
  console.error('::error::GITHUB_TOKEN es obligatorio');
  process.exit(1);
}

if (!issueTitle.trim() && !issueBody.trim()) {
  console.error('::error::ISSUE_TITLE o ISSUE_BODY vacios');
  process.exit(1);
}

function readText(relPath) {
  return readFileSync(join(ROOT, relPath), 'utf8');
}

function extractSectionIds(html) {
  const ids = new Set();
  const re = /<section\b[^>]*\bid=["']([^"']+)["']/gi;
  let match;
  while ((match = re.exec(html)) !== null) {
    ids.add(match[1]);
  }
  return [...ids].filter((id) => SECTION_IDS.includes(id) || !id.startsWith('icon-'));
}

function buildPrompt({ files, guide, sections }) {
  const filesBlock = SEO_FILES.map(
    (name) => `### ${name}\n\`\`\`\n${files[name]}\n\`\`\``,
  ).join('\n\n');

  return `Eres un asistente de mantenimiento SEO para una landing estatica en Cloudflare Pages (Airsoft Extremadura).

## Alcance (OBLIGATORIO)
Solo puedes modificar estos archivos:
- robots.txt
- sitemap.xml
- _headers
- _redirects

NO modifiques index.html, assets, package.json ni ningun otro archivo.
Si la peticion no encaja en SEO/redirects/headers/robots/sitemap, responde con "no_changes": true.

## Anclas de seccion validas en index.html
${sections.map((id) => `- /#${id}`).join('\n')}
Destino home valido: /

## Guia de redirecciones
\`\`\`
${guide}
\`\`\`

## Archivos actuales

${filesBlock}

## Issue #${issueNumber}
Titulo: ${issueTitle}

Cuerpo:
${issueBody || '(sin cuerpo)'}

## Formato de respuesta
Responde SOLO con JSON valido (sin markdown, sin \`\`\`). Esquema:

{
  "no_changes": false,
  "summary": "Resumen corto en espanol del cambio",
  "commit_message": "fix: descripcion convencional corta",
  "files": {
    "_redirects": "contenido completo del archivo si cambia"
  },
  "notes": "avisos opcionales para el revisor"
}

Reglas:
- Incluye en "files" SOLO los archivos que cambian, con el contenido COMPLETO del archivo.
- Conserva el estilo y formato existentes.
- En _redirects: una regla por linea, sintaxis Cloudflare Pages: "/ruta/ /destino 301"
- Rutas antiguas WordPress suelen llevar barra final.
- No inventes anclas fuera de la lista valida.
- En sitemap.xml usa https://airsoftextremadura.com/ como URL canonica.
- Si no hay cambio real que hacer: { "no_changes": true, "summary": "motivo", "files": {}, "notes": "" }
`;
}

function extractJson(text) {
  const trimmed = text.trim();
  try {
    return JSON.parse(trimmed);
  } catch {
    const fenced = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i);
    if (fenced) {
      return JSON.parse(fenced[1].trim());
    }
    const start = trimmed.indexOf('{');
    const end = trimmed.lastIndexOf('}');
    if (start !== -1 && end > start) {
      return JSON.parse(trimmed.slice(start, end + 1));
    }
    throw new Error('La respuesta del modelo no es JSON valido');
  }
}

async function callModel(prompt) {
  const org = process.env.GITHUB_MODELS_ORG;
  const url = org
    ? `https://models.github.ai/orgs/${org}/inference/chat/completions`
    : 'https://models.github.ai/inference/chat/completions';

  const response = await fetch(url, {
    method: 'POST',
    headers: {
      Accept: 'application/vnd.github+json',
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      'X-GitHub-Api-Version': '2022-11-28',
    },
    body: JSON.stringify({
      model: MODEL,
      temperature: 0.2,
      messages: [
        {
          role: 'system',
          content:
            'Eres un experto en SEO tecnico y Cloudflare Pages. Respondes unicamente JSON valido.',
        },
        { role: 'user', content: prompt },
      ],
    }),
  });

  const raw = await response.text();
  if (!response.ok) {
    throw new Error(`GitHub Models HTTP ${response.status}: ${raw.slice(0, 800)}`);
  }

  const data = JSON.parse(raw);
  const content = data?.choices?.[0]?.message?.content;
  if (!content) {
    throw new Error(`Respuesta de modelo sin content: ${raw.slice(0, 800)}`);
  }
  return content;
}

function validateRedirects(content) {
  const lines = content.split('\n').filter((l) => l.trim() && !l.trim().startsWith('#'));
  for (const line of lines) {
    const parts = line.trim().split(/\s+/);
    if (parts.length < 3) {
      throw new Error(`Linea invalida en _redirects: ${line}`);
    }
    const [from, to, status] = parts;
    if (!from.startsWith('/')) {
      throw new Error(`Origen invalido en _redirects: ${line}`);
    }
    if (!to.startsWith('/')) {
      throw new Error(`Destino invalido en _redirects: ${line}`);
    }
    if (to.includes('#')) {
      const anchor = to.split('#')[1];
      if (anchor && !SECTION_IDS.includes(anchor)) {
        throw new Error(`Ancla no permitida en _redirects: #${anchor}`);
      }
    }
    if (!/^\d{3}$/.test(status)) {
      throw new Error(`Codigo HTTP invalido en _redirects: ${line}`);
    }
  }
}

function validateRobots(content) {
  if (!/Sitemap:\s*https:\/\/airsoftextremadura\.com\/sitemap\.xml/i.test(content)) {
    throw new Error('robots.txt debe declarar Sitemap: https://airsoftextremadura.com/sitemap.xml');
  }
}

function validateSitemap(content) {
  if (!content.includes('https://airsoftextremadura.com/')) {
    throw new Error('sitemap.xml debe incluir https://airsoftextremadura.com/');
  }
  if (!content.includes('<urlset')) {
    throw new Error('sitemap.xml no parece un urlset valido');
  }
}

function writeResult(result) {
  mkdirSync(join(ROOT, '.github'), { recursive: true });
  writeFileSync(RESULT_PATH, JSON.stringify(result, null, 2) + '\n', 'utf8');
}

const files = Object.fromEntries(SEO_FILES.map((name) => [name, readText(name)]));
const guide = readText(GUIDE_FILE);
const sections = extractSectionIds(readText('index.html'));
const sectionList = sections.length ? sections : SECTION_IDS;

console.log(`Modelo: ${MODEL}`);
console.log(`Secciones detectadas: ${sectionList.join(', ')}`);

const prompt = buildPrompt({ files, guide, sections: sectionList });
let modelText;
try {
  modelText = await callModel(prompt);
} catch (err) {
  console.error(`::error::${err.message}`);
  writeResult({
    no_changes: true,
    summary: `Error al llamar a GitHub Models: ${err.message}`,
    files: {},
    notes: '',
    error: true,
  });
  process.exit(1);
}

let parsed;
try {
  parsed = extractJson(modelText);
} catch (err) {
  console.error(`::error::${err.message}`);
  console.error(modelText.slice(0, 1000));
  writeResult({
    no_changes: true,
    summary: `No se pudo parsear la respuesta del modelo: ${err.message}`,
    files: {},
    notes: modelText.slice(0, 500),
    error: true,
  });
  process.exit(1);
}

const result = {
  no_changes: Boolean(parsed.no_changes),
  summary: parsed.summary || '',
  commit_message: parsed.commit_message || `fix: actualizar SEO desde issue #${issueNumber}`,
  files: parsed.files && typeof parsed.files === 'object' ? parsed.files : {},
  notes: parsed.notes || '',
  model: MODEL,
  issue: Number(issueNumber) || null,
};

if (result.no_changes || Object.keys(result.files).length === 0) {
  result.no_changes = true;
  writeResult(result);
  console.log(`Sin cambios: ${result.summary || 'el modelo no propuso archivos'}`);
  process.exit(0);
}

const applied = [];
for (const [name, content] of Object.entries(result.files)) {
  if (!SEO_FILES.includes(name)) {
    console.error(`::warning::Archivo fuera de alcance ignorado: ${name}`);
    continue;
  }
  if (typeof content !== 'string') {
    console.error(`::error::Contenido invalido para ${name}`);
    process.exit(1);
  }
  if (content === files[name]) {
    console.log(`Sin diff real en ${name}, se omite`);
    continue;
  }

  if (name === '_redirects') validateRedirects(content);
  if (name === 'robots.txt') validateRobots(content);
  if (name === 'sitemap.xml') validateSitemap(content);

  writeFileSync(join(ROOT, name), content.endsWith('\n') ? content : content + '\n', 'utf8');
  applied.push(name);
  console.log(`Actualizado: ${name}`);
}

if (applied.length === 0) {
  result.no_changes = true;
  result.files = {};
  result.summary = result.summary || 'Los archivos propuestos eran identicos a los actuales';
  writeResult(result);
  console.log('Sin cambios efectivos en disco');
  process.exit(0);
}

result.files = Object.fromEntries(applied.map((name) => [name, true]));
result.changed_files = applied;
writeResult(result);
console.log(`Cambios aplicados: ${applied.join(', ')}`);
console.log(`Resumen: ${result.summary}`);
