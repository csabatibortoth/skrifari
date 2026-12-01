// Copyright 2026 Csaba Tóth
// SPDX-License-Identifier: Apache-2.0
// Writes the licence texts of everything that SHIPS (the production packages of package-lock.json) into one file, for release archives and
// container images. Fails on a licence outside the list below, so a new dependency with other terms is noticed before a release.
//   node scripts/third-party-licenses.mjs [--root DIR] [--out FILE]      (after npm ci or npm ci --omit=dev)
import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

export const ALLOWED = ['MIT', 'ISC', 'BSD-2-Clause', 'BSD-3-Clause', 'Apache-2.0', '0BSD', 'BlueOak-1.0.0'];
const FILE = /^(licen[cs]e|copying|notice)(\.|-|$)/i;

export function productionPackages(lock) {
  return Object.entries(lock.packages)
    .filter(([path, entry]) => path.includes('node_modules/') && !entry.dev && !entry.devOptional && !entry.link)
    .map(([path, entry]) => ({
      path,
      name: path.slice(path.lastIndexOf('node_modules/') + 13),
      version: entry.version,
      licence: entry.license,
      optional: !!entry.optional,
    }))
    .sort((a, b) => a.name.localeCompare(b.name) || a.version.localeCompare(b.version));
}

export function collect(root) {
  const lock = JSON.parse(readFileSync(join(root, 'package-lock.json'), 'utf8'));
  const packages = productionPackages(lock);
  const refused = packages.filter((p) => !ALLOWED.includes(p.licence));
  if (refused.length)
    throw new Error(
      `licence not on the allowed list: ${refused.map((p) => `${p.name}@${p.version} (${p.licence ?? 'none'})`).join(', ')}`,
    );
  const out = [
    'Third-party licences of the software that Skrifari ships with. See THIRD_PARTY_NOTICES.md.',
    `${packages.length} packages.`,
    '',
  ];
  for (const p of packages) {
    const dir = join(root, p.path);
    if (!existsSync(dir) && !p.optional) throw new Error(`${p.name}@${p.version} is not installed: run npm ci first`);
    const files = existsSync(dir)
      ? readdirSync(dir)
          .filter((f) => FILE.test(f))
          .sort()
      : [];
    out.push('='.repeat(100), `${p.name} ${p.version} (${p.licence})`, '='.repeat(100));
    if (!files.length) {
      const meta = existsSync(join(dir, 'package.json'))
        ? JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8'))
        : {};
      const author = typeof meta.author === 'string' ? meta.author : meta.author?.name;
      const home =
        meta.homepage ?? meta.repository?.url ?? meta.repository ?? `https://www.npmjs.com/package/${p.name}`;
      out.push(
        `The package carries no licence file. Declared licence: ${p.licence}.${author ? ` Author: ${author}.` : ''} Source: ${home}`,
        '',
      );
    }
    for (const f of files) out.push(`--- ${f} ---`, readFileSync(join(dir, f), 'utf8').trimEnd(), '');
  }
  return `${out.join('\n')}\n`;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const arg = (name, fallback) =>
    process.argv.includes(name) ? process.argv[process.argv.indexOf(name) + 1] : fallback;
  const root = resolve(arg('--root', '.'));
  const file = resolve(arg('--out', join(root, 'THIRD_PARTY_LICENSES.txt')));
  writeFileSync(file, collect(root));
  console.log(`wrote ${file}`);
}
