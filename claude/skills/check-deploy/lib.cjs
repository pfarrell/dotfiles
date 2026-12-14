'use strict';

function shellQuote(str) {
  return `'${str.replace(/'/g, `'\\''`)}'`;
}

function formatTimestamp(iso) {
  const d = new Date(iso);
  const pad = (n) => String(n).padStart(2, '0');
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())} ${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`;
}

function buildStamp({ sha, branch, dirty, now }) {
  return {
    sha,
    branch,
    dirty,
    builtAt: now.toISOString(),
  };
}

function classifyLayer({ deployedFound, deployedSha, headSha, isAncestor, touchingCommits }) {
  if (!deployedFound) {
    return { status: 'not-stamped' };
  }
  if (deployedSha === headSha) {
    return { status: 'up-to-date' };
  }
  if (!isAncestor) {
    return { status: 'diverged' };
  }
  if (!touchingCommits || touchingCommits.length === 0) {
    return { status: 'up-to-date' };
  }
  return { status: 'behind', commits: touchingCommits };
}

function formatLayerReport(layer, stamp, classification, headSha) {
  const name = layer.name.padEnd(9);

  if (classification.status === 'not-stamped') {
    return `${name} not stamped yet — redeploy to enable tracking`;
  }
  if (classification.status === 'error') {
    return `${name} ⚠️  ${classification.message}`;
  }

  const dirtyNote = stamp.dirty ? ', DIRTY BUILD' : ', clean';
  const deployedLine = `deployed ${stamp.sha.slice(0, 7)} (${formatTimestamp(stamp.builtAt)}${dirtyNote})`;
  const headLine = `HEAD ${headSha.slice(0, 7)}`;

  let statusText;
  if (classification.status === 'up-to-date') {
    statusText = '✅ up to date';
  } else if (classification.status === 'diverged') {
    statusText = '⚠️  diverged (deployed commit not an ancestor of HEAD)';
  } else {
    const n = classification.commits.length;
    statusText = `⚠️  ${n} commit${n === 1 ? '' : 's'} behind`;
  }

  let out = `${name} ${deployedLine}   ${headLine}   ${statusText}`;

  if (classification.status === 'behind') {
    const shown = classification.commits.slice(0, 5);
    const paths = layer.sourcePaths.join(', ');
    out += `\n            ${stamp.sha.slice(0, 7)}..${headSha.slice(0, 7)} (${paths}):`;
    for (const c of shown) {
      out += `\n            ${c}`;
    }
    if (classification.commits.length > shown.length) {
      out += `\n            +${classification.commits.length - shown.length} more`;
    }
  }

  return out;
}

module.exports = { shellQuote, formatTimestamp, buildStamp, classifyLayer, formatLayerReport };
