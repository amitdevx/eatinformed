import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = process.cwd();
const APPROVED_ELEAF_PATH =
  'M47 22H55C64 22 70 27 72 35C82 22 96 17 111 19C112 35 101 47 85 47H48V53H83Q94 53 94 64T83 75H48V84H96Q108 84 108 96T96 108H46Q20 108 20 82V48Q20 22 47 22Z';

test('Web E/Leaf assets, multi-resolution ICO, and EatInformedLogo imports are clean', () => {
  // No conflicting duplicate public/favicon.ico
  assert.equal(fs.existsSync(path.join(ROOT, 'public', 'favicon.ico')), false);

  // Genuine ICO header + 7 resolutions [16, 24, 32, 48, 64, 128, 256]
  const icoBuf = fs.readFileSync(path.join(ROOT, 'src', 'app', 'favicon.ico'));
  assert.equal(icoBuf.readUInt16LE(0), 0); // reserved
  assert.equal(icoBuf.readUInt16LE(2), 1); // ICO type
  const count = icoBuf.readUInt16LE(4);
  assert.equal(count, 7);
  const widths: number[] = [];
  for (let i = 0; i < count; i++) {
    const rawW = icoBuf.readUInt8(6 + i * 16);
    widths.push(rawW === 0 ? 256 : rawW);
  }
  assert.deepEqual(widths, [16, 24, 32, 48, 64, 128, 256]);

  // Required public brand files + approved SVG geometry
  for (const name of ['apple-touch-icon.png', 'favicon.png', 'favicon.svg', 'logo.svg', 'logo-white.svg', 'og-brand.png']) {
    assert.equal(fs.existsSync(path.join(ROOT, 'public', name)), true, `Missing public/${name}`);
  }
  for (const svgName of ['logo.svg', 'logo-white.svg', 'favicon.svg']) {
    const svg = fs.readFileSync(path.join(ROOT, 'public', svgName), 'utf8');
    assert.ok(svg.includes(APPROVED_ELEAF_PATH), `${svgName} missing approved E/Leaf geometry`);
  }

  // Canonical EatInformedLogo + updated consumers
  const logoTsx = fs.readFileSync(path.join(ROOT, 'src', 'components', 'icons', 'EatInformedLogo.tsx'), 'utf8');
  assert.ok(logoTsx.includes(APPROVED_ELEAF_PATH));
  assert.ok(logoTsx.includes('currentColor'));
  for (const rel of [
    'src/components/layout/Navbar.tsx',
    'src/app/login/page.tsx',
    'src/app/signup/page.tsx',
  ]) {
    const content = fs.readFileSync(path.join(ROOT, rel), 'utf8');
    assert.ok(content.includes('@/components/icons/EatInformedLogo'), `${rel} should import EatInformedLogo`);
  }

  // Flutter Web / PWA index and manifest have no GymMane strings
  const webIndex = fs.readFileSync(path.join(ROOT, 'mobile', 'web', 'index.html'), 'utf8');
  assert.equal(/gymmane/i.test(webIndex), false);
  const webManifest = JSON.parse(fs.readFileSync(path.join(ROOT, 'mobile', 'web', 'manifest.json'), 'utf8')) as { name: string };
  assert.equal(webManifest.name, 'EatInformed');
});
