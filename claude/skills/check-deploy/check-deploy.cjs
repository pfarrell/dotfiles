#!/usr/bin/env node
// /home/pfarrell/.claude/skills/check-deploy/check-deploy.cjs
'use strict';

const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const { classifyLayer, formatLayerReport, shellQuote } = require('./lib.cjs');

const REQUIRED_LAYER_FIELDS = ['name', 'remoteHost', 'remotePort', 'remoteUser', 'remotePath', 'sourcePaths'];

function findConfig(startDir) {
  let dir = startDir;
  while (true) {
    const candidate = path.join(dir, 'deploy-check.config.json');
    if (fs.existsSync(candidate)) return candidate;
    const parent = path.dirname(dir);
    if (parent === dir) return null;
    dir = parent;
  }
}

function loadConfig() {
  const configPath = findConfig(process.cwd());
  if (!configPath) {
    console.error(`No deploy-check.config.json found in ${process.cwd()} or any parent directory`);
    process.exit(1);
  }

  let raw;
  try {
    raw = JSON.parse(fs.readFileSync(configPath, 'utf8'));
  } catch (err) {
    console.error(`Failed to parse ${configPath}: ${err.message}`);
    process.exit(1);
  }

  if (!Array.isArray(raw.layers) || raw.layers.length === 0) {
    console.error(`${configPath} must have a non-empty "layers" array`);
    process.exit(1);
  }

  for (const layer of raw.layers) {
    for (const field of REQUIRED_LAYER_FIELDS) {
      if (layer[field] === undefined) {
        console.error(`Layer in ${configPath} is missing required field "${field}": ${JSON.stringify(layer)}`);
        process.exit(1);
      }
    }
    if (!Array.isArray(layer.sourcePaths) || layer.sourcePaths.length === 0) {
      console.error(`Layer "${layer.name}" in ${configPath} has an invalid "sourcePaths" — expected a non-empty array, got: ${JSON.stringify(layer.sourcePaths)}`);
      process.exit(1);
    }
  }

  return raw;
}

function fetchRemoteStamp(layer) {
  const remoteFile = `${layer.remotePath}/version.json`;
  try {
    const output = execFileSync('ssh', [
      '-p', String(layer.remotePort),
      '-o', 'ConnectTimeout=10',
      `${layer.remoteUser}@${layer.remoteHost}`,
      `cat ${shellQuote(remoteFile)} 2>/dev/null || echo __MISSING__`,
    ], { encoding: 'utf8' });

    if (output.trim() === '__MISSING__') {
      return { found: false };
    }
    return { found: true, stamp: JSON.parse(output) };
  } catch (err) {
    return { found: false, error: err.message.split('\n')[0] };
  }
}

function getHeadSha() {
  return execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
}

function isAncestor(sha, headSha) {
  try {
    execFileSync('git', ['merge-base', '--is-ancestor', sha, headSha], { stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
}

function touchingCommits(deployedSha, headSha, sourcePaths) {
  const output = execFileSync('git', [
    'log', '--oneline', `${deployedSha}..${headSha}`, '--', ...sourcePaths,
  ], { encoding: 'utf8' });
  return output.split('\n').filter((line) => line.trim().length > 0);
}

function checkLayer(layer, headSha) {
  const remote = fetchRemoteStamp(layer);
  if (!remote.found) {
    const classification = remote.error
      ? { status: 'error', message: remote.error }
      : { status: 'not-stamped' };
    return formatLayerReport(layer, null, classification, headSha);
  }

  const stamp = remote.stamp;
  const deployedSha = stamp.sha;

  try {
    let ancestor = true;
    let commits = [];
    if (deployedSha !== headSha) {
      ancestor = isAncestor(deployedSha, headSha);
      if (ancestor) {
        commits = touchingCommits(deployedSha, headSha, layer.sourcePaths);
      }
    }

    const classification = classifyLayer({
      deployedFound: true,
      deployedSha,
      headSha,
      isAncestor: ancestor,
      touchingCommits: commits,
    });

    return formatLayerReport(layer, stamp, classification, headSha);
  } catch (err) {
    const classification = { status: 'error', message: err.message.split('\n')[0] };
    return formatLayerReport(layer, null, classification, headSha);
  }
}

function main() {
  const config = loadConfig();

  let headSha;
  try {
    headSha = getHeadSha();
  } catch (err) {
    console.error(`Failed to determine local HEAD (are you inside a git repository?): ${err.message}`);
    process.exit(1);
  }

  for (const layer of config.layers) {
    console.log(checkLayer(layer, headSha));
  }
}

main();
