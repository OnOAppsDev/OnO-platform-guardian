#!/usr/bin/env bash
# Platform Guardian — "where was I": in-progress work found in the Ono plugins' own documents.
#
# Usage: resume-state.sh [dir]
#   dir defaults to $CLAUDE_PROJECT_DIR, then the current directory (the repo root is used).
#
# Prints one plain-text line per piece of unfinished work, nothing when there is none:
#   - <plugin> · <what> · <stage> · next: <command or step>  [<evidence path>]
# Finished work (handed to QA, all topics approved, …) is not listed. Documents are the
# truth; tool state files only add task progress. Stages are "apparent": fingerprints and
# freshness need the plugins' own helpers, which the router can run afterwards.
# Formats: routing/routes.json "resume" + docs/resume-state.md (traced to plugin source).
#
# Environment: PG_RESUME_MAX (default 8) — maximum lines; PG_RESUME=off disables.
# Portable to macOS bash 3.2; needs only git, find, awk, sed (no jq, no node). Always exits 0.

[ "${PG_RESUME:-}" = "off" ] && exit 0
MAX="${PG_RESUME_MAX:-8}"
case "$MAX" in ''|*[!0-9]*) MAX=8 ;; esac
MAX_DOCS=400   # planning docs scanned per repo — bounds hook latency in huge docs/ trees

start="${1:-${CLAUDE_PROJECT_DIR:-$PWD}}"
HERE_RS="$(cd "$(dirname "$0")" && pwd)"   # before any cd: $0 may be relative
# dev plugin 0.8.0+ (or unknown list): a feature review record + the plugin's own /pre-pr
dev_ver="$("$HERE_RS/dev-plugin.sh" version 2>/dev/null || echo new)"
case "$dev_ver" in
  0.[0-7].*) dev08= ;; *) dev08=1 ;;
esac
# 0.9.6+: a planning document is approved through the plugin's own decision prompt (fingerprint-bound),
# never by editing its status. 0.9.7+: one planning approval for the whole set, written first; the fix
# cycle's verification runs by itself (the developer is asked only for a manual check)
case "$dev_ver" in 0.[0-8].*|0.9.[0-5]|0.9.[0-5][!0-9]*) dev096= ;; *) dev096=1 ;; esac
case "$dev_ver" in 0.[0-8].*|0.9.[0-6]|0.9.[0-6][!0-9]*) dev097= ;; *) dev097=1 ;; esac
# 0.9.10+: a feature's tasks may be grouped into Execution Blocks, each verified once (/verify-block)
case "$dev_ver" in 0.[0-8].*|0.9.[0-9]|0.9.[0-9][!0-9]*) dev0910= ;; *) dev0910=1 ;; esac
start="$(cd "$start" 2>/dev/null && pwd)" || exit 0   # absolute — the upward walks rely on it
root="$(git -C "$start" rev-parse --show-toplevel 2>/dev/null)" || root=""
[ -n "$root" ] || root="$(cd "$start" && pwd)"
cd "$root" 2>/dev/null || exit 0

OUT=""; COUNT=0
emit() { # emit <plugin> <what> <stage> <next> <path>
  COUNT=$((COUNT + 1))
  OUT="$OUT- $1 · $2 · $3 · next: $4  [$5]
"
}

# ---------- document helpers ----------

# fm <file>: the frontmatter block as "key: value" lines — `---` delimited (first line), else
# the first ```yaml / ```yml fence before the first "## " heading outside an HTML comment.
fm() {
  awk '
    { sub(/\r$/, "") }
    NR == 1 && /^---[ \t]*$/ { mode = "dash"; next }
    mode == "dash" { if (/^---[ \t]*$/) exit; print; next }
    /<!--/ { incomment = 1 }
    incomment { if (/-->/) incomment = 0; next }
    mode == "" && /^## / { exit }
    mode == "" && /^```(yaml|yml)[ \t]*$/ { mode = "fence"; next }
    mode == "fence" { if (/^```[ \t]*$/) exit; print }
  ' "$1" 2>/dev/null
}

