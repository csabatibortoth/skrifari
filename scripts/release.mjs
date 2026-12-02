// Copyright 2026 Csaba Tóth
// SPDX-License-Identifier: Apache-2.0
// Builds the release archive from the COMMITTED files (git archive), so no local file, secret or test can get in:
//   node scripts/release.mjs [--out DIR]     ->  DIR/skrifari-<version>.tar.gz and its .sha256
// Needs a clean work tree and installed packages (npm ci), for the licence texts.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { collect } from './third-party-licenses.mjs';

const root = resolve(import.meta.dirname, '..');
const git = (...args) => execFileSync('git', ['-C', root, ...args], { encoding: 'utf8' });
const SHIPPED = [
  'LICENSE',
  'NOTICE',
  'THIRD_PARTY_NOTICES.md',
  'TRADEMARKS.md',
  'README.md',
  'SECURITY.md',
  'CODE_OF_CONDUCT.md',
  'CONTRIBUTING.md',
  '.env.example',
  'package.json',
  'package-lock.json',
  'apps',
  'deploy',
  'scripts/third-party-licenses.mjs',
  ':(exclude,glob)apps/*/test/**',
];

if (git('status', '--porcelain').trim())
  throw new Error('the work tree is not clean: commit or remove the changes first');
const { version } = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8'));
const out = resolve(
  process.argv.includes('--out') ? process.argv[process.argv.indexOf('--out') + 1] : join(root, 'dist'),
);
const temp = mkdtempSync(join(tmpdir(), 'skrifari-release-'));
try {
  const licences = join(temp, 'THIRD_PARTY_LICENSES.txt');
  writeFileSync(licences, collect(root));
  mkdirSync(out, { recursive: true });
  const name = `skrifari-${version}`;
  const archive = join(out, `${name}.tar.gz`);
  git(
    'archive',
    '--format=tar.gz',
    `--prefix=${name}/`,
    `--add-file=${licences}`,
    '-o',
    archive,
    'HEAD',
    '--',
    ...SHIPPED,
  );
  // what went in is checked, not assumed: no test, secret or dependency folder may be in a release
  const listed = execFileSync('tar', ['-tzf', archive], { encoding: 'utf8' }).split('\n').filter(Boolean);
  const unwanted = listed.filter((file) =>
    /(^|\/)(test|tests|node_modules|\.git)(\/|$)|(^|\/)\.env$|\.(pem|key)$/.test(file),
  );
  if (unwanted.length) {
    rmSync(archive);
    throw new Error(`these must not be in a release: ${unwanted.slice(0, 5).join(', ')}`);
  }
  for (const needed of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES.md', 'THIRD_PARTY_LICENSES.txt']) {
    if (!listed.includes(`${name}/${needed}`)) throw new Error(`the archive lacks ${needed}`);
  }
  const sum = createHash('sha256').update(readFileSync(archive)).digest('hex');
  writeFileSync(`${archive}.sha256`, `${sum}  ${name}.tar.gz\n`);
  console.log(`${archive}\nsha256 ${sum}\ncommit ${git('rev-parse', 'HEAD').trim()}`);
} finally {
  rmSync(temp, { recursive: true, force: true });
}
