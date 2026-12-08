#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMP="$(mktemp -d /private/tmp/cyder-graphics-runtime.XXXXXX)"
VOLUME=""; SLEEPERS=()
cleanup() {
  for pid in "${SLEEPERS[@]+"${SLEEPERS[@]}"}"; do kill "$pid" 2>/dev/null || true; done
  [[ -z "$VOLUME" ]] || hdiutil detach -force "$VOLUME" -quiet 2>/dev/null || true
  chmod -R u+rwx "$TEMP" 2>/dev/null || true # a failed namespace fixture may leave a 000 directory
  rm -rf "$TEMP"
}
trap cleanup EXIT
cat >"$TEMP/main.swift" <<'SWIFT'
import Foundation
import Darwin
// Test-only modes: the namespace proof alone, and the real inventory with an injected namespace root.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--namespace-state" {
    let result = CyderGraphicsRuntime.wineServersState(root: CommandLine.arguments[2])
    print(result.reason.isEmpty ? "\(result.state)" : "\(result.state) \(result.reason)"); exit(0)
}
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--probe-namespace-root" {
    DispatchQueue.global().async {
        let root = CommandLine.arguments[2]
        let result = CyderGraphicsRuntime.probeWithEvidence(engines: "/nonexistent-engines",
            readServers: { CyderGraphicsRuntime.wineServersState(root: root) })
        print("state=\(result.state)"); result.evidence.forEach { print($0) }
        exit(0)
    }
    dispatchMain()
}
if CommandLine.arguments.count > 1 {
    DispatchQueue.global().async { exit(CyderGraphicsRuntime.run(arguments: CommandLine.arguments)) }
    dispatchMain()
}
func check(_ value: @autoclosure () -> Bool) { if !value() { fatalError("graphics runtime evidence failed") } }
DispatchQueue.global().async {
    typealias G = CyderGraphicsRuntime
    func failure(_ reason: String) -> String {
        G.failureSummary(status: 75, output: "diagnostic preamble\n{\"status\":\"deferred\",\"reason\":\"\(reason)\"}\ndiagnostic trailer")
    }
    check(failure("publisher_unverified").contains("發行者"))
    check(!failure("publisher_unverified").contains("關閉 Windows"))
    check(G.failureSummary(status: 75, output: "preamble\r\n{\"status\":\"deferred\",\"reason\":\"publisher_unverified\"}\r\ntrailer").contains("發行者"))
    check(failure("system_signature_verifier_unavailable").contains("驗證服務"))
    check(failure("windows_busy_retry_when_idle").contains("關閉 Windows"))
    check(!failure("process_inventory_unknown").contains("關閉 Windows"))
    check(G.failureSummary(status: 75, output: "invalid").contains("診斷記錄"))
    check(G.failureSummary(status: 1, output: "").contains("發生問題"))
    print("PASS: preparation distinguishes publisher, verifier, busy and unknown failures")
    let engine = "/runtime/Engines", uid = getuid()
    func entry(_ image: String?, gone: Bool = false, user: uid_t? = nil) -> G.Entry {
        .init(pid: 123, uid: user ?? uid, image: image, gone: gone)
    }
    check(G.classify(nil, engines: engine) == .unknown)
    check(G.classify([entry(nil)], engines: engine) == .unknown)
    check(G.classify([entry(nil, gone: true)], engines: engine) == .idle)
    check(G.classify([entry(nil, user: uid + 1)], engines: engine) == .idle)
    check(G.classify([entry("/Applications/Browser")], engines: engine) == .idle)
    for path in [engine + "/a/bin/wine", "/other/wineserver", "/games/MapleStory.exe", "/other/wine64-preloader"] {
        check(G.classify([entry(path)], engines: engine) == .busy)
    }
    var samples: [[G.Entry]?] = [[], nil]
    check(G.probe(engines: engine, read: { samples.removeFirst() }, pause: {}, readServers: { fatalError("a failed inventory is never cleared") }) == .unknown)
    samples = [[], [entry("/other/wine")]]
    check(G.probe(engines: engine, read: { samples.removeFirst() }, pause: {}) == .busy)
    print("PASS: busy, incomplete inventory, foreign UID, zombie and race evidence")
    var unreadable = G.Entry(pid: 41, uid: uid, image: nil, gone: false); unreadable.name = "bin"; unreadable.pathError = ESRCH
    var noInfo = G.Entry(pid: 42, uid: uid, image: nil, gone: false); noInfo.name = "x"; noInfo.infoError = EPERM
    check(G.evaluate(nil, engines: engine) == (.unknown, ["inventory_unavailable"]))
    check(G.evaluate([unreadable, noInfo], engines: engine) ==
          (.unknown, ["pid=41 name=bin path_errno=3 image_unreadable", "pid=42 name=x info_errno=1 image_unreadable"]))
    check(G.evaluate([unreadable, entry("/other/wine")], engines: engine) == (.busy, []))
    check(G.evaluate([entry("/Applications/Browser")], engines: engine) == (.idle, []))
    check(G.evaluate(Array(repeating: unreadable, count: 20), engines: engine).evidence.count == 8)
    var foreignPrefix = unreadable; foreignPrefix.signedOtherPublisherWithMissingImage = true
    check(G.evaluate([foreignPrefix], engines: engine).evidence == ["pid=41 name=bin path_errno=3 target_prefix_unknown"])
    let odd: [UInt8] = Array("a/b\"c d".utf8) + [0, 65]
    check(odd.withUnsafeBytes { G.evidenceName($0) } == "a_b_c_d")
    check([UInt8](repeating: 0, count: 4).withUnsafeBytes { G.evidenceName($0) } == "?")
    print("PASS: unknown names each blocking PID with kernel short name and errno only, bounded to 8 lines")
    // Clearing by the no-wineserver proof: only per-process gaps, never a failed inventory.
    var calls = 0
    func cleared(_ entries: [G.Entry]?, servers: (state: G.State, reason: String)) -> (state: G.State, evidence: [String]) {
        G.probeWithEvidence(engines: engine, read: { entries }, pause: {}, readServers: { calls += 1; return servers })
    }
    check(cleared([unreadable, noInfo], servers: (.idle, "")) ==
          (.idle, ["pid=41 name=bin path_errno=3 image_unreadable no_live_wineserver", "pid=42 name=x info_errno=1 image_unreadable no_live_wineserver"]))
    check(cleared([unreadable], servers: (.busy, "wineserver_alive")) == (.busy, []))
    check(cleared([unreadable], servers: (.unknown, "namespace_lock_unreadable")) ==
          (.unknown, ["pid=41 name=bin path_errno=3 image_unreadable", "namespace namespace_lock_unreadable"]))
    calls = 0; check(cleared(nil, servers: (.idle, "")) == (.unknown, ["inventory_unavailable"])); check(calls == 0)
    calls = 0; check(cleared([entry("/Applications/Browser")], servers: (.busy, "")) == (.idle, [])); check(calls == 0)
    calls = 0; check(cleared([unreadable, entry("/other/wine")], servers: (.idle, "")) == (.busy, [])); check(calls == 0)
    var serverStates: [(state: G.State, reason: String)] = [(.idle, ""), (.busy, "wineserver_alive")]
    check(G.probeWithEvidence(engines: engine, read: { [unreadable] }, pause: {}, readServers: { serverStates.removeFirst() }) == (.busy, []))
    print("PASS: unreadable processes clear only with no live wineserver in both samples; failed inventory and busy images never consult it")
    let birth = G.Identity(pid: 123, uid: uid, seconds: 100, micros: 200)
    let foreign = G.CodeIdentity(flags: 1, team: "ABCDEFGHIJ", cdHash: [UInt8](repeating: 7, count: 20))
    func excludes(_ error: Int32 = ENOENT, code: G.CodeIdentity? = foreign, after: G.Identity? = birth) -> Bool {
        G.unrelatedMissingImage(pid: 123, before: birth, pathError: error, readIdentity: { _ in after }, readCode: { _ in code })
    }
    check(excludes())
    for error in [EACCES, EPERM, ESRCH, EIO, 0] { check(!excludes(error)) }
    check(!excludes(code: nil))
    check(!excludes(after: nil))
    check(!excludes(after: .init(pid: 123, uid: uid, seconds: 101, micros: 200)))
    check(!excludes(after: .init(pid: 123, uid: uid + 1, seconds: 100, micros: 200)))
    for flags: UInt32 in [0, 3, 0x10000001] {
        check(!excludes(code: .init(flags: flags, team: foreign.team, cdHash: foreign.cdHash)))
    }
    for team in [G.enginePublisherTeam, "", "SHORT"] {
        check(!excludes(code: .init(flags: 1, team: team, cdHash: foreign.cdHash)))
    }
    check(!excludes(code: .init(flags: 1, team: foreign.team, cdHash: [])))
    check(!excludes(code: .init(flags: 1, team: foreign.team, cdHash: [UInt8](repeating: 0, count: 20))))
    var codes: [G.CodeIdentity?] = [foreign, .init(flags: 1, team: foreign.team, cdHash: [UInt8](repeating: 8, count: 20))]
    check(!G.unrelatedMissingImage(pid: 123, before: birth, pathError: ENOENT, readIdentity: { _ in birth }, readCode: { _ in codes.removeFirst() }))
    codes = [foreign, .init(flags: 3, team: foreign.team, cdHash: foreign.cdHash)]
    check(!G.unrelatedMissingImage(pid: 123, before: birth, pathError: ENOENT, readIdentity: { _ in birth }, readCode: { _ in codes.removeFirst() }))
    var births: [G.Identity?] = [birth, birth, .init(pid: 123, uid: uid, seconds: 999, micros: 0)]
    check(!G.unrelatedMissingImage(pid: 123, before: birth, pathError: ENOENT, readIdentity: { _ in births.removeFirst() }, readCode: { _ in foreign }))
    let teamBlob: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 19] + Array("ABCDEFGHIJ".utf8) + [0]
    check(G.parseTeam(teamBlob) == "ABCDEFGHIJ")
    for size in 0..<teamBlob.count { check(G.parseTeam(Array(teamBlob.prefix(size))) == nil) }
    var bad = teamBlob; bad[7] = 255; check(G.parseTeam(bad) == nil)
    bad = teamBlob; bad[18] = 65; check(G.parseTeam(bad) == nil)
    bad = teamBlob; bad[10] = 0; check(G.parseTeam(bad) == nil)
    print("PASS: ENOENT-only kernel code proof, API/format failures, same Team, invalid/ad-hoc/debugged code, PID/birth/CDHash/status races remain unknown")
    let excluded = G.Entry(pid: 123, uid: uid, image: nil, gone: false, signedOtherPublisherWithMissingImage: true)
    check(G.classify([excluded], engines: engine) == .unknown)
    check(G.classify([excluded], engines: engine, targetPrefix: .idle) == .idle)
    check(G.classify([excluded], engines: engine, targetPrefix: .busy) == .busy)
    check(G.classify([excluded], engines: engine, targetPrefix: .unknown) == .unknown)
    check(G.classify([excluded, entry(nil)], engines: engine, targetPrefix: .idle) == .unknown)
    check(G.classify([excluded, entry("/other/wine")], engines: engine, targetPrefix: .idle) == .busy)
    var prefixStates: [G.State] = [.idle, .busy]
    check(G.probe(engines: engine, prefix: "/prefix", server: "/engine/bin/wineserver", read: { [excluded] }, pause: {}, readPrefix: { _, _ in prefixStates.removeFirst() }) == .busy)
    prefixStates = [.idle, .unknown]
    check(G.probe(engines: engine, prefix: "/prefix", server: "/engine/bin/wineserver", read: { [excluded] }, pause: {}, readPrefix: { _, _ in prefixStates.removeFirst() }, readServers: { (.unknown, "namespace_test") }) == .unknown)
    prefixStates = [.idle, .unknown]
    check(G.probe(engines: engine, prefix: "/prefix", server: "/engine/bin/wineserver", read: { [excluded] }, pause: {}, readPrefix: { _, _ in prefixStates.removeFirst() }, readServers: { (.idle, "") }) == .idle)
    check(G.prefixState(prefix: nil, server: nil) == .unknown)
    let testRoot = ProcessInfo.processInfo.environment["CYDER_GRAPHICS_TEST_ROOT"]!
    check(G.prefixState(prefix: testRoot + "/missing-prefix", server: "/usr/bin/true") == .idle)
    let filePrefix = testRoot + "/not-a-prefix"
    try! Data().write(to: URL(fileURLWithPath: filePrefix))
    check(G.prefixState(prefix: filePrefix, server: "/usr/bin/true") == .unknown)
    print("PASS: exclusion also requires target prefix idle; busy/shared-prefix, unknown namespace and second-snapshot changes still defer")
    exit(0)
}
dispatchMain()
SWIFT
swiftc -module-cache-path "$TEMP/cache" "$ROOT/scripts/cyder_execution_owner.swift" "$ROOT/scripts/cyder_execution_phase.swift" \
  "$ROOT/scripts/cyder_lifecycle.swift" "$ROOT/scripts/cyder_environment_probe.swift" \
  "$ROOT/scripts/cyder_graphics_runtime.swift" "$TEMP/main.swift" -o "$TEMP/test"