# get <frontmatter-text> <key>: the value, without inline " #" comment, quotes, or null.
get() {
  printf '%s\n' "$1" | awk -v k="$2" -v q="'" '
    index($0, k ":") == 1 {
      v = substr($0, length(k) + 2)
      sub(/[ \t]#.*$/, "", v); gsub(/^[ \t]+|[ \t]+$/, "", v)
      if (length(v) >= 2 && (v ~ /^".*"$/ || (substr(v, 1, 1) == q && substr(v, length(v)) == q))) v = substr(v, 2, length(v) - 2)
      if (v == "null" || v == "~") v = ""
      print v; exit
    }'
}

# lifecycle <bug dir> <plan frontmatter>: the bug's state from the dev plugin's lifecycle record
# (0.9.5, docs/bugs/<key>/bug-disposition.json — written only by its bug-transition.ts, pretty-printed:
# event fields at six spaces). The last `closed` / `reactivated` event decides:
#   none (no record) · active · closed · missing (the plan's lifecycle_record marker, or HEAD, says
#   it existed) · unreadable. Apparent only: the chain's integrity is the plugin's to check.
lifecycle() {
  local rec="${1}bug-disposition.json"
  if [ ! -f "$rec" ]; then
    if [ -n "$(get "$2" lifecycle_record)" ] || git cat-file -e "HEAD:$rec" 2>/dev/null; then echo missing; else echo none; fi
    return
  fi
  awk '
    { sub(/\r$/, "") }
    /^[ \t]*"schema":[ \t]*1,?[ \t]*$/ { schema = 1 }
    /^      "type":[ \t]*"/ { t = $0; sub(/^      "type":[ \t]*"/, "", t); sub(/".*$/, "", t); n++
      if (t == "closed" || t == "reactivated") last = t }
    END { if (!schema || !n) print "unreadable"; else if (last == "closed") print "closed"; else print "active" }
  ' "$rec" 2>/dev/null || echo unreadable
}

