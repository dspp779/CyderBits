#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tests/assert.sh"
TEST_DIR="$(mktemp -d /private/tmp/cy-library-ui.XXXXXX)"
trap '[[ $? -eq 0 ]] || show_app_log "$TEST_DIR/support"; rm -rf "$TEST_DIR"' EXIT
cp "$ROOT/tests/fixtures/cyder_library_loader_harness.swift" "$TEST_DIR/main.swift"
python3 - "$ROOT" "$TEST_DIR" <<'PY'
import pathlib,re,subprocess,sys
root,tmp=map(pathlib.Path,sys.argv[1:])
source=(root/'scripts/create-cyder-app.sh').read_text()
files=list(dict.fromkeys(re.findall(r'\$SCRIPT_DIR/([^"\s]+\.swift)',source)))
files=[str(root/'scripts'/f) for f in files if f != 'cyder_app_main.swift']
subprocess.run(['swiftc','-module-cache-path',str(tmp/'cache')]+files+[str(root/'tests/lib/quiet_windows.swift'),str(tmp/'main.swift'),'-o',str(tmp/'test')],check=True)
PY
CYDER_SUPPORT="$TEST_DIR/support" CYDER_RUNTIME_ROOT="$TEST_DIR/runtime" "$TEST_DIR/test" "$TEST_DIR/state"
test -f "$TEST_DIR/state/ui-completed"
