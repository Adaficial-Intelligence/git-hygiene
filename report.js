// report.js — run scan.sh and render its JSON as a markdown report.
// Usage: node report.js [target-dir]   (default: the parent of this script)
const { spawn } = require('child_process');
const path = require('path');
const fs = require('fs');

const scriptDir = __dirname;
const scanScript = path.join(scriptDir, 'scan.sh');
const target = process.argv[2] || path.resolve(scriptDir, '..');

// Run scan.sh. stdin ignored, stdout captured (the JSON), stderr inherited so
// the scan's progress lines stream live to the terminal.
function runScan(t) {
  return new Promise((resolve, reject) => {
    const child = spawn('bash', [scanScript, t], {
      stdio: ['ignore', 'pipe', 'inherit'],
    });
    let out = '';
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', (chunk) => {
      out += chunk;
    });
    child.on('error', reject);
    child.on('close', (code) => {
      if (code !== 0) {
        reject(new Error('scan.sh exited with code ' + code));
      } else {
        resolve(out);
      }
    });
  });
}

function esc(s) {
  return String(s).replace(/\\/g, '\\\\').replace(/`/g, '\\`');
}
function code(s) {
  return '`' + esc(s) + '`';
}

function renderMarkdown(d) {
  const repos = d.repos || [];
  const nonRepos = d.nonRepos || [];
  const L = [];

  L.push('# Git Hygiene Report');
  L.push('');
  L.push('- **Target:** ' + code(d.target));
  L.push('- **Generated:** ' + new Date().toISOString());
  L.push('');
  L.push('**' + repos.length + ' git repos · ' + nonRepos.length + ' folders that are not git repos.**');
  L.push('');

  L.push('## Summary');
  L.push('');
  L.push('| Repo | Remote | Untracked | Unstaged | Staged | Branches behind |');
  L.push('|---|---|---:|---:|---:|---:|');
  for (const r of repos) {
    const behindBranches = r.branches.filter((b) => b.behind > 0).length;
    L.push(
      '| ' + code(r.name) +
      ' | ' + ((r.remotes || []).length ? 'yes' : '—') +
      ' | ' + r.untracked.length +
      ' | ' + r.unstaged.length +
      ' | ' + r.staged.length +
      ' | ' + behindBranches + (behindBranches ? ' ⚠️' : '') + ' |'
    );
  }
  L.push('');

  L.push('## Details');
  L.push('');
  for (const r of repos) {
    L.push('### ' + code(r.name));
    L.push('');
    L.push('- **Branch:** ' + (r.currentBranch ? code(r.currentBranch) : '(detached HEAD)'));
    const remotes = r.remotes || [];
    L.push('- **Remote:** ' + (remotes.length
      ? remotes.map((m) => code(m.name) + ' → ' + code(m.url)).join(', ')
      : '— (none configured)'));
    if (!r.fetchOk) {
      L.push('- ⚠️ **Fetch failed:** ' + (r.fetchError ? esc(r.fetchError) : 'unknown error'));
    }
    L.push('- **Untracked (' + r.untracked.length + '):** ' +
      (r.untracked.length ? r.untracked.map(code).join(', ') : '—'));
    L.push('- **Unstaged (' + r.unstaged.length + '):** ' +
      (r.unstaged.length ? r.unstaged.map(code).join(', ') : '—'));
    L.push('- **Staged (' + r.staged.length + '):** ' +
      (r.staged.length ? r.staged.map(code).join(', ') : '—'));
    L.push('- **Branches:**');
    if (r.branches.length) {
      for (const b of r.branches) {
        if (b.upstream) {
          const behind = b.behind > 0 ? 'behind ' + b.behind : '';
          const ahead = b.ahead > 0 ? 'ahead ' + b.ahead : '';
          const flags = [behind, ahead].filter(Boolean).join(', ') || 'in sync';
          L.push('  - ' + code(b.name) + ' → ' + code(b.upstream) + ': ' + flags + (b.behind > 0 ? ' ⚠️' : ''));
        } else {
          L.push('  - ' + code(b.name) + ': no upstream');
        }
      }
    } else {
      L.push('  - (none)');
    }
    L.push('');
  }

  L.push('## Not git repos');
  L.push('');
  if (nonRepos.length) {
    for (const n of nonRepos) {
      L.push('- ' + code(n));
    }
  } else {
    L.push('(none — every subfolder is a git repo)');
  }
  L.push('');

  return L.join('\n');
}

(async () => {
  let data;
  try {
    const out = await runScan(target);
    data = JSON.parse(out);
  } catch (e) {
    console.error('Scan failed:', e.message);
    process.exit(1);
  }

  const md = renderMarkdown(data);
  const outFile = path.join(process.cwd(), 'git-audit.md');
  fs.writeFileSync(outFile, md, 'utf8');

  const repos = data.repos || [];
  const dirty = repos.filter(
    (r) => r.untracked.length || r.unstaged.length || r.staged.length || r.branches.some((b) => b.behind > 0)
  );
  const behindCount = repos.reduce((n, r) => n + r.branches.filter((b) => b.behind > 0).length, 0);

  console.log('');
  console.log('Scanned ' + path.resolve(target));
  console.log(repos.length + ' git repos · ' + (data.nonRepos || []).length + ' not git repos');
  console.log(dirty.length + ' repos with uncommitted or unpushed work · ' + behindCount + ' branches behind');
  console.log('Report written to ' + outFile);
})();