CYDER_GRAPHICS_TEST_ROOT="$TEMP" "$TEMP/test"
mkdir -p "$TEMP/resources/ogom-scripts" "$TEMP/owners" "$TEMP/runtime" "$TEMP/prefix"
chmod 700 "$TEMP/owners"
cat >"$TEMP/resources/ogom-scripts/cyder-graphics-update.rb" <<'RUBY'
abort 'global scope missing' unless ENV['CYDER_EXECUTION_RUNTIME_MUTATION'] == '1'
puts 'PASS: standalone update executes inside native global barrier'
RUBY
"$TEMP/test" --graphics-update-guard "$TEMP/owners" "$TEMP/resources" "$TEMP/runtime" "$TEMP/runtime/Engines/wine" "$TEMP/prefix"

# Wineserver namespace fixtures: real locks and sockets in an injected root, never /private/tmp/.wine-UID.
/usr/bin/python3 - "$TEMP/test" "$TEMP" <<'PYNS'
import fcntl,os,shutil,socket,subprocess,sys
exe,root=sys.argv[1],sys.argv[2]+'/ns'
def state():
    return subprocess.run([exe,'--namespace-state',root],capture_output=True,text=True,check=True).stdout.strip()
def server(name):
    d=os.path.join(root,name); os.makedirs(d); os.chmod(d,0o700); return d
