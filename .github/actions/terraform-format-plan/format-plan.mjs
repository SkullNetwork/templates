import { existsSync, readFileSync, writeFileSync } from 'node:fs';

const sourceFile = process.env.SOURCE_FILE || 'plan.txt';
const outputFile = process.env.OUTPUT_FILE || 'plan-diff.txt';

if (!existsSync(sourceFile)) {
  process.exit(0);
}

const formatPlanAsDiff = (plan) =>
  plan
    .split('\n')
    .map((line) => {
      if (!line.trim()) return '';
      const match = line.match(/^(\s*)([+\-~#]|<=)(.*)$/);
      if (!match) return ` ${line.trimEnd()}`;
      const [, , op, rest] = match;
      if (op === '#') return ` #${rest}`;
      if (op === '<=') return ` <=${rest}`;
      return `${op}${rest}`;
    })
    .join('\n');

const raw = readFileSync(sourceFile, 'utf8').replace(/\x1B\[[0-9;]*[mK]/g, '');
writeFileSync(outputFile, formatPlanAsDiff(raw));
