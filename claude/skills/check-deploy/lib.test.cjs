'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
  shellQuote,
  formatTimestamp,
  buildStamp,
  classifyLayer,
  formatLayerReport,
} = require('./lib.cjs');

test('shellQuote: plain path with no special characters round-trips', () => {
  const { execSync } = require('node:child_process');
  const quoted = shellQuote('/var/www/app');
  const output = execSync(`echo ${quoted}`, { shell: '/bin/bash', encoding: 'utf8' });
  assert.equal(output.trim(), '/var/www/app');
});

test('shellQuote: embedded single quote is escaped correctly', () => {
  const { execSync } = require('node:child_process');
  const original = "/it's/here";
  const quoted = shellQuote(original);
  const output = execSync(`echo ${quoted}`, { shell: '/bin/bash', encoding: 'utf8' });
  assert.equal(output.trim(), original);
});

test('shellQuote: neutralizes $() command substitution when run through a real shell', () => {
  const { execSync } = require('node:child_process');
  const marker = '/tmp/shellquote-test-should-not-exist';
  if (fs.existsSync(marker)) fs.rmSync(marker, { recursive: true, force: true });

  const malicious = `/tmp/$(touch ${marker})/version.json`;
  const quoted = shellQuote(malicious);
  try {
    const output = execSync(`echo ${quoted}`, { shell: '/bin/bash', encoding: 'utf8' });
    assert.equal(output.trim(), malicious);
    assert.equal(fs.existsSync(marker), false);
  } finally {
    if (fs.existsSync(marker)) fs.rmSync(marker, { recursive: true, force: true });
  }
});

test('formatTimestamp renders YYYY-MM-DD HH:MM', () => {
  assert.equal(formatTimestamp('2026-07-14T18:02:00.000Z'), '2026-07-14 18:02');
});

test('buildStamp assembles the stamp object', () => {
  const now = new Date('2026-07-15T14:32:00.000Z');
  const stamp = buildStamp({ sha: 'abc123', branch: 'main', dirty: false, now });
  assert.deepEqual(stamp, {
    sha: 'abc123',
    branch: 'main',
    dirty: false,
    builtAt: '2026-07-15T14:32:00.000Z',
  });
});

test('classifyLayer: not stamped', () => {
  const result = classifyLayer({ deployedFound: false });
  assert.deepEqual(result, { status: 'not-stamped' });
});

test('classifyLayer: matching SHA is up to date', () => {
  const result = classifyLayer({
    deployedFound: true,
    deployedSha: 'abc123',
    headSha: 'abc123',
    isAncestor: true,
    touchingCommits: [],
  });
  assert.deepEqual(result, { status: 'up-to-date' });
});

test('classifyLayer: ancestor with no touching commits is up to date', () => {
  const result = classifyLayer({
    deployedFound: true,
    deployedSha: 'abc123',
    headSha: 'def456',
    isAncestor: true,
    touchingCommits: [],
  });
  assert.deepEqual(result, { status: 'up-to-date' });
});

test('classifyLayer: ancestor with touching commits is behind', () => {
  const commits = ['def456 feat: thing', 'ccc111 fix: other thing'];
  const result = classifyLayer({
    deployedFound: true,
    deployedSha: 'abc123',
    headSha: 'def456',
    isAncestor: true,
    touchingCommits: commits,
  });
  assert.deepEqual(result, { status: 'behind', commits });
});

test('classifyLayer: non-ancestor is diverged', () => {
  const result = classifyLayer({
    deployedFound: true,
    deployedSha: 'abc123',
    headSha: 'def456',
    isAncestor: false,
    touchingCommits: [],
  });
  assert.deepEqual(result, { status: 'diverged' });
});

test('formatLayerReport: not-stamped', () => {
  const layer = { name: 'frontend', sourcePaths: ['src'] };
  const out = formatLayerReport(layer, null, { status: 'not-stamped' }, 'def456');
  assert.match(out, /^frontend  not stamped yet — redeploy to enable tracking$/);
});

test('formatLayerReport: error', () => {
  const layer = { name: 'frontend', sourcePaths: ['src'] };
  const out = formatLayerReport(layer, null, { status: 'error', message: 'ssh: connection refused' }, 'def456');
  assert.match(out, /frontend .*⚠️.*ssh: connection refused/);
});

test('formatLayerReport: up to date, clean build', () => {
  const layer = { name: 'frontend', sourcePaths: ['src'] };
  const stamp = { sha: 'abc123456789', branch: 'main', dirty: false, builtAt: '2026-07-14T18:02:00.000Z' };
  const out = formatLayerReport(layer, stamp, { status: 'up-to-date' }, 'abc123456789');
  assert.match(out, /^frontend  deployed abc1234 \(2026-07-14 18:02, clean\)   HEAD abc1234   ✅ up to date$/);
});

test('formatLayerReport: dirty build is flagged', () => {
  const layer = { name: 'backend', sourcePaths: ['server'] };
  const stamp = { sha: 'abc123456789', branch: 'main', dirty: true, builtAt: '2026-07-14T18:02:00.000Z' };
  const out = formatLayerReport(layer, stamp, { status: 'up-to-date' }, 'abc123456789');
  assert.match(out, /DIRTY BUILD/);
});

test('formatLayerReport: behind lists up to 5 commits and a remainder count', () => {
  const layer = { name: 'backend', sourcePaths: ['server'] };
  const stamp = { sha: '9c1e004aaaaa', branch: 'main', dirty: false, builtAt: '2026-07-13T09:11:00.000Z' };
  const commits = [
    '3a9f21c feat: one',
    'd716f34 feat: two',
    '3ea8984 feat: three',
    '4cc62ab feat: four',
    '1111111 feat: five',
    '2222222 feat: six',
  ];
  const out = formatLayerReport(layer, stamp, { status: 'behind', commits }, '3a9f21ceeeee');
  assert.match(out, /6 commits behind/);
  assert.match(out, /9c1e004\.\.3a9f21c \(server\):/);
  assert.match(out, /3a9f21c feat: one/);
  assert.doesNotMatch(out, /2222222 feat: six/); // only first 5 commits are listed
  assert.match(out, /\+1 more/); // 6th commit is summarized, not listed
});

test('formatLayerReport: diverged', () => {
  const layer = { name: 'backend', sourcePaths: ['server'] };
  const stamp = { sha: 'abc123456789', branch: 'main', dirty: false, builtAt: '2026-07-13T09:11:00.000Z' };
  const out = formatLayerReport(layer, stamp, { status: 'diverged' }, 'def456789012');
  assert.match(out, /diverged/);
});
