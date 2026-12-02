// Copyright 2026 Csaba Tóth
// SPDX-License-Identifier: Apache-2.0
// The look of the admin (SKR-78): the colours of the "skrifari" theme stay readable in the light and the dark mode.
import { describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';

const css = readFileSync(new URL('../public/admin.css', import.meta.url), 'utf8');
const html = readFileSync(new URL('../public/index.html', import.meta.url), 'utf8');

const block = (mode) => {
  const match = new RegExp(`\\[data-theme='skrifari'\\]\\[data-mode='${mode}'\\] \\{([^}]*)\\}`).exec(css);
  expect(match, `the ${mode} block of the theme`).toBeTruthy();
  return match[1];
};
const color = (body, name) => {
  const match = new RegExp(`${name}: #([0-9a-f]{6})\\b`).exec(body);
  expect(match, name).toBeTruthy();
  return [0, 2, 4].map((i) => parseInt(match[1].slice(i, i + 2), 16) / 255);
};
const luminance = (rgb) =>
  rgb
    .map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4))
    .reduce((sum, v, i) => sum + v * [0.2126, 0.7152, 0.0722][i], 0);
const ratio = (a, b) => {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
};

describe('the skrifari theme', () => {
  for (const mode of ['light', 'dark']) {
    it(`is readable in the ${mode} mode`, () => {
      const body = block(mode);
      const c = (name) => color(body, name);
      const grounds = ['--athena-bg', '--athena-surface', '--athena-surface-alt', '--athena-hover'];
      expect(ratio(c('--athena-accent-fg'), c('--athena-accent'))).toBeGreaterThanOrEqual(4.5);
      for (const ground of grounds) {
        expect(ratio(c('--athena-fg'), c(ground)), `text on ${ground}`).toBeGreaterThanOrEqual(4.5);
        expect(ratio(c('--athena-muted'), c(ground)), `muted text on ${ground}`).toBeGreaterThanOrEqual(4.5);
        expect(ratio(c('--athena-accent'), c(ground)), `links on ${ground}`).toBeGreaterThanOrEqual(4.5);
      }
      for (const ground of ['--athena-bg', '--athena-surface']) {
        expect(ratio(c('--athena-focus'), c(ground)), `focus ring on ${ground}`).toBeGreaterThanOrEqual(3);
        expect(ratio(c('--athena-border'), c(ground)), `edge of a field on ${ground}`).toBeGreaterThanOrEqual(3);
      }
      for (const status of ['danger', 'success', 'warning', 'info']) {
        expect(ratio(c(`--athena-${status}-fg`), c(`--athena-${status}`)), `text on ${status}`).toBeGreaterThanOrEqual(
          4.5,
        );
      }
    });
  }

  it('is the theme the page starts with, and the page has the boot script for it', () => {
    expect(html).toContain('data-theme="skrifari"');
    expect(html).toContain('/admin/athena/theme-boot.js');
    expect(html.indexOf('appearance.css')).toBeLessThan(html.indexOf('admin.css'));
  });
});
