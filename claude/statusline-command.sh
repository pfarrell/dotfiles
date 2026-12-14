#!/usr/bin/env bash
# Claude Code status line: model | context bar | 5h usage + reset | project | branch
# Reads JSON state on stdin from Claude Code, prints a single colored status line.

set -u

input=$(cat)
j() { printf '%s' "$input" | jq -r "$1"; }

model=$(j '.model.display_name // "Claude"')
used_pct=$(j '.context_window.used_percentage // empty')
five_hour=$(j '.rate_limits.five_hour.used_percentage // empty')
five_hour_resets=$(j '.rate_limits.five_hour.resets_at // empty')
cwd=$(j '.cwd // empty')

# --- Context progress bar (10 chars wide) ---
bar=""
if [ -n "$used_pct" ]; then
  filled=$(printf '%.0f' "$(echo "$used_pct * 10 / 100" | bc -l 2>/dev/null || echo 0)")
  [ "$filled" -gt 10 ] && filled=10
  empty=$(( 10 - filled ))
  bar_fill=$(printf '%0.s#' $(seq 1 $filled) 2>/dev/null || true)
  bar_empty=$(printf '%0.s-' $(seq 1 $empty) 2>/dev/null || true)
  bar="[${bar_fill}${bar_empty}] $(printf '%.0f' "$used_pct")%"
fi

# --- Time until 5-hour block resets ---
resets_str=""
if [ -n "$five_hour_resets" ] && [ "$five_hour_resets" != "null" ]; then
  now=$(date +%s)
  diff=$(( five_hour_resets - now ))
  if [ "$diff" -gt 0 ]; then
    h=$(( diff / 3600 ))
    m=$(( (diff % 3600) / 60 ))
    resets_str=$(printf '%dh%02dm' "$h" "$m")
  else
    resets_str="now"
  fi
fi

# --- Project name (basename of cwd) ---
project=""
if [ -n "$cwd" ] && [ "$cwd" != "null" ]; then
  project=$(basename "$cwd")
fi

# --- Current git branch ---
branch=""
if [ -n "$cwd" ] && [ "$cwd" != "null" ] && [ -d "$cwd" ]; then
  branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null || true)
fi

# --- Build line with ANSI colors ---
# 36=cyan model, 33=yellow context, 35=magenta rate limits, 32=green project, 34=blue branch, 90=gray
SEP=$(printf ' \033[90m|\033[0m ')

out=$(printf '\033[1;36m%s\033[0m' "$model")

if [ -n "$bar" ]; then
  out="$out${SEP}$(printf '\033[33m%s\033[0m' "$bar")"
fi

if [ -n "$five_hour" ]; then
  limit_str=$(printf '5h: %.0f%%' "$five_hour")
  if [ -n "$resets_str" ]; then
    limit_str="$limit_str resets ${resets_str}"
  fi
  out="$out${SEP}$(printf '\033[35m%s\033[0m' "$limit_str")"
fi

if [ -n "$project" ]; then
  out="$out${SEP}$(printf '\033[32m%s\033[0m' "$project")"
fi

if [ -n "$branch" ]; then
  out="$out${SEP}$(printf '\033[34m%s\033[0m' "$branch")"
fi

printf '%s' "$out"