assert state()=='idle', state()                                   # no namespace root at all
os.makedirs(root); os.chmod(root,0o700); assert state()=='idle'     # empty root
d=server('server-1-2'); open(d+'/lock','w').close(); assert state()=='idle'   # crash leftover: unheld lock
s=socket.socket(socket.AF_UNIX); s.bind(d+'/socket'); s.close()
assert state()=='idle', state()                                   # stale socket file: connection refused
holder=subprocess.Popen(['/usr/bin/python3','-c','import fcntl,sys,time;f=open(sys.argv[1],"r+");fcntl.lockf(f,fcntl.LOCK_EX,1,0);print(1,flush=True);time.sleep(30)',d+'/lock'],stdout=subprocess.PIPE)
holder.stdout.readline()
assert state()=='busy wineserver_alive', state()                  # held lock = live server
holder.kill(); holder.wait()
assert state()=='idle', state()                                   # SIGKILLed holder releases the lock
os.unlink(d+'/socket'); s=socket.socket(socket.AF_UNIX); s.bind(d+'/socket'); s.listen(1)
assert state()=='busy wineserver_alive', state()                  # listening socket without lock
s.close(); os.unlink(d+'/socket')
os.chmod(d,0o755); assert state()=='unknown namespace_invalid', state(); os.chmod(d,0o700)
os.unlink(d+'/lock'); os.mkdir(d+'/lock'); assert state().startswith('unknown namespace_lock'), state(); os.rmdir(d+'/lock')
os.chmod(root,0o000); assert state()=='unknown namespace_root_unreadable', state(); os.chmod(root,0o700)
os.chmod(root,0o755); assert state()=='unknown namespace_root_invalid', state(); os.chmod(root,0o700)   # Wine requires 0700
shutil.rmtree(root); open(root,'w').close(); assert state()=='unknown namespace_root_invalid', state(); os.unlink(root)
print('PASS: namespace proof: no root, empty, crash leftovers and killed holders are idle; held lock or listening socket is busy; unreadable or invalid is unknown')
PYNS
# Real kernel: live processes whose image path no longer resolves. Other processes on this Mac may
# also block the probe (or a running game makes it busy), so assert only on the evidence for ours.
expect_unreadable() { # label pid errno: blocks while a wineserver may live, clears once none can
  local output
  output="$("$TEMP/test" --probe-namespace-root "$TEMP/ns-unreadable")"
  if [[ "$(head -1 <<<"$output")" == "state=busy" ]]; then echo "SKIP: $1: Mac is busy with Wine"; return; fi
  [[ "$(head -1 <<<"$output")" == "state=unknown" ]] || { echo "FAIL: $1: unreadable namespace root did not keep unknown"; echo "$output"; exit 1; }
  grep -qx "pid=$2 name=sleeper path_errno=$3 image_unreadable" <<<"$output" || { echo "FAIL: $1: missing evidence for $2"; echo "$output"; exit 1; }
  output="$("$TEMP/test" --probe-namespace-root "$TEMP/ns-absent")"
  [[ "$(head -1 <<<"$output")" == "state=idle" ]] || { echo "FAIL: $1: no wineserver did not clear"; echo "$output"; exit 1; }
  grep -qx "pid=$2 name=sleeper path_errno=$3 image_unreadable no_live_wineserver" <<<"$output" || { echo "FAIL: $1: cleared line missing"; echo "$output"; exit 1; }
  echo "PASS: $1 (path errno $3) blocks while a wineserver may live and is cleared, by name, once none can"
}
: >"$TEMP/ns-unreadable" # a namespace root that is not a directory: the proof is unavailable
if command -v clang >/dev/null; then
  printf '#include <unistd.h>\nint main(void){sleep(30);return 0;}\n' >"$TEMP/sleeper.c"
  clang -o "$TEMP/sleeper" "$TEMP/sleeper.c"
  # Install directory removed while running (brew cleanup, app updater): ENOENT.
  mkdir -p "$TEMP/keg/bin"; cp "$TEMP/sleeper" "$TEMP/keg/bin/sleeper"
  "$TEMP/keg/bin/sleeper" & LAST=$!; SLEEPERS+=("$LAST"); sleep 0.3; rm -rf "$TEMP/keg"
  expect_unreadable "ad-hoc process whose install directory was removed" "$LAST" 2
  # Ruby updater + real helper binary end to end (merged stdout/stderr, exit 10, cleared lines),
  # against this Mac's real wineserver namespace.
  mkdir -p "$TEMP/app/MacOS" "$TEMP/app/Resources"; cp "$TEMP/test" "$TEMP/app/MacOS/CyderSwift"
  VERDICT="$(/usr/bin/ruby -e '
    require ARGV[0] + "/scripts/cyder-graphics-update"
    u = CyderGraphicsUpdate.new(resources: ARGV[1] + "/app/Resources", runtime: ARGV[1] + "/rt",
                                engine: ARGV[1] + "/rt/Engines/wine", prefix: ARGV[1] + "/no-prefix")
    print u.probe' "$ROOT" "$TEMP" 2>"$TEMP/ruby-probe.err")"
  case "$VERDICT" in
    idle) grep -q "cleared, no wineserver is live: .*pid=$LAST name=sleeper path_errno=2 image_unreadable no_live_wineserver" "$TEMP/ruby-probe.err" ||
            { echo "FAIL: Ruby probe idle without logging the cleared process"; cat "$TEMP/ruby-probe.err"; exit 1; }
          echo "PASS: Ruby updater reads the real helper: cleared process logged, verdict idle" ;;
    busy) echo "SKIP: Ruby/helper end-to-end: Mac is busy with Wine" ;;
    *) echo "SKIP: Ruby/helper end-to-end: this Mac's wineserver namespace is not provable ($VERDICT)"
       "$TEMP/test" --namespace-state "/private/tmp/.wine-$(id -u)" ;;
  esac
  if command -v hdiutil >/dev/null; then
    # Volume force-ejected (DMG, external or network disk): ESRCH, and csops also loses CDHash/Team.
    hdiutil create -size 8m -fs HFS+ -volname cyder-probe-test "$TEMP/vol.dmg" -quiet
    VOLUME="$(hdiutil attach "$TEMP/vol.dmg" -nobrowse -mountrandom "$TEMP" 2>/dev/null | awk -F'\t' 'NF>2 && $NF ~ /^\// {print $NF}')"
    if [[ -n "$VOLUME" ]]; then
      cp "$TEMP/sleeper" "$VOLUME/sleeper"
      "$VOLUME/sleeper" & LAST=$!; SLEEPERS+=("$LAST"); sleep 0.3
      hdiutil detach -force "$VOLUME" -quiet; VOLUME=""
      expect_unreadable "ad-hoc process on a force-ejected volume" "$LAST" 3
    else
      echo "SKIP: could not attach a disk image for the ejected-volume check"
    fi
  fi
  for pid in "${SLEEPERS[@]}"; do kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; done; SLEEPERS=()
else
  echo "SKIP: clang unavailable for the unreadable-image checks"
fi

/usr/bin/python3 - "$TEMP/test" "$TEMP" <<'PYGUARD'
import fcntl,os,pathlib,subprocess,sys
exe,root=sys.argv[1],pathlib.Path(sys.argv[2])
lock=root/'owners/all-environments.lock'
for mode in [fcntl.LOCK_EX,fcntl.LOCK_SH]:
 with lock.open('a') as f:
  os.chmod(lock,0o600);fcntl.flock(f,mode|fcntl.LOCK_NB)
  result=subprocess.run([exe,'--graphics-update-guard',str(root/'owners'),str(root/'resources'),str(root/'runtime'),str(root/'runtime/Engines/wine'),str(root/'prefix')],capture_output=True)
  assert result.returncode==75 and not result.stdout, (result.returncode,result.stdout)
print('PASS: another native global owner defers graphics without executing the mutation')
PYGUARD
