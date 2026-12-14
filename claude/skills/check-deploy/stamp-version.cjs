#!/usr/bin/env node
// /home/pfarrell/.claude/skills/check-deploy/stamp-version.cjs
'use strict';

const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const { buildStamp } = require('./lib.cjs');

function main() {
  const outputPath = process.argv[2];
  if (!outputPath) {
    console.error('Usage: stamp-version.cjs <output-path>');
    process.exit(1);
  }

  const sha = execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
  const branch = execFileSync('git', ['rev-parse', '--abbrev-ref', 'HEAD'], { encoding: 'utf8' }).trim();
  const statusOutput = execFileSync('git', ['status', '--porcelain'], { encoding: 'utf8' });
  const dirty = statusOutput.trim().length > 0;

  const stamp = buildStamp({ sha, branch, dirty, now: new Date() });

  fs.mkdirSync(path.dirname(path.resolve(outputPath)), { recursive: true });
  fs.writeFileSync(outputPath, JSON.stringify(stamp, null, 2) + '\n');

  console.log(`Wrote ${outputPath}: ${stamp.sha.slice(0, 7)}${stamp.dirty ? ' (dirty)' : ''}`);
}

main();
