'use strict';
/**
 * bcryptjs CLI for Erlang rb_util — same hashes as E:\newiptv\realbackend.
 *
 * Usage:
 *   node priv/bcrypt_cli.js hash <base64-password> [rounds]
 *   node priv/bcrypt_cli.js check <base64-password> <base64-hash>
 */
const fs = require('fs');
const path = require('path');
const Module = require('module');

function loadBcrypt() {
  const candidates = [];
  let dir = __dirname;
  for (let i = 0; i < 8; i++) {
    candidates.push(path.join(dir, 'node_modules', 'bcryptjs'));
    const parent = path.dirname(dir);
    if (parent === dir) break;
    dir = parent;
  }
  if (process.env.NODE_PATH) {
    for (const p of process.env.NODE_PATH.split(path.delimiter)) {
      if (p) candidates.unshift(path.join(p, 'bcryptjs'));
    }
  }
  candidates.push(path.join(process.cwd(), 'node_modules', 'bcryptjs'));

  for (const cand of candidates) {
    try {
      if (fs.existsSync(cand)) {
        return require(require.resolve(cand));
      }
    } catch (_) {
      /* try next */
    }
  }
  // Last resort: normal resolve from cwd / NODE_PATH
  return require('bcryptjs');
}

const bcrypt = loadBcrypt();

function decode(b64) {
  return Buffer.from(b64, 'base64').toString('utf8');
}

async function main() {
  const [op, a, b] = process.argv.slice(2);
  if (op === 'hash') {
    const password = decode(a);
    const rounds = b ? Number(b) : 10;
    const hash = await bcrypt.hash(password, rounds);
    process.stdout.write(hash);
    return;
  }
  if (op === 'check') {
    const password = decode(a);
    const hash = decode(b);
    const ok = await bcrypt.compare(password, hash);
    process.stdout.write(ok ? 'true' : 'false');
    return;
  }
  process.stderr.write('usage: hash|check ...\n');
  process.exit(2);
}

main().catch((err) => {
  process.stderr.write(String(err && err.stack ? err.stack : err));
  process.exit(1);
});
