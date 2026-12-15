#!/bin/bash
# Stop hook: runs Vale (ai-tells) on Claude's final reply. If should_block
# says yes, Claude must write the reply again with the tells fixed.
# On the second stop stop_hook_active is true, so this runs once per reply.
command -v vale >/dev/null 2>&1 || exit 0

input=$(cat)
[ "$(jq -r '.stop_hook_active' <<<"$input")" = true ] && exit 0

reply=$(jq -r '.last_assistant_message // empty' <<<"$input")
if [ -z "$reply" ]; then
  # Text blocks from assistant entries after the last user entry
  # (a prompt or a tool result): the reply the user sees last.
  reply=$(jq -rs '
    [.[] | select((.type == "user" or .type == "assistant") and (.isSidechain | not))]
    | ((map(.type) | indices("user") | last) // -1) as $i
    | .[($i + 1):]
    | map(.message.content[]? | select(.type == "text") | .text)
    | join("\n\n")' "$(jq -r '.transcript_path' <<<"$input")")
fi
[ -n "$reply" ] || exit 0

cwd=$(jq -r '.cwd // empty' <<<"$input")
findings=$(cd "${cwd:-$HOME}" 2>/dev/null || true; vale --no-wrap --output=line --ext=.md <<<"$reply" 2>/dev/null)

# Decides whether the findings justify a rewrite (10-20 s for a long reply).
# $1: Vale's line output, one "stdin.md:LINE:COL:RULE:MESSAGE" per finding.
# ColonUsage is ignored: it fires on "**Label:** Text" and STE has no such
# rule. The hard bans in CLAUDE.md always block. Other tells block at 3+.
should_block() {
  local rules
  rules=$(cut -d: -f4 <<<"$1" | sed 's/^ai-tells\.//' | grep -vx 'ColonUsage')
  [ -n "$rules" ] || return 1
  grep -qxE 'EmDashUsage|SemicolonUsage|SycophancyMarkers|ClosingPleasantries' <<<"$rules" && return 0
  [ "$(grep -c . <<<"$rules")" -ge 3 ]
}

should_block "$findings" || exit 0

jq -n --arg f "$findings" '{
  decision: "block",
  reason: ("Vale (ai-tells) found AI writing tells in your last reply:\n" + $f +
    "\n\nWrite the reply again with these fixed. Give only the corrected reply, with no preamble about the check. If a finding is wrong for that text, keep the text.")
}'
