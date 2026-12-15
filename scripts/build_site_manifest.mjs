#!/usr/bin/env node
// Builds site/latest.json: the newest build per platform (plus a short
// history) read from the GitHub Releases of the project. Two consumers:
//   - the project site (site/index.html), which shows versions and downloads;
//   - the in-app updater, which reads it first (one request, no API limits).
//
// Usage:  node scripts/build_site_manifest.mjs [--out site/latest.json]
// Needs the GitHub CLI (`gh`) signed in, or falls back to the public API.

import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';

const REPO = 'TheWiche/vyro';
const CHANNELS = ['android', 'tv', 'windows'];
const HISTORY_LIMIT = 12;

const outIdx = process.argv.indexOf('--out');
const OUT = outIdx > 0 ? process.argv[outIdx + 1] : 'site/latest.json';

async function fetchPage(page) {
  const path = `repos/${REPO}/releases?per_page=100&page=${page}`;
  try {
    const raw = execFileSync('gh', ['api', path], {
      encoding: 'utf8',
      maxBuffer: 64 * 1024 * 1024,
      stdio: ['ignore', 'pipe', 'ignore'],
    });
    return JSON.parse(raw);
  } catch {
    const headers = { 'User-Agent': 'vyro-site-manifest' };
    if (process.env.GITHUB_TOKEN) {
      headers.Authorization = `Bearer ${process.env.GITHUB_TOKEN}`;
    }
    const res = await fetch(`https://api.github.com/${path}`, { headers });
    if (!res.ok) throw new Error(`GitHub API ${res.status}`);
    return res.json();
  }
}

async function fetchReleases() {
  const all = [];
  for (let page = 1; page <= 5; page++) {
    const items = await fetchPage(page);
    if (!Array.isArray(items) || items.length === 0) break;
    all.push(...items);
    if (items.length < 100) break;
  }
  return all;
}

function cmpVersion(a, b) {
  const pa = a.split('.').map(Number);
  const pb = b.split('.').map(Number);
  for (let i = 0; i < 3; i++) {
    if ((pa[i] || 0) !== (pb[i] || 0)) return (pa[i] || 0) - (pb[i] || 0);
  }
  return 0;
}

/** android | tv | windows + version from a tag; legacy `vX.Y.Z` has no channel. */
function parseTag(tag) {
  let m = /^(android|tv|windows)-v(\d+\.\d+\.\d+)$/.exec(tag);
  if (m) return { channel: m[1], version: m[2], legacy: false };
  m = /^v(\d+\.\d+\.\d+)$/.exec(tag);
  if (m) return { channel: null, version: m[1], legacy: true };
  return null; // android-latest, tv-latest ...: rolling links, not versions
}

function assetKind(name) {
  const n = name.toLowerCase();
  if (n.endsWith('.apk')) return 'apk';
  if (n.endsWith('.exe')) return 'exe';
  return null;
}

function assetAbi(name) {
  const n = name.toLowerCase();
  if (n.endsWith('.exe')) return 'x64';
  if (n.includes('arm64')) return 'arm64-v8a';
  if (n.includes('armeabi') || n.includes('arm-v7a')) return 'armeabi-v7a';
  if (n.includes('x86_64')) return 'x86_64';
  if (n.includes('universal')) return 'universal';
  return 'universal';
}

/** Name of the permanent copy in the rolling `<channel>-latest` release. */
function stableName(channel, name) {
  const n = name.toLowerCase();
  if (n.endsWith('.exe')) return 'vyro_windows_x64_setup.exe';
  const abi = assetAbi(name);
  const abiPart = abi === 'arm64-v8a' ? 'arm64' : abi;
  return `vyro_${channel}_${abiPart}.apk`;
}

function toEntry(release, channel, parsed, withAssets) {
  const wanted = channel === 'windows' ? 'exe' : 'apk';
  const entry = {
    version: parsed.version,
    tag: release.tag_name,
    title: release.name || `VYRO v${parsed.version}`,
    notes: (release.body || '').trim(),
    htmlUrl: release.html_url,
    publishedAt: release.published_at,
  };
  if (withAssets) {
    entry.assets = (release.assets || [])
      .filter((a) => assetKind(a.name) === wanted)
      .map((a) => {
        const digest = String(a.digest || '');
        return {
          name: a.name,
          url: a.browser_download_url,
          size: a.size,
          sha256: digest.startsWith('sha256:') ? digest.slice(7) : null,
          abi: assetAbi(a.name),
          stableUrl: `https://github.com/${REPO}/releases/download/${channel}-latest/${stableName(channel, a.name)}`,
        };
      });
  }
  return entry;
}

const releases = (await fetchReleases()).filter(
  (r) => !r.draft && !r.prerelease,
);

const channels = {};
for (const channel of CHANNELS) {
  const mine = [];
  for (const r of releases) {
    const parsed = parseTag(r.tag_name);
    if (!parsed) continue;
    const wanted = channel === 'windows' ? 'exe' : 'apk';
    const hasPackage = (r.assets || []).some((a) => assetKind(a.name) === wanted);
    if (!hasPackage) continue;
    if (parsed.channel === channel || (parsed.legacy && channel !== 'tv')) {
      mine.push({ r, parsed });
    }
  }
  mine.sort((a, b) => {
    const byVersion = cmpVersion(b.parsed.version, a.parsed.version);
    if (byVersion !== 0) return byVersion;
    // Same version: the platform release beats a legacy combined one.
    return (a.parsed.legacy ? 1 : 0) - (b.parsed.legacy ? 1 : 0);
  });
  if (mine.length === 0) continue;
  const [latest, ...rest] = mine;
  const seen = new Set([latest.parsed.version]);
  const history = [];
  for (const item of rest) {
    if (seen.has(item.parsed.version)) continue;
    seen.add(item.parsed.version);
    history.push(toEntry(item.r, channel, item.parsed, false));
    if (history.length >= HISTORY_LIMIT) break;
  }
  channels[channel] = {
    ...toEntry(latest.r, channel, latest.parsed, true),
    history,
  };
}

const manifest = {
  schema: 1,
  generatedAt: new Date().toISOString(),
  repo: REPO,
  channels,
};

mkdirSync(dirname(OUT), { recursive: true });
writeFileSync(OUT, JSON.stringify(manifest, null, 2) + '\n', 'utf8');
for (const [ch, c] of Object.entries(channels)) {
  console.log(
    `${ch.padEnd(8)} ${c.version}  ${c.assets.length} packages, ${c.history.length} older`,
  );
}
console.log(`Wrote ${OUT}`);
