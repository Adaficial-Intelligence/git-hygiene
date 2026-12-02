# git-hygiene

Scans the immediate subfolders of a directory and reports which are git repos and which aren't, and — for each repo — any untracked, unstaged, or staged-but-uncommitted files, plus any branch that is behind its upstream.

Two pieces:

- **`scan.sh`** — bash. Collects the data and prints one JSON document to stdout. Runs `git fetch --all --prune` on each repo first, so the behind/ahead numbers are accurate rather than based on stale remote-tracking refs.
- **`report.js`** — Node. Runs `scan.sh`, parses the JSON, and writes a readable markdown report to `git-audit.md`.

## Usage

From this folder:

```bash
node report.js
```

The scan target defaults to the parent of this repo's own folder (e.g. `~/Documents` when the repo lives at `~/Documents/git-hygiene`) — it follows the script's location, not your current directory. Pass a different directory to override:

```bash
node report.js /some/other/path
```

Or run the collector on its own and inspect the raw JSON:

```bash
bash scan.sh ..
```

## Progress

While it runs, `scan.sh` prints progress to **stderr** — one or two lines per folder (a repo with a remote gets both `fetching...` and a `fetch ok` / `fetch FAILED` result), e.g.:

```
Scanning /c/Users/Lenovo/Documents (14 folders)
[1/14] my-repo  fetching...
[1/14] my-repo  fetch ok
[2/14] notes  not a git repo
...
Done.
```

Because progress goes to stderr and the JSON goes to stdout, you can still redirect the data cleanly while watching progress:

```bash
bash scan.sh .. > scan.json
```

## Output

`report.js` writes `git-audit.md` (in your current working directory, which is not necessarily the scan target) and prints a short summary to the terminal. The progress lines from `scan.sh` stream through live as it works.

The report contains:

- a **summary table** — per repo: whether a remote is configured, untracked, unstaged, staged, and number of branches behind
- **details** — per repo: current branch, configured remotes (name and URL), the actual file paths in each bucket, and each branch with its upstream and behind/ahead counts
- a list of **folders that are not git repos**

## Notes

- A folder is treated as a git repo if it has a `.git` directory *or* `.git` file (worktrees).
- Fetch failures (e.g. a private repo without credentials) are recorded in the report rather than aborting the scan; the rest of the repo's local state is still reported.
- Repos with no remote are skipped for fetching (there's nothing to fetch).
- "Behind" uses the commits-only-on-remote side of `git rev-list --left-right --count <upstream>...<branch>`, so a local branch that is behind its upstream shows up regardless of which branch is currently checked out.
