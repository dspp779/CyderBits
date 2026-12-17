#!/usr/bin/env bash
# Agent skills: .claude/skills links to .agents/skills so Claude Code loads the
# same skills as other agents, and each skill has a matching name and an
# English description (agent guides are English).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tests/assert.sh"

assert test -L "$ROOT/.claude/skills"
assert_eq "$(readlink "$ROOT/.claude/skills")" "../.agents/skills" ".claude/skills is a relative link to .agents/skills"

count=0
for skill in "$ROOT"/.agents/skills/*/SKILL.md; do
  dir="$(basename "$(dirname "$skill")")"
  assert test -e "$ROOT/.claude/skills/$dir/SKILL.md"
  python3 -I - "$skill" "$dir" <<'PY'
import re, sys
path, folder = sys.argv[1], sys.argv[2]
text = open(path, encoding="utf-8").read()
m = re.match(r"---\n(.*?)\n---\n", text, re.S)
if not m:
    sys.exit(f"{path}: no front matter")
front = m.group(1)
name = re.search(r"^name:\s*(\S+)", front, re.M)
if not name or name.group(1) != folder:
    sys.exit(f"{path}: name does not match folder {folder}")
desc = front.split("description:", 1)[1] if "description:" in front else ""
if not desc.strip():
    sys.exit(f"{path}: no description")
if re.search(r"[　-鿿＀-￯]", desc):
    sys.exit(f"{path}: description is not English")
PY
  count=$((count + 1))
done
assert test "$count" -gt 0
echo "ok: $count skills linked for Claude Code"
