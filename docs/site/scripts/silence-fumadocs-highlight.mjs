#!/usr/bin/env node
/**
 * Strip Fumadocs Tailwind utilities that emit ::highlight() — Lightning CSS warns.
 * Highlight styling is provided by <style> in app/layout.tsx instead.
 *
 * Note: do not write complete Tailwind class tokens as string literals here —
 * Tailwind v4 content detection would regenerate them and re-trigger the warning.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ui = path.join(root, 'node_modules', 'fumadocs-ui');
if (!fs.existsSync(ui)) {
  console.warn('silence-fumadocs-highlight: fumadocs-ui not installed — skip');
  process.exit(0);
}

// Built in fragments so Tailwind's scanner never sees a full utility class.
const hl = '::' + 'highlight(fd-search)';
const HIGHLIGHT_CLASS = [
  '[&_' + hl + ']:text-fd-primary',
  '[&_' + hl + ']:underline',
].join(' ');

const targets = [
  path.join(ui, 'dist/components/dialog/search.js'),
  path.join(ui, 'css/generated/shared.css'),
  path.join(ui, 'dist/style.css'),
];

let changed = 0;
for (const file of targets) {
  if (!fs.existsSync(file)) continue;
  let text = fs.readFileSync(file, 'utf8');
  const before = text;
  text = text.split(HIGHLIGHT_CLASS).join('');
  // Prebuilt CSS rules (escaped Tailwind selectors)
  text = text.replace(
    /\s*\.\\\[\\\&_\\\:\\\:highlight\\\(fd-search\\\)\\\]\\:[^{]+\{[^}]*\}\s*/g,
    '\n',
  );
  text = text.replace(/\s*::highlight\(fd-search\)\s*\{[^}]*\}\s*/g, '\n');
  if (text !== before) {
    fs.writeFileSync(file, text, 'utf8');
    changed += 1;
    console.log(`patched ${path.relative(root, file)}`);
  }
}

if (changed === 0) {
  console.log('silence-fumadocs-highlight: nothing to patch (already clean or different version)');
} else {
  console.log(`silence-fumadocs-highlight: updated ${changed} file(s)`);
}
