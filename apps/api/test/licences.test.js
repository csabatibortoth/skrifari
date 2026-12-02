// Copyright 2026 Csaba Tóth
// SPDX-License-Identifier: Apache-2.0
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { ALLOWED, collect, productionPackages } from '../../../scripts/third-party-licenses.mjs';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const read = (file) => readFileSync(`${root}${file}`, 'utf8');

describe('third-party licences of what ships', () => {
  const lock = JSON.parse(read('package-lock.json'));

  it('every production package has an allowed licence and appears with a text or its declaration', () => {
    const packages = productionPackages(lock);
    expect(packages.length).toBeGreaterThan(50);
    expect(packages.filter((p) => !ALLOWED.includes(p.licence))).toEqual([]);
    const text = collect(root);
    for (const p of packages) expect(text).toContain(`${p.name} ${p.version} (${p.licence})`);
    expect(text).toContain('Permission is hereby granted');
    expect(packages.map((p) => p.name)).not.toContain('vitest');
  });

  it('THIRD_PARTY_NOTICES.md names every direct production dependency and has no placeholder', () => {
    const notices = read('THIRD_PARTY_NOTICES.md');
    for (const app of ['api', 'admin']) {
      for (const name of Object.keys(JSON.parse(read(`apps/${app}/package.json`)).dependencies ?? {}))
        expect(notices).toContain(name);
    }
    expect(notices).not.toMatch(/\[Other component\]|\[SPDX ID\]/);
  });
});
