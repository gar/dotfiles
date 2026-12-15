#!/bin/bash
# PostToolUse hook (Edit|Write|MultiEdit): runs Vale (ai-tells) on markdown
# files Claude writes. Exit 2 sends the findings back to Claude.
# Reports only findings on lines this tool call wrote, so old findings
# elsewhere in the file don't flood Claude with work it wasn't asked to do.
command -v vale >/dev/null 2>&1 || exit 0

input=$(cat)
file=$(jq -r '.tool_input.file_path // empty' <<<"$input")
case $file in *.md) ;; *) exit 0 ;; esac
[ -f "$file" ] || exit 0

# cd so Vale also finds a project .vale.ini above the file
json=$(cd "$(dirname "$file")" && vale --output=JSON "$file" 2>/dev/null)
[ -n "$json" ] && [ "$json" != "{}" ] || exit 0

out=$(python3 -I - "$input" "$json" <<'PY'
import json, sys

hook, alerts = json.loads(sys.argv[1]), json.loads(sys.argv[2])
inp = hook["tool_input"]
text = open(inp["file_path"]).read()

# 1-based line numbers of the text this call wrote. Write: the whole file.
lines = None
if hook.get("tool_name") != "Write":
    news = [inp.get("new_string", "")] + [e.get("new_string", "") for e in inp.get("edits", [])]
    lines = set()
    for new in filter(None, news):
        start = text.find(new)
        while start != -1:
            first = text.count("\n", 0, start) + 1
            lines.update(range(first, first + new.count("\n") + 1))
            start = text.find(new, start + 1)

for a in next(iter(alerts.values()), []):
    if lines is None or a["Line"] in lines:
        print(f'{a["Line"]}:{a["Span"][0]}:{a["Check"]}:{a["Message"]}')
PY
)
[ -n "$out" ] || exit 0

cat >&2 <<MSG
Vale (ai-tells) found AI writing tells in text you wrote in $file.
Fix them. If a finding is wrong for this text, say so instead of rewording.
$out
MSG
exit 2
