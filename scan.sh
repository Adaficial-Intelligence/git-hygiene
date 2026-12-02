#!/usr/bin/env bash
# scan.sh — scan the immediate subfolders of a directory and report git status.
# Usage: bash scan.sh [target-dir]   (default: one level up from the current dir)
#
# Progress is written to stderr; the JSON document is written to stdout:
#   { "target": "...", "repos": [ ... ], "nonRepos": [ "..." ] }
# Each repo has name, path, currentBranch, fetchOk, fetchError, remotes and the
# arrays untracked / unstaged / staged plus a branches array of
# { name, upstream, behind, ahead } (behind/ahead are null when no upstream).
set -u

target="${1:-..}"

target_abs="$(cd "$target" 2>/dev/null && pwd -P)"
if [ -z "$target_abs" ] || [ ! -d "$target_abs" ]; then
  printf '{"error":"cannot resolve target directory: %s"}\n' "$target" >&2
  exit 1
fi

# --- JSON helpers ---

json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}

# Print a JSON array of strings from the bash array named by $1 (nameref).
json_str_array() {
  local -n _a="$1"
  local first=1 _i
  printf '['
  for _i in "${_a[@]}"; do
    [ "$first" -eq 1 ] || printf ','
    first=0
    printf '"%s"' "$(json_escape "$_i")"
  done
  printf ']'
}

errfile="$(mktemp)"

# $1=dir  $2=index  $3=total
scan_repo() {
  local d="$1" i="$2" total="$3"
  local -a untracked unstaged staged branches_json
  local fetch_ok="true" fetch_err="" current branch upstream behind ahead counts name_e upstream_e
  local first=1 b name remotes_json="" first_remote=1 remote url
  name="$(basename "$d")"

  # Remotes configured on this repo, so the report can state explicitly
  # whether one exists (a repo can have a remote and still no tracking branches).
  while IFS= read -r remote; do
    [ -z "$remote" ] && continue
    url="$(git -C "$d" remote get-url "$remote" 2>/dev/null)"
    [ "$first_remote" -eq 1 ] || remotes_json+=","
    first_remote=0
    remotes_json+="{\"name\":\"$(json_escape "$remote")\",\"url\":\"$(json_escape "$url")\"}"
  done < <(git -C "$d" remote 2>/dev/null)

  # Accurate data: fetch first, unless the repo has no remote at all.
  if git -C "$d" remote 2>/dev/null | grep -q .; then
    printf '[%d/%d] %s  fetching...\n' "$i" "$total" "$name" >&2
    if ! GIT_TERMINAL_PROMPT=0 \
         GIT_SSH_COMMAND='ssh -oBatchMode=yes -oStrictHostKeyChecking=accept-new' \
         git -C "$d" fetch --all --prune --quiet 2>"$errfile"; then
      fetch_ok="false"
      fetch_err="$(head -c 400 "$errfile")"
      printf '[%d/%d] %s  fetch FAILED (using cached refs)\n' "$i" "$total" "$name" >&2
    else
      printf '[%d/%d] %s  fetch ok\n' "$i" "$total" "$name" >&2
    fi
  else
    printf '[%d/%d] %s  no remote (skip fetch)\n' "$i" "$total" "$name" >&2
  fi

  mapfile -d '' untracked < <(git -C "$d" ls-files --others --exclude-standard -z 2>/dev/null)
  mapfile -d '' unstaged  < <(git -C "$d" diff --name-only -z 2>/dev/null)
  mapfile -d '' staged    < <(git -C "$d" diff --cached --name-only -z 2>/dev/null)
  current="$(git -C "$d" branch --show-current 2>/dev/null)"

  while IFS= read -r branch; do
    [ -z "$branch" ] && continue
    upstream="$(git -C "$d" rev-parse --abbrev-ref --symbolic-full-name "$branch@{upstream}" 2>/dev/null)"
    name_e="$(json_escape "$branch")"
    if [ -n "$upstream" ]; then
      counts="$(git -C "$d" rev-list --left-right --count "$upstream...$branch" 2>/dev/null)"
      if [ -n "$counts" ]; then
        # Output is "<left><TAB><right>": left = only on upstream (behind),
        # right = only on local (ahead). Split on whitespace, not on a space.
        read -r behind ahead <<< "$counts"
      else
        behind="null"
        ahead="null"
      fi
      upstream_e="$(json_escape "$upstream")"
      branches_json+=("{\"name\":\"$name_e\",\"upstream\":\"$upstream_e\",\"behind\":$behind,\"ahead\":$ahead}")
    else
      branches_json+=("{\"name\":\"$name_e\",\"upstream\":null,\"behind\":null,\"ahead\":null}")
    fi
  done < <(git -C "$d" for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null)

  printf '{'
  printf '"name":"%s",' "$(json_escape "$name")"
  printf '"path":"%s",' "$(json_escape "$d")"
  if [ -n "$current" ]; then
    printf '"currentBranch":"%s",' "$(json_escape "$current")"
  else
    printf '"currentBranch":null,'
  fi
  printf '"fetchOk":%s,' "$([ "$fetch_ok" = "true" ] && printf 'true' || printf 'false')"
  if [ -n "$fetch_err" ]; then
    printf '"fetchError":"%s",' "$(json_escape "$fetch_err")"
  else
    printf '"fetchError":null,'
  fi
  printf '"remotes":[%s],' "$remotes_json"
  printf '"untracked":'; json_str_array untracked; printf ','
  printf '"unstaged":';  json_str_array unstaged;  printf ','
  printf '"staged":';    json_str_array staged;    printf ','
  printf '"branches":['
  for b in "${branches_json[@]}"; do
    [ "$first" -eq 1 ] || printf ','
    first=0
    printf '%s' "$b"
  done
  printf ']'
  printf '}'
}

repos_json=""
first_repo=1
nonrepos=()

mapfile -d '' dirs < <(find "$target_abs" -mindepth 1 -maxdepth 1 -type d -print0)
total="${#dirs[@]}"
printf 'Scanning %s (%d folders)\n' "$target_abs" "$total" >&2

i=0
for d in "${dirs[@]}"; do
  i=$((i + 1))
  if [ -e "$d/.git" ]; then
    [ "$first_repo" -eq 1 ] || repos_json+=","
    first_repo=0
    repos_json+="$(scan_repo "$d" "$i" "$total")"
  else
    printf '[%d/%d] %s  not a git repo\n' "$i" "$total" "$(basename "$d")" >&2
    nonrepos+=("$(basename "$d")")
  fi
done
printf 'Done.\n' >&2

rm -f "$errfile"

printf '{"target":"%s","repos":[%s],"nonRepos":' "$(json_escape "$target_abs")" "$repos_json"
json_str_array nonrepos
printf '}\n'