# awk helpers shared by task_ids / block_tasks: a Markdown heading read as the dev plugin's planHeadings
# reads it (^(#{1,6})\s+(.+?)\s*#*\s*$ — so "## Execution Blocks ##", "##  Execution Blocks" and a tab
# count), and HTML comments tracked across lines (a heading inside one is not a heading).
MD_AWK='
  function hlevel(s,   n) { if (!match(s, /^#+[ \t]+[^ \t#]/)) return 0; n = match(s, /[^#]/) - 1; return n <= 6 ? n : 0 }
  function htext(s) { sub(/^#+[ \t]+/, "", s); sub(/[ \t]*#*[ \t]*$/, "", s); return s }
  function comments(s,   i) {   # updates incomment for the rest of the line
    while (1) {
      if (incomment) { i = index(s, "-->"); if (!i) return; incomment = 0; s = substr(s, i + 3) }
      else { i = index(s, "<!--"); if (!i) return; incomment = 1; s = substr(s, i + 4) }
    }
  }'

# task_ids <markdown> [cycle]: task ids from the first column of task tables. With a cycle
# (bug work plans): cycle 1 → the "## Tasks" section, cycle n → "### Cycle n". A breakdown's
# "## Execution Blocks" section (dev 0.9.10) is skipped, as the plugin skips it: B1 rows are never tasks.
task_ids() {
  awk -v cyc="${2:-}" "$MD_AWK"'
    function cell1(line,   a) { split(line, a, "|"); gsub(/^[ \t]+|[ \t]+$/, "", a[2]); return a[2] }
    { sub(/\r$/, ""); cm = incomment; comments($0) }
    /^```/ { fence = !fence }
    !fence && !cm && (lv = hlevel($0)) && lv <= 2 { blk = (lv == 2 && htext($0) == "Execution Blocks") }
    blk || cm || /^[ \t]*<!--/ { next }   # rows in a comment are not read (the plugin strips comments first)
    cyc != "" {
      if (cyc == 1) { if (/^## /) { on = ($0 ~ /^## Tasks[ \t]*$/) } }
      else if (/^##+ /) { on = ($0 ~ ("^### Cycle " cyc "[ \t]*$")) }
      if (!on) next
    }
    /^\|/ { id = cell1($0); if (id ~ /^([A-Za-z]+[0-9]+|C[1-9][0-9]*-T[1-9][0-9]*)$/) print id }
  ' "$1" 2>/dev/null
}

# task_states <task-state.json>: "<id> <state>" per recorded task (2-space pretty JSON).
task_states() {
  [ -f "$1" ] || return 0
  awk '
    { sub(/\r$/, "") }
    /^  "tasks": \{/ { intasks = 1; next }
    intasks && /^  [}"]/ { intasks = 0 }
    intasks && /^    "[^"]+": \{/ { id = $0; sub(/^    "/, "", id); sub(/".*/, "", id); next }
    intasks && id != "" && /^      "state": "/ { s = $0; sub(/^      "state": "/, "", s); sub(/".*/, "", s); print id, s }
  ' "$1" 2>/dev/null
}

# block_tasks <markdown>: "B<n> <task id>…" per row of the breakdown's "## Execution Blocks" section
# (dev 0.9.10, docs/planning-doc-contract.md § Execution Blocks): ids or same-prefix ranges (T3–T6),
# separated by commas, semicolons or spaces. A row that starts inside an HTML comment is not read; a
# code fence hides headings only (as in the plugin).
block_tasks() {
  awk -v en="$(printf '\342\200\223')" -v em="$(printf '\342\200\224')" "$MD_AWK"'
    function trim(x) { gsub(/^[ \t]+|[ \t]+$/, "", x); return x }
    { sub(/\r$/, ""); cm = incomment; comments($0) }
    /^```/ { fence = !fence; next }
    !fence && !cm && (lv = hlevel($0)) { if (lv <= 2) { on = (lv == 2 && htext($0) == "Execution Blocks"); col = 0 } next }
    cm || !on || !/^\|/ { next }
    {
      n = split($0, a, "|")
      if (!col) { for (i = 2; i < n; i++) if (tolower(trim(a[i])) == "tasks") col = i; next }
      b = trim(a[2]); if (b !~ /^B[0-9]+$/) next
      c = a[col]; gsub(/`/, "", c); while ((i = index(c, en)) || (i = index(c, em))) c = substr(c, 1, i - 1) "-" substr(c, i + length(en))
      gsub(/[ \t]*-[ \t]*/, "-", c)
      gsub(/[,;]/, " ", c); out = b; m = split(c, p, /[ \t]+/)
      for (j = 1; j <= m; j++) {
        if (p[j] ~ /^[A-Za-z]+[0-9]+$/) { out = out " " p[j]; continue }
        if (p[j] !~ /^[A-Za-z]+[0-9]+-[A-Za-z]+[0-9]+$/) continue
        split(p[j], r, "-"); pa = r[1]; sub(/[0-9]+$/, "", pa); pb = r[2]; sub(/[0-9]+$/, "", pb)
        lo = substr(r[1], length(pa) + 1); hi = substr(r[2], length(pb) + 1)
        if (pa != pb || lo + 0 > hi + 0 || hi - lo >= 500) continue
        w = (substr(lo, 1, 1) == "0" && length(lo) == length(hi)) ? length(lo) : 0
        for (k = lo + 0; k <= hi + 0; k++) out = out " " pa sprintf("%0" w "d", k)
      }
      print out
    }
  ' "$1" 2>/dev/null
}

# block_status <verification-B<n>.md>: the frontmatter status the plugin renders (incomplete | failed |
# passed), empty when the file or the line is missing
block_status() {
  awk '{ sub(/\r$/, "") } NR == 1 { if ($0 != "---") exit; next } $0 == "---" { exit }
       /^status:[ \t]/ { s = $0; sub(/^status:[ \t]+/, "", s); sub(/[ \t]+$/, "", s); print s; exit }' "$1" 2>/dev/null
}

# block_to_verify <block lines> (with STATES_BV / FEAT_BV set): "B<n> <status>" for the first block whose
# tasks are all complete and whose verification record (docs/reviews/<f>/verification-B<n>.md) isn't
# `status: passed` — empty for none. Whether a passed record is still fresh is the plugin's check
# (/verify-block, PR readiness); so is a replan's orphaned deferral (it comes first in the plugin).
block_to_verify() {
  local line b id st all
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    set -- $line; b=$1; shift; [ $# -gt 0 ] || continue
    all=1
    for id in "$@"; do
      st="$(printf '%s\n' "$STATES_BV" | awk -v i="$id" '$1 == i { print $2; exit }')"
      [ "$st" = complete ] || { all=; break; }
    done
    [ -n "$all" ] || continue
    st="$(block_status "docs/reviews/$FEAT_BV/verification-$b.md")"
    [ "$st" = passed ] || { echo "$b ${st:-none}"; return; }
  done <<EOF
$1
EOF
}

# progress <ids> <states>: "<done> <total> <first-not-complete>" (first is empty when all done).
progress() {
  local id done=0 total=0 first="" st
  for id in $1; do
    total=$((total + 1))
    st="$(printf '%s\n' "$2" | awk -v i="$id" '$1 == i { print $2; exit }')"
    if [ "$st" = "complete" ]; then done=$((done + 1)); elif [ -z "$first" ]; then first="$id"; fi
  done
  echo "$done $total $first"
}

# ---------- ono-mobile-dev-plugin: features ----------
# Planning docs are found the way the plugin finds them: *.md under docs/ (depth ≤ 6, not in
# bugs/ or tasks/), typed by frontmatter keys (no doc_type key exists).

dev_features() {
  [ -d docs ] || return 0
  # One awk pass over every candidate doc (one process, not several per file): the frontmatter
  # rules of fm() + get(), then one record per planning doc: feature<TAB>kind<TAB>status<TAB>len<TAB>path
  local recs; recs="$(find docs -maxdepth 6 \( -name node_modules -o -name .git -o -name bugs -o -name tasks \) -prune \
      -o -type f -name '*.md' -print 2>/dev/null | head -n "$MAX_DOCS" | tr '\n' '\0' \
    | xargs -0 awk -v q="'" '
      function val(s) {
        sub(/^[^:]*:/, "", s); sub(/[ \t]#.*$/, "", s); gsub(/^[ \t]+|[ \t]+$/, "", s)
        if (length(s) >= 2 && (s ~ /^".*"$/ || (substr(s, 1, 1) == q && substr(s, length(s)) == q))) s = substr(s, 2, length(s) - 2)
        if (s == "null" || s == "~") s = ""
        return s
      }
      function finish(   kind) {
        if (k["feature"] == "") return   # bug plans (work_type) live in the pruned bugs/ and carry no feature key
        if ("dev_plan_link" in k) kind = "tb"
        else if (("detail_level" in k) || ("dd_generation" in k)) kind = "dd"
        else if (k["generated_by"] == "create-dev-qa-notes") kind = "handoff"
        else if ("dd_link" in k) {
          if (("repo_knowledge_status" in k) || ("surface" in k) || ("capability" in k) || ("design_reference_fingerprint" in k)) kind = "fa"
          else kind = (FILENAME ~ /dev-plan/) ? "dp" : "fa"
        } else return
        printf "%s\t%s\t%s\t%d\t%s\n", k["feature"], kind, k["status"], length(FILENAME), FILENAME
      }
      { sub(/\r$/, "") }
      FNR == 1 { split("", k); mode = ""; incomment = 0
                 if (/^---[ \t]*$/) { mode = "dash"; next } }
      mode == "dash" || mode == "fence" {
        if ((mode == "dash" && /^---[ \t]*$/) || (mode == "fence" && /^```[ \t]*$/)) { finish(); nextfile }
        if (match($0, /^[A-Za-z_][A-Za-z0-9_]*:/)) { k[substr($0, 1, RLENGTH - 1)] = val($0) }
        next
      }
      /<!--/ { incomment = 1 }
      incomment { if (/-->/) incomment = 0; next }
      /^## / { nextfile }
      /^```(yaml|yml)[ \t]*$/ { mode = "fence" }
    ' 2>/dev/null)"
  [ -n "$recs" ] || return 0
  recs="$recs
"

  local feats; feats="$(printf '%s' "$recs" | cut -f1 | sort -u)"
  local doc ids states p done total first
  for feat in $feats; do
    # pick <kind>: status<TAB>path of that doc kind for this feature (shortest path wins over -v1 copies)
    pick() { printf '%s' "$recs" | awk -F'\t' -v f="$feat" -v k="$1" '$1 == f && $2 == k' \
               | sort -t'	' -k4,4n | head -1 | cut -f3,5; }
    doc="$(pick handoff)"
    if [ -n "$doc" ]; then
      [ "${doc%%	*}" = "ready-for-qa" ] && continue   # handed to QA — done on the dev side
      emit ono-mobile-dev-plugin "feature $feat" "QA notes drafted, waiting for your sign-off" \
        "$( [ -n "$dev096" ] && echo "/create-dev-qa-notes $feat — it asks for your ready decision in a Claude Code prompt" || echo "your step — check the notes, set status: ready-for-qa" )" "${doc#*	}"; continue
    fi
    local tb dp dd fa; tb="$(pick tb)"; dp="$(pick dp)"; dd="$(pick dd)"; fa="$(pick fa)"
    if [ -n "$tb" ]; then
      if [ "${tb%%	*}" != "approved" ] || { [ -n "$dp" ] && [ "${dp%%	*}" != "approved" ]; }; then
        if [ -n "$dev097" ]; then
          emit ono-mobile-dev-plugin "feature $feat" "planning written, waiting for your approval" \
            "/dev-feature-start $feat — it shows the plan and asks for your one planning approval in a Claude Code prompt" "${tb#*	}"
        elif [ -n "$dev096" ]; then
          emit ono-mobile-dev-plugin "feature $feat" "dev plan + task breakdown waiting for approval" \
            "/dev-feature-start $feat — it asks for your approval in a Claude Code prompt (never edit status by hand)" "${tb#*	}"
        else
          emit ono-mobile-dev-plugin "feature $feat" "dev plan + task breakdown waiting for approval" \
            "your step — approve both (status: approved), then /implement-task $feat T1" "${tb#*	}"
        fi
        continue
      fi
      ids="$(task_ids "${tb#*	}")"
      states="$(task_states "docs/tasks/$feat-task-state.json")"
      set -- $(progress "$ids" "$states"); done=$1 total=$2 first=${3:-}
      bv=""
      if [ -n "$dev0910" ]; then   # the Feature Flow stops at a block's verification as soon as it is implemented
        STATES_BV="$states" FEAT_BV="$feat"; bv="$(block_to_verify "$(block_tasks "${tb#*	}")")"
      fi
      if [ -n "$bv" ]; then
        bvs="${bv#* }"; bv="${bv%% *}"
        case "$bvs" in
          incomplete) bvw="block $bv verification started, not finished" ;;
          failed) bvw="block $bv verification failed — /verify-block shows what to fix" ;;
          *) bvw="block $bv implemented, not verified yet" ;;
        esac
        emit ono-mobile-dev-plugin "feature $feat" "$bvw ($done/$total tasks complete)" \
          "/verify-block feature:$feat/$bv" "${tb#*	}"
      elif [ -n "$first" ]; then
        nxt="$first"   # 0.9.10: a task in a block runs with the rest of its block, in one run
        [ -n "$dev0910" ] && nb="$(block_tasks "${tb#*	}" | awk -v t="$first" '{ for (i = 2; i <= NF; i++) if ($i == t) { print $1; exit } }')" && [ -n "$nb" ] && nxt="$nb"
        emit ono-mobile-dev-plugin "feature $feat" "implementing ($done/$total tasks complete)" \
          "/implement-task $feat $nxt" "${tb#*	}"
      else
        if [ -z "$dev08" ]; then
          emit ono-mobile-dev-plugin "feature $feat" "all $total tasks complete, not handed to QA yet" \
            "/review-code (if not done yet), then /create-dev-qa-notes $feat" "${tb#*	}"
        elif [ ! -f "docs/reviews/$feat/review.md" ]; then
          emit ono-mobile-dev-plugin "feature $feat" "all $total tasks complete, not reviewed yet" \
            "/review-code --feature $feat" "${tb#*	}"
        else
          emit ono-mobile-dev-plugin "feature $feat" "reviewed, not handed to QA yet" \
            "/pre-pr feature:$feat (skips itself if already done), then /create-dev-qa-notes $feat" "docs/reviews/$feat/review.md"
        fi
      fi
    elif [ -n "$dd" ]; then
      if [ "${dd%%	*}" != "approved" ]; then
        if [ -n "$dev097" ]; then   # a first draft isn't approved alone: the breakdown comes next
          emit ono-mobile-dev-plugin "feature $feat" "design written, no task breakdown yet" \
            "/dev-feature-start $feat — planning is approved once, after the breakdown" "${dd#*	}"
        elif [ -n "$dev096" ]; then
          emit ono-mobile-dev-plugin "feature $feat" "design doc waiting for approval" \
            "/dev-feature-start $feat — it asks for your approval of the design first, in a Claude Code prompt (never edit status by hand)" "${dd#*	}"
        else
          emit ono-mobile-dev-plugin "feature $feat" "design doc waiting for approval" \
            "your step — approve the DD (status: approved), then /dev-feature-start $feat" "${dd#*	}"
        fi
      else
        emit ono-mobile-dev-plugin "feature $feat" "design approved, no task breakdown yet" \
          "/dev-feature-start $feat" "${dd#*	}"
      fi
    elif [ -n "$fa" ]; then
      if [ "${fa%%	*}" != "approved" ]; then
        if [ -n "$dev097" ]; then
          emit ono-mobile-dev-plugin "feature $feat" "analysis written, no design doc yet" \
            "/dev-design-start $feat — planning is approved once, after the breakdown" "${fa#*	}"
        elif [ -n "$dev096" ]; then
          emit ono-mobile-dev-plugin "feature $feat" "feature analysis waiting for approval" \
            "/dev-design-start $feat — it asks for your approval of the analysis first, in a Claude Code prompt (never edit status by hand)" "${fa#*	}"
        else
          emit ono-mobile-dev-plugin "feature $feat" "feature analysis waiting for approval" \
            "your step — approve the analysis (status: approved), then /dev-design-start $feat" "${fa#*	}"
        fi
      else
        emit ono-mobile-dev-plugin "feature $feat" "analysis approved, no design doc yet" \
          "/dev-design-start $feat" "${fa#*	}"
      fi
    fi
  done
}

# ---------- ono-mobile-dev-plugin: bugs ----------

# expected_unresolved BUGDIR → exit 0 when the bug's evidence snapshot says its expected result is
# unknown or ambiguous (dev plugin 0.9.9 expected_basis)
expected_unresolved() {
  [ -f "${1}bug-report.json" ] || return 1
  tr -d '\r\n' <"${1}bug-report.json" | grep -Eq '"expected_basis"[[:space:]]*:[[:space:]]*"(unknown|ambiguous)"'
}

dev_bugs() {
  [ -d docs/bugs ] || return 0
  local d key plan m st cyc acyc ids states done total first ver vst h hm
  for d in docs/bugs/*/; do
    [ -d "$d" ] || continue
    key="$(basename "$d")"; plan="${d}bug-work-plan.md"
    if [ ! -f "$plan" ]; then
      emit ono-mobile-dev-plugin "bug $key" "analysis started, no work plan yet" "/analyze-bug $key" "$d"; continue
    fi
    m="$(fm "$plan")"; st="$(get "$m" status)"; cyc="$(get "$m" fix_cycle)"; acyc="$(get "$m" approved_cycle)"
    # dev plugin 0.9.5: the bug's lifecycle record. Closed (cancelled / abandoned / superseded) work
    # is never offered as a continuation; a record that vanished or can't be read is a stop
    case "$(lifecycle "$d" "$m")" in
      closed) continue ;;
      missing)
        emit ono-mobile-dev-plugin "bug $key" "stopped — its lifecycle record (bug-disposition.json) is gone" \
          "your step — restore it from git, then /analyze-bug $key checks it (never recreate it by hand)" "$plan"; continue ;;
      unreadable)
        emit ono-mobile-dev-plugin "bug $key" "stopped — its lifecycle record can't be read" \
          "/analyze-bug $key — it reports what's wrong (never edit the record by hand)" "${d}bug-disposition.json"; continue ;;
    esac
    case "$cyc" in ''|*[!0-9]*) cyc=1 ;; esac
    # dev plugin 0.9.9: the ticket states no (or an ambiguous) expected result → the plan can't be
    # approved until QA or the owner states it (EXPECTED_UNRESOLVED); clarification.json = the note was sent
    if { [ "$st" != "approved" ] || [ "$acyc" != "$cyc" ]; } && expected_unresolved "$d"; then
      if grep -q '"payload_sha256"' "${d}clarification.json" 2>/dev/null; then
        emit ono-mobile-dev-plugin "bug $key" "expected behaviour unknown — sent back to QA / the owner, waiting for their answer" \
          "/analyze-bug $key once they answer — it reads the ticket again" "${d}clarification.json"
      else
        emit ono-mobile-dev-plugin "bug $key" "expected behaviour unknown — QA / the owner must state it before the plan can be approved" \
          "/analyze-bug $key — it drafts the note back to QA (sent with your click, or given to you to pass on)" "${d}bug-report.json"
      fi
      continue
    fi
    # dev plugin ≥ 0.7.4 scaffolds the plan right after the routing confirmation: a cycle-1 draft
    # with no task rows yet is an analysis in progress (routing kept), not a plan awaiting approval
    if [ "$st" != "approved" ] && [ "$cyc" = 1 ] && [ -z "$(task_ids "$plan" 1)" ]; then
      local pf dv; pf="$(get "$m" platform)"; dv="$(get "$m" device_type)"
      emit ono-mobile-dev-plugin "bug $key" "analysis in progress${pf:+, platform $pf${dv:+ / $dv} already confirmed}" \
        "/analyze-bug $key — it continues the analysis, no new detection" "$plan"; continue
    fi
    if [ "$st" != "approved" ] || [ "$acyc" != "$cyc" ]; then
      emit ono-mobile-dev-plugin "bug $key" "work plan (cycle $cyc) waiting for approval" \
        "/analyze-bug $key — it resumes at the approval step, which is yours" "$plan"; continue
    fi
    ids="$(task_ids "$plan" "$cyc")"
    states="$(task_states "docs/tasks/bugs/$key.task-state.json")"
    set -- $(progress "$ids" "$states"); done=$1 total=$2 first=${3:-}
    if [ -n "$first" ]; then
      emit ono-mobile-dev-plugin "bug $key" "fixing, cycle $cyc ($done/$total tasks complete)" \
        "/implement-task bug:$key $first" "$plan"; continue
    fi
    ver="${d}verification-c$cyc.md"
    vst="$( [ -f "$ver" ] && get "$(fm "$ver")" status )"
    if [ "$vst" != "passed" ]; then
      emit ono-mobile-dev-plugin "bug $key" "fix done (cycle $cyc), not verified yet" \
        "$( [ -n "$dev097" ] && echo "/verify-fix-cycle bug:$key — it runs the checks itself and asks you only for a manual step" || echo "your step — /verify-fix-cycle bug:$key (you record pass / fail)" )" "$plan"; continue
    fi
    if [ ! -f "${d}review-c$cyc.md" ]; then
      emit ono-mobile-dev-plugin "bug $key" "fix verified (cycle $cyc), not reviewed yet" \
        "/review-code --bug $key" "$plan"; continue
    fi
    h="docs/qa/bug-$key-qa-handoff.md"; hm="$( [ -f "$h" ] && fm "$h" )"
    if [ "$(get "$hm" status)" = "ready-for-qa" ] && [ "$(get "$hm" fix_cycle)" = "$cyc" ]; then
      continue   # handed to QA — waiting for QA
    fi
    if [ -n "$hm" ] && [ "$(get "$hm" fix_cycle)" = "$cyc" ]; then
      emit ono-mobile-dev-plugin "bug $key" "QA notes drafted (cycle $cyc), waiting for sign-off" \
        "/create-dev-qa-notes bug:$key — it resumes at the approval, which is yours" "$h"
    else
      emit ono-mobile-dev-plugin "bug $key" "fix reviewed (cycle $cyc), not handed to QA" \
        "${dev08:+/pre-pr bug:$key (skips itself if already done), then }/create-dev-qa-notes bug:$key" "$plan"
    fi
  done
}

# ---------- ono-project-inspector ----------
# AUDIT.md is the truth (Status: Pending Breakdown | Draft | Approved); .ono/state.json is a hint.

inspector() {
  # the inspection may live in a subfolder of the git root (inspect-status.sh root)
  local pr; pr="$("$HERE_RS/inspect-status.sh" root "$start" 2>/dev/null)"
  if [ -n "$pr" ] && [ "$pr" != "$(pwd -P)" ] && [ -d "$pr" ]; then
    local back; back="$(pwd)"
    cd "$pr" 2>/dev/null && inspector_here   # not a subshell: emit() collects into $OUT
    cd "$back" 2>/dev/null
    return 0
  fi
  inspector_here
}
inspector_here() {
  [ -f AUDIT.md ] || return 0
  head -5 AUDIT.md | grep -q '^# AUDIT\.md' || [ -f .ono/state.json ] || return 0
  local missing="" p stage
  # the stage artifacts are defined once, in inspect-status.sh (kept in step with the inspector's
  # registry by check-routes.sh); knowledge-model artifacts never reopen stage 2
  stage="$(sed -n 's/^STAGE_ARTIFACTS="\(.*\)"$/\1/p' "$HERE_RS/inspect-status.sh")"
  [ -n "$stage" ] || stage="CLAUDE.md docs/project/overview.md docs/project/components.md docs/project/patterns.md docs/project/integrations.md"
  for p in $stage; do
    [ -f "$p" ] || missing="$missing $p"
  done
  if [ -n "$missing" ]; then
    emit ono-project-inspector "repo inspection" "project analysis done, project docs not finished" \
      "your step — /inspect-approve to approve stage 1 and continue (or /inspect → Continue)" "AUDIT.md"
    return 0
  fi
  local counts; counts="$(awk -F'|' '
    { sub(/\r$/, "") }
    tolower($0) ~ /^\|[ \t]*#[ \t]*\|[ \t]*status[ \t]*\|[ \t]*topic[ \t]*\|/ { t = 1; next }
    t && !/^\|/ { t = 0 }
    t && /^\|[ \t]*-+[ \t]*\|/ { next }
    t && NF >= 7 {
      s = $3; gsub(/^[ \t]+|[ \t]+$/, "", s); n++
      if (s == "Draft") { d++; if (dt == "") { dt = $4; gsub(/^[ \t]+|[ \t]+$/, "", dt); df = $6; gsub(/^[ \t]+|[ \t]+$/, "", df) } }
      else if (s == "Approved") a++
      else if (s == "Pending Breakdown") pb++
    }
    END { printf "%d\t%d\t%d\t%d\t%s\t%s", n, a, d, pb, dt, df }' AUDIT.md)"
  local n a d pb dt df
  IFS='	' read -r n a d pb dt df <<EOF
$counts
EOF
  if [ "$n" -eq 0 ]; then
    emit ono-project-inspector "repo inspection" "AUDIT.md has no readable topics" "/inspect-status" "AUDIT.md"
  elif [ "$d" -gt 0 ]; then
    emit ono-project-inspector "audit topic $dt" "drafted, waiting for your review ($a/$n topics approved)" \
      "your step — review ${df:-the draft}, then /inspect-approve" "AUDIT.md"
  elif [ "$pb" -gt 0 ]; then
    emit ono-project-inspector "repo inspection" "audit topics in progress ($a/$n approved)" \
      "/inspect-topic (next pending topic)" "AUDIT.md"
  fi
}

# ---------- ono-plugin-qa (mobile / TV QA repo) ----------
# The QA repo: .claude/qa-workspace.json qaRepoPath (next to the repo or in the session folder),
# else this repo when its folder name contains "qa". Per feature: <qa>/<slug>/test-plan.md.
# Smoke / bug / regression detail is derived by the plugin's node ledger — past the functional
# run we hand over to /qa-readiness, which lists the exact blockers.

qa_repo() {
  local w p
  for w in "$start/.claude/qa-workspace.json" "$(dirname "$root")/.claude/qa-workspace.json"; do
    [ -f "$w" ] || continue
    p="$(sed -n 's/.*"qaRepoPath"[ \t]*:[ \t]*"\([^"]*\)".*/\1/p' "$w" | head -1)"
    [ -n "$p" ] || continue
    case "$p" in /*) ;; *) p="$(dirname "$w")/../$p" ;; esac
    [ -d "$p" ] && { (cd "$p" && pwd); return; }
  done
  case "$(basename "$root" | tr '[:upper:]' '[:lower:]')" in
    *qa*) [ -d "$root/.ono" ] || [ -f "$root/matrix-qa.config.json" ] || echo "$root" ;;
  esac
}

ono_qa() {
  local qa; qa="$(qa_repo)"; [ -n "$qa" ] || return 0
  local plan slug st rd verdict so
  for plan in "$qa"/*/test-plan.md; do
    [ -f "$plan" ] || continue
    slug="$(basename "$(dirname "$plan")")"
    st="$(get "$(fm_fence_anywhere "$plan")" status)"
    if [ "$st" != "approved" ]; then
      emit ono-plugin-qa "test plan $slug" "draft, waiting for QA approval" \
        "your step — /approve-qa-test-plan $slug" "$plan"; continue
    fi
    rd="$qa/readiness/feature/$slug.md"
    if [ -f "$rd" ]; then
      verdict="$(get "$(fm "$rd")" verdict)"; so="$(get "$(fm "$rd")" signoff_status)"
      [ "$so" = "valid" ] && continue   # signed off — done
      case "$verdict" in READY|READY_WITH_EXCEPTIONS)
        emit ono-plugin-qa "feature $slug" "readiness $verdict, not signed off" \
          "your step — /qa-signoff $slug (re-run /qa-readiness first if testing continued)" "$rd"; continue ;;
      esac
    fi
    if [ ! -f "$qa/$slug/coverage-report.md" ]; then
      emit ono-plugin-qa "feature $slug" "test plan approved, coverage not checked" \
        "/check-qa-coverage $slug (needs the dev QA handoff)" "$plan"
    elif ! grep -qil "\"feature:$slug\"" "$qa"/qa-ledger/builds/*.json 2>/dev/null; then
      emit ono-plugin-qa "feature $slug" "coverage checked, no build registered" \
        "/register-build $slug <build-id>" "$plan"
    elif ! grep -qs '"field":"surfaces"' "$qa/qa-ledger/scopes/feature/$slug.jsonl"; then
      emit ono-plugin-qa "feature $slug" "build registered, QA scope not set" \
        "your step — /set-qa-scope $slug" "$plan"
    elif ! grep -ls "\"scope\":\"feature:$slug\"" "$qa"/qa-ledger/runs/functional-*.jsonl 2>/dev/null \
           | xargs grep -ls '"kind":"run.closed"' 2>/dev/null | grep -q .; then
      emit ono-plugin-qa "feature $slug" "scope set, functional run not finished" \
        "/record-execution $slug (smoke first if the build has none)" "$plan"
    else
      emit ono-plugin-qa "feature $slug" "testing in progress${verdict:+, last readiness $verdict}" \
        "/qa-readiness $slug — it lists what still blocks sign-off" "$plan"
    fi
  done
}

# The ono-plugin-qa test-plan header: the first ```yaml block anywhere in the file.
fm_fence_anywhere() {
  awk '{ sub(/\r$/, "") } /^```ya?ml[ \t]*$/ { on = 1; next } on { if (/^```/) exit; print }' "$1" 2>/dev/null
}

dev_features
dev_bugs
inspector
ono_qa

[ "$COUNT" -gt 0 ] || exit 0
printf '%s' "$OUT" | head -n "$MAX"
[ "$COUNT" -gt "$MAX" ] && echo "- … and $((COUNT - MAX)) more (raise PG_RESUME_MAX to list them)"
exit 0
