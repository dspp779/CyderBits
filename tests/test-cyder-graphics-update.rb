#!/usr/bin/ruby
require 'minitest/autorun'
require_relative '../scripts/cyder-graphics-update'
class GraphicsUpdateTest < Minitest::Test
  C = CyderIntegrity
  def setup
    @temp = File.realpath(Dir.mktmpdir('cyder-update-'))
    @runtime = File.join(@temp, 'runtime'); @engine = File.join(@runtime, 'Engines/wine')
    @prefix = File.join(@temp, 'prefix'); @resources = File.join(@temp, 'resources')
    FileUtils.mkdir_p([File.join(@engine, 'lib'), File.join(@prefix, 'drive_c/windows/system32'), File.join(@prefix, 'drive_c/windows/syswow64'), File.join(@resources, 'graphics')])
    File.write(File.join(@prefix, 'user.reg'), 'settings remain unchanged')
    @payload = File.join(@temp, 'payload'); FileUtils.mkdir_p(@payload)
    configure('A')
  end
  def teardown; FileUtils.remove_entry(@temp); end
  def configure(label, policy = 'policy-v2')
    files = {'x86_64-unix/winemetal.so' => 'native ' + label,
      'x86_64-windows/winemetal.dll' => '64 ' + label, 'i386-windows/winemetal.dll' => '32 ' + label, 'version' => 'dxmt v0.80'}
    rows = files.map do |relative, bytes|
      path = File.join(@payload, relative); FileUtils.mkdir_p(File.dirname(path)); File.write(path, bytes)
      {'path' => relative, 'kind' => 'file', 'format' => 'data', 'architectures' => [], 'signature' => 'not-required',
        'size' => bytes.bytesize, 'sha256' => Digest::SHA256.hexdigest(bytes), 'critical' => true}
    end
    archive = File.join(@resources, 'graphics/dxmt-test.tar.zst'); File.write(archive, label)
    @manifest = {'schemaVersion' => 1, 'source' => {'component' => 'dxmt', 'version' => '0.80-cyder.1', 'displayVersion' => '0.80',
      'archive' => File.basename(archive), 'archiveSHA256' => Digest::SHA256.file(archive).hexdigest,
      'installKey' => '0.80-' + Digest::SHA256.hexdigest(label + policy), 'signaturePolicy' => policy}, 'files' => rows}
  end
  def updater(probe: -> { :idle }, extract: nil, fault: nil, trusted: true)
    extract ||= lambda { |_, target| FileUtils.cp_r(@payload, File.join(target, 'dxmt')) }
    CyderGraphicsUpdate.new(resources: @resources, runtime: @runtime, engine: @engine, prefix: @prefix,
      manifest: trusted ? @manifest : nil, probe: probe, extract: extract, fault: fault)
  end
  def apply(**args); updater(**args).apply; end
  def current; File.realpath(File.join(@runtime, 'graphics/current-dxmt')); end
  def bytes; File.read(File.join(@prefix, 'drive_c/windows/system32/winemetal.dll')); end
  def snapshot
    Dir.glob(@runtime + '/**/*', File::FNM_DOTMATCH).sort.map do |p|
      next if ['.', '..'].include?(File.basename(p))
      s=File.lstat(p); [p, s.mode, s.mtime, s.ctime, s.symlink? ? File.readlink(p) : s.file? ? (File.readable?(p) ? Digest::SHA256.file(p).hexdigest : 'unreadable') : nil]
    end.compact
  end
  def assert_settings; assert_equal 'settings remain unchanged', File.read(File.join(@prefix, 'user.reg')); end
  def test_first_install_and_repeated_noop_even_when_busy
    first = apply; assert_equal 'ok', first['status']; assert first['changed']; assert_equal '0.80', first['version']
    root = current; before = snapshot
    second = apply(probe: -> { :busy }, extract: ->(*) { flunk 'no extraction for a healthy current install' })
    assert_equal false, second['changed']; assert_equal root, current; assert_equal before, snapshot; assert_settings
  end
  def test_same_version_content_or_policy_update_uses_new_immutable_object
    assert_equal 'ok', apply['status']; old = current
    configure('B'); assert_equal 'ok', apply['status']; second = current
    refute_equal old, second; assert File.directory?(old); assert_equal 'native A', File.read(File.join(old, 'x86_64-unix/winemetal.so'))
    assert_equal '64 B', bytes
    stamp=File.stat(File.join(@prefix,'drive_c/windows/system32/winemetal.dll')).mtime
    configure('B', 'policy-v3'); assert_equal 'ok', apply['status']; assert_equal stamp,File.stat(File.join(@prefix,'drive_c/windows/system32/winemetal.dll')).mtime; refute_equal second, current; assert File.directory?(second); assert_settings
  end
  def test_retired_cyder_revision_install_moves_to_upstream_version_without_downgrade
    # Installed by 0.14.0 as 0.80-cyder.2; the next app ships the same code as plain 0.80.
    configure('A'); @manifest['source']['version'] = '0.80-cyder.2'
    assert_equal 'ok', apply['status']; old = current
    configure('A2'); @manifest['source']['version'] = '0.80'
    result = apply
    assert_equal 'ok', result['status']; assert result['changed']; assert_equal '0.80', result['version']
    refute_equal old, current; assert File.directory?(old); assert_settings
    again = apply(probe: -> { :busy }, extract: ->(*) { flunk 'no re-extraction once migrated' })
    assert_equal false, again['changed']
  end
  def test_busy_and_unknown_never_change_current_install
    apply; old = current; configure('B'); before=snapshot
    [:busy, :unknown].each do |state|
      result=apply(probe: -> { state }); assert_equal 'deferred', result['status']; assert_equal old,current; assert_equal before,snapshot
    end
    assert_settings
  end
  def test_unknown_probe_reports_bounded_helper_evidence_without_mutation
    text = "cyder-graphics-v1 unknown pid=41 name=bin path_errno=3 image_unreadable\nnoise /Users/me/secret\n" +
      "cyder-graphics-v1 unknown pid=42 name=a/b\"c info_errno=1 image_unreadable\n"
    assert_equal 'pid=41 name=bin path_errno=3 image_unreadable; pid=42 name=a_b_c info_errno=1 image_unreadable',
      CyderGraphicsUpdate.unknown_evidence(text)
    assert_nil CyderGraphicsUpdate.unknown_evidence("cyder-graphics-v1 idle\n")
    assert_equal 9, CyderGraphicsUpdate.unknown_evidence("cyder-graphics-v1 unknown pid=1\n" * 20).split('; ').size
    apply; old = current; configure('B'); before = snapshot
    update = updater
    update.instance_variable_set(:@probe_input, nil)
    update.define_singleton_method(:probe) { @probe_evidence = 'pid=41 name=bin path_errno=3 image_unreadable'; :unknown }
    result = update.apply
    assert_equal ['deferred', 'process_inventory_unknown', 'pid=41 name=bin path_errno=3 image_unreadable'],
      result.values_at('status', 'reason', 'evidence')
    assert result.values.all?(String), 'Swift failureSummary parses deferred lines as [String: String]'
    assert_equal old, current; assert_equal before, snapshot
    update.define_singleton_method(:probe) { :busy }
    refute update.apply.key?('evidence'), 'evidence from an earlier probe must not leak into a later result'
  end
  def test_installed_verification_unknown_never_writes
    apply; before=snapshot; update=updater
    update.stub(:scan, {'status'=>'unknown'}) { assert_equal 'installed_verification_unknown', update.apply['reason'] }
    assert_equal before,snapshot
  end
  def test_missing_or_untrusted_manifest_never_mutates
    before=snapshot
    assert_equal 'deferred', apply(trusted: false)['status']; assert_equal before,snapshot
  end
  def test_publisher_and_verifier_failures_preserve_specific_reason_without_mutation
    before = snapshot
    %w[publisher_unverified system_signature_verifier_unavailable].each do |reason|
      C.stub(:bundle_trust, ->(*) { raise C::Unknown, reason }) do
        assert_equal({'status' => 'deferred', 'reason' => reason}, apply(trusted: false))
      end
      assert_equal before, snapshot
    end
    C.stub(:bundle_trust, ->(*) { raise C::Unknown, '/private/unexpected/detail' }) do
      assert_equal 'verification_or_io_unknown', apply(trusted: false)['reason']
    end
    assert_equal before, snapshot
  end
  def test_bad_candidate_keeps_old_files_and_registry
    apply; old=current; configure('B')
    result=apply(extract: lambda { |_, target| FileUtils.cp_r(@payload,File.join(target,'dxmt')); File.write(File.join(target,'dxmt/x86_64-unix/winemetal.so'),'corrupt') })
    assert_equal 'candidate_verification_failed', result['reason']; assert_equal old,current; assert_equal '64 A',bytes; assert_settings
  end
  def test_running_process_appears_before_commit_then_retry_succeeds
    apply; old=current; configure('B'); states=[:idle,:idle,:busy]
    assert_equal 'windows_busy_retry_when_idle', apply(probe: -> { states.shift || :busy })['reason']
    assert_equal old,current; assert_equal '64 A',bytes
    assert_equal 'ok',apply['status']; assert_equal '64 B',bytes
  end
  def test_known_corruption_is_replaced_without_overwriting_old_object
    apply; old=current; File.write(File.join(old,'x86_64-unix/winemetal.so'),'bad')
    assert_equal 'ok',apply['status']; refute_equal old,current
    assert_equal 'bad',File.read(File.join(old,'x86_64-unix/winemetal.so')); assert_settings
  end
  def test_failure_during_switch_rolls_back_prefix_and_links
    apply; old=current; configure('B')
    result=apply(fault: ->(phase) { raise IOError if phase == :before_switch })
    assert_equal 'deferred',result['status']; assert_equal old,current; assert_equal '64 A',bytes; assert_settings
    assert_equal 'ok',apply['status']
  end
  def test_newer_installed_version_is_not_downgraded
    apply; root=current; path=File.join(root,CyderGraphicsUpdate::RECEIPT)
    receipt=JSON.parse(File.read(path)); receipt['displayVersion']='0.81'; File.write(path,JSON.generate(receipt))
    before=snapshot
    assert_equal 'installed_version_newer',apply['reason']; assert_equal before,snapshot
  end
  def test_external_selector_and_prefix_symlink_are_unknown
    apply; link=File.join(@runtime,'graphics/current-dxmt'); File.unlink(link); File.symlink(@temp,link)
    assert_equal 'current_link_outside_managed_runtime',apply['reason']
  end
  def test_prefix_repair_waits_for_idle_and_does_not_replace_healthy_object
    apply; root=current; File.write(File.join(@prefix,'drive_c/windows/system32/winemetal.dll'),'stale')
    assert_equal 'deferred',apply(probe: -> { :busy })['status']; assert_equal 'stale',bytes
    assert_equal 'ok',apply['status']; assert_equal root,current; assert_equal '64 A',bytes; assert_settings
  end
  def test_prefix_copy_failure_restores_original_and_stale_marker_never_blocks
    apply; old=current; configure('B')
    FileUtils.stub(:cp, ->(*) { raise IOError }) do
      assert_equal 'deferred',apply['status']
    end
    assert_equal old,current; assert_equal '64 A',bytes; assert_settings
    # Replaces the old "unresolved_previous_update" forever-block: a marker whose updater is gone
    # (lock free) is recovered under lock + idle, and every artifact is re-verified.
    MARKERS.each { |name| File.write(File.join(@runtime,'graphics',name),'interrupted') }
    assert_equal 'ok',apply['status']; assert_equal '64 B',bytes; refute_equal old,current
    assert_clean; assert_settings
  end
  MARKERS = CyderGraphicsUpdate::MARKERS
  def leftovers
    Dir.glob([@runtime + '/**/*', @prefix + '/**/*'], File::FNM_DOTMATCH).map { |p| File.basename(p) }
       .select { |n| n.match?(/\.(old|new)-[0-9a-f]{16}\z|\A\.dxmt-stage-/) || MARKERS.include?(n) }
  end
  def assert_clean; assert_equal [], leftovers; end
  def installed_state
    root = current
    {current: Dir.glob(root + '/**/*').select { |p| File.file?(p) }.sort.map { |p| [p.delete_prefix(root), File.read(p)] },
     engine: File.readlink(File.join(@engine,'lib/dxmt')),
     prefix: %w[system32 syswow64].map { |d| File.read(File.join(@prefix,'drive_c/windows',d,'winemetal.dll')) }}
  end
  def dlls_present?
    %w[system32 syswow64].all? do |d|
      dir = File.join(@prefix,'drive_c/windows',d)
      File.file?(File.join(dir,'winemetal.dll')) || Dir.children(dir).any? { |n| n.match?(/\Awinemetal\.dll\.old-/) }
    end
  end
  # Kill without running ensure (exit!), as a crash, SIGKILL or power loss would.
  def killed_at(point, after: nil)
    pid = fork do
      $stderr.reopen(File::NULL)
      updater(fault: ->(phase) { exit!(9) if phase == point && (after.nil? || (after -= 1) < 0) }).apply
      exit!(0)
    end
    Process.wait(pid); $?.exitstatus
  end
  def test_kill_at_every_step_then_rerun_matches_uninterrupted_install
    apply; configure('B'); reference = nil
    Dir.mktmpdir do |clean|
      FileUtils.cp_r(@temp + '/.', clean)
      saved = [@temp, @runtime, @engine, @prefix, @resources]
      @temp = clean; @runtime = File.join(clean,'runtime'); @engine = File.join(@runtime,'Engines/wine')
      @prefix = File.join(clean,'prefix'); @resources = File.join(clean,'resources')
      assert_equal 'ok', apply['status']; reference = installed_state
      @temp, @runtime, @engine, @prefix, @resources = saved
    end
    base = Dir.mktmpdir('cyder-kill-'); FileUtils.cp_r(@temp + '/.', base)
    points = [[:after_marker], [:after_object], [:before_prefix], [:between_prefix_renames],
              [:between_prefix_renames, 1], [:after_engine_link], [:before_switch], [:after_switch], [:before_unmark]]
    points.each do |point, after|
      FileUtils.rm_rf(Dir.glob(@temp + '/*')); FileUtils.cp_r(base + '/.', @temp)
      File.unlink(File.join(@engine,'lib/dxmt')) # also exercise the engine link step
      assert_equal 9, killed_at(point, after: after), "fault #{point} was not reached"
      assert dlls_present?, "#{point}: prefix lost winemetal.dll and its backup"
      assert_equal 'ok', apply['status'], "#{point}: rerun did not recover"
      assert_equal reference, installed_state, "#{point}: state differs from an uninterrupted install"
      assert_equal [], leftovers, "#{point}: leftovers remain"; assert_settings
    end
  ensure
    FileUtils.rm_rf(base) if base
  end
  def test_kill_inside_recovery_is_resumable
    apply; configure('B')
    assert_equal 9, killed_at(:between_prefix_renames)
    assert_equal 9, killed_at(:recovery_after_restore)
    assert dlls_present?
    assert_equal 9, killed_at(:recovery_before_unmark)
    assert dlls_present?
    assert_equal 'ok', apply['status']; assert_equal '64 B', bytes; assert_clean; assert_settings
  end
  def test_restored_original_survives_when_recovery_then_defers
    apply; configure('B')
    assert_equal 9, killed_at(:between_prefix_renames)
    refute File.exist?(File.join(@prefix,'drive_c/windows/system32/winemetal.dll'))
    states = [:idle, :idle, :busy] # idle for the lock and recovery, busy at the commit re-check
    assert_equal 'windows_busy_retry_when_idle', apply(probe: -> { states.shift || :busy })['reason']
    assert_equal '64 A', bytes, 'original winemetal.dll must be back even though the update deferred'
    assert_equal 'ok', apply['status']; assert_equal '64 B', bytes; assert_clean
  end
  def test_busy_mac_with_stale_marker_and_nothing_to_change_is_ok
    apply; File.write(File.join(@runtime,'graphics/.dxmt-update-in-progress'),'stale'); before = installed_state
    assert_equal 'ok', apply(probe: -> { flunk 'no probe needed when nothing changes' })['status']
    assert_equal before, installed_state; assert_clean
  end
  def test_marker_of_a_live_updater_is_left_alone
    apply; configure('B'); marker = File.join(@runtime,'graphics/.dxmt-update-in-progress'); File.write(marker,'live')
    File.open(File.join(@runtime,'graphics/.dxmt-update.lock'), File::RDWR | File::CREAT) do |lock|
      lock.flock(File::LOCK_EX)
      reader, writer = IO.pipe
      pid = fork { reader.close; writer.write(JSON.generate(updater.apply)); exit!(0) }
      writer.close; result = JSON.parse(reader.read); Process.wait(pid)
      assert_equal 'another_graphics_update', result['reason']; assert File.exist?(marker); assert_equal '64 A', bytes
    end
    assert_equal 'ok', apply['status']; assert_clean
  end
  def test_torn_receipt_falls_back_then_is_replaced_without_blocking
    apply; root = current; File.write(File.join(root, CyderGraphicsUpdate::RECEIPT), '{"displayVer')
    assert_equal '0.80', updater.active_version(root)
    assert_equal 'ok', apply['status']; refute_equal root, current; assert_clean
    root = current; %w[.cyder-graphics-version version].each { |n| File.write(File.join(root, n), "\0garbage") }
    File.write(File.join(root, CyderGraphicsUpdate::RECEIPT), '[1]')
    assert_nil updater.active_version(root)
    assert_equal 'ok', apply['status']; refute_equal root, current
  end
  def test_unreadable_version_records_fall_through_in_order
    apply; root = current; receipt = File.join(root, CyderGraphicsUpdate::RECEIPT)
    marker = File.join(root, '.cyder-graphics-version'); File.write(marker, "0.81\n")
    File.chmod(0, receipt)
    assert_equal '0.81', updater.active_version(root), 'unreadable receipt falls through to the marker'
    assert_equal 'installed_version_newer', apply['reason'], 'a readable newer record still blocks a downgrade'
    File.chmod(0644, receipt); File.chmod(0, marker)
    assert_equal '0.80', updater.active_version(root), 'a valid receipt is used without reading the marker'
    File.chmod(0644, marker); File.write(marker, "0.80\n"); File.chmod(0, receipt)
    assert_equal 'ok', apply['status'], 'reviewer case: mode-000 receipt, readable legacy record'
    File.chmod(0, marker); File.write(File.join(root, 'version'), 'no version here') # a payload file: scan sees a mismatch
    assert_nil updater.active_version(root)
    r = apply; assert_equal 'ok', r['status'], "no readable record means replace: #{r}"
    refute_equal root, current; assert_settings
  ensure
    FileUtils.chmod_R('u+rw', root) if root && File.exist?(root)
  end
  def retired_sets; Dir.glob(File.join(@runtime,'graphics/.dxmt-retired-*')); end
  def fresh_reference
    Dir.mktmpdir do |clean|
      saved = [@temp, @runtime, @engine, @prefix, @resources]
      FileUtils.cp_r(@temp + '/.', clean); FileUtils.rm_rf(File.join(clean,'runtime/graphics'))
      FileUtils.rm_f(Dir.glob(File.join(clean,'prefix/drive_c/windows/*/winemetal.dll*')))
      FileUtils.rm_rf(File.join(clean,'runtime/Engines/wine/lib/dxmt'))
      @temp = clean; @runtime = File.join(clean,'runtime'); @engine = File.join(@runtime,'Engines/wine')
      @prefix = File.join(clean,'prefix'); @resources = File.join(clean,'resources')
      assert_equal 'ok', apply['status']; installed_state
    ensure
      @temp, @runtime, @engine, @prefix, @resources = saved
    end
  end
  BREAKERS = {
    'installed_version_newer' => ->(t) { r = File.join(t.current, CyderGraphicsUpdate::RECEIPT); v = JSON.parse(File.read(r)); v['displayVersion'] = '0.81'; File.write(r, JSON.generate(v)) },
    'current_link_outside_managed_runtime' => ->(t) { l = File.join(t.runtime_dir,'graphics/current-dxmt'); File.unlink(l); File.symlink(t.temp_dir, l) },
    'current_link_type_unknown' => ->(t) { l = File.join(t.runtime_dir,'graphics/current-dxmt'); File.unlink(l); Dir.mkdir(l) },
    'linked_install_directory' => ->(t) { b = File.join(t.runtime_dir,'graphics/dxmt'); FileUtils.mv(b, b + '-real'); File.symlink(b + '-real', b) },
    'prefix_file_type_unknown' => ->(t) { d = File.join(t.prefix_dir,'drive_c/windows/system32/winemetal.dll'); File.unlink(d); Dir.mkdir(d) },
    'installed_verification_unknown' => ->(t) { File.chmod(0, File.join(t.current,'x86_64-unix/winemetal.so')) },
    'unexpected_graphics_link_type' => ->(t) { l = File.join(t.engine_dir,'lib/dxmt'); File.unlink(l); Dir.mkdir(l) },
    # An unreadable regular prefix copy: the updater cannot compare it, so Repair retires it.
    'verification_or_io_unknown' => ->(t) { File.chmod(0, File.join(t.prefix_dir,'drive_c/windows/system32/winemetal.dll')) },
  }
  def engine_dir; @engine; end
  def runtime_dir; @runtime; end
  def temp_dir; @temp; end
  def prefix_dir; @prefix; end
  def test_repair_rebuilds_each_local_install_fault_and_normal_apply_never_does
    apply; reference = fresh_reference
    base = Dir.mktmpdir('cyder-rebuild-'); FileUtils.cp_r(@temp + '/.', base)
    BREAKERS.each do |reason, breaker|
      FileUtils.chmod_R('u+rwx', @temp); FileUtils.rm_rf(Dir.glob(@temp + '/*')); FileUtils.cp_r(base + '/.', @temp)
      breaker.call(self)
      before = snapshot
      assert_equal reason, apply['reason'], "#{reason}: setup did not produce it"
      assert_equal before, snapshot, "#{reason}: a normal apply must not rebuild"
      result = updater.repair
      assert_equal ['ok', 'done', reason], result.values_at('status', 'rebuild', 'previousReason'), reason
      assert_equal reference, installed_state, "#{reason}: rebuilt state differs from a fresh install"
      assert_equal 1, retired_sets.size, "#{reason}: old install must be kept aside"
      assert_equal 'ok', apply['status']; assert_settings
    end
  ensure
    FileUtils.chmod_R('u+rwx', base) if base; FileUtils.rm_rf(base) if base
  end
  def test_repair_with_untrusted_bundle_moves_nothing
    apply; BREAKERS['current_link_type_unknown'].call(self); before = snapshot
    result = updater(trusted: false).repair
    assert_equal 'verification_or_io_unknown', result['reason']; assert_nil result['rebuild']
    assert_equal before, snapshot, 'an untrusted bundle must not retire or lock anything'
    assert_empty retired_sets
  end
  def test_repair_creates_a_missing_graphics_folder
    apply; FileUtils.rm_rf(File.join(@runtime,'graphics')); reference = fresh_reference
    BREAKERS['prefix_file_type_unknown'].call(self)
    assert_equal 'prefix_file_type_unknown', apply['reason']
    result = updater.repair
    assert_equal ['ok', 'done'], result.values_at('status', 'rebuild')
    assert_equal reference, installed_state; assert_settings
  end
  def test_repair_prunes_a_retired_set_holding_a_dangling_link
    apply; old = File.join(@runtime,'graphics/.dxmt-retired-0000000000000000'); Dir.mkdir(old, 0700)
    File.symlink('dxmt/gone', File.join(old,'current-dxmt'))
    BREAKERS['current_link_type_unknown'].call(self)
    assert_equal 'done', updater.repair['rebuild']
    refute File.exist?(old) || File.symlink?(old), 'older retired set must be pruned'
    assert_equal 1, retired_sets.size
  end
  def test_repair_keeps_only_the_newest_retired_set
    apply; 2.times { BREAKERS['current_link_type_unknown'].call(self); assert_equal 'done', updater.repair['rebuild'] }
    assert_equal 1, retired_sets.size
  end
  def test_repair_never_rebuilds_for_process_scope_or_bundle_reasons
    apply; BREAKERS['current_link_type_unknown'].call(self); before = snapshot
    assert_equal 'windows_busy_retry_when_idle', updater(probe: -> { :busy }).repair['reason']
    assert_equal 'process_inventory_unknown', updater(probe: -> { :unknown }).repair['reason']
    assert_equal before, snapshot
    apply_ok = apply; assert_equal 'current_link_type_unknown', apply_ok['reason']
    configure('B')
    bad = ->(_, target) { FileUtils.cp_r(@payload, File.join(target,'dxmt')); File.write(File.join(target,'dxmt/x86_64-unix/winemetal.so'),'corrupt') }
    # A rebuild whose fresh install fails puts every retired item back.
    result = updater(extract: bad).repair
    assert_equal ['rolled_back', 'current_link_type_unknown'], result.values_at('rebuild', 'previousReason')
    assert result.values.all?(String), 'a rolled-back result must keep its specific Swift message'
    assert_equal 'candidate_verification_failed', result['reason']
    assert File.directory?(File.join(@runtime,'graphics/current-dxmt')) && !File.symlink?(File.join(@runtime,'graphics/current-dxmt'))
    assert_equal '64 A', bytes; assert_settings
    assert_equal 'ok', updater.repair['status']; assert_equal '64 B', bytes
  end
  def test_repair_busy_after_first_apply_moves_nothing
    apply; BREAKERS['current_link_type_unknown'].call(self); before = snapshot
    states = [:busy] # the first apply defers before probing; repair's own idle check sees busy
    assert_equal 'windows_busy_retry_when_idle', updater(probe: -> { states.shift || :busy }).repair['reason']
    assert_equal before, snapshot
  end
  def test_repair_keeps_evidence_when_probe_is_unknown
    apply; BREAKERS['current_link_type_unknown'].call(self)
    update = updater; update.instance_variable_set(:@probe_input, nil)
    update.define_singleton_method(:probe) { @probe_evidence = 'pid=7 name=bin path_errno=2 image_unreadable'; :unknown }
    result = update.repair
    assert_equal ['process_inventory_unknown', 'pid=7 name=bin path_errno=2 image_unreadable'], result.values_at('reason', 'evidence')
    assert result.values.all?(String)
  end
  def test_killed_repair_is_restored_by_a_failing_next_repair
    apply; BREAKERS['installed_version_newer'].call(self); active = current; link = File.readlink(File.join(@runtime,'graphics/current-dxmt'))
    pid = fork { $stderr.reopen(File::NULL); updater(fault: ->(p) { exit!(9) if p == :rebuild_retired }).repair; exit!(0) }
    Process.wait(pid); assert_equal 9, $?.exitstatus
    assert_equal 1, retired_sets.size
    refute File.symlink?(File.join(@runtime,'graphics/current-dxmt')), 'the killed run retired the active install'
    # The next launch runs plain apply: it must work or defer, never crash.
    launch = apply(extract: ->(*) { raise IOError })
    assert_includes %w[ok deferred], launch['status']
    refute_equal 'invalid_or_unavailable_update', launch['reason']
    failing = updater(extract: ->(*) { raise IOError }).repair
    assert_equal ['deferred', 'rolled_back'], failing.values_at('status', 'rebuild'), failing.inspect
    assert_equal link, File.readlink(File.join(@runtime,'graphics/current-dxmt')), 'the killed run\'s install must be put back'
    assert_equal active, current; assert File.symlink?(File.join(@engine,'lib/dxmt'))
    assert_empty retired_sets, 'fully restored sets are removed'
    assert_equal '64 A', bytes; assert_settings
    assert_equal 'installed_version_newer', apply['reason'], 'back to the state before the killed repair'
    assert_equal 'done', updater.repair['rebuild']
  end
  def test_killed_repair_is_restored_when_the_next_repair_cannot_rebuild
    apply; BREAKERS['installed_version_newer'].call(self); link = File.readlink(File.join(@runtime,'graphics/current-dxmt'))
    pid = fork { $stderr.reopen(File::NULL); updater(fault: ->(p) { exit!(9) if p == :rebuild_retired }).repair; exit!(0) }
    Process.wait(pid); assert_equal 9, $?.exitstatus
    bad = ->(_, target) { FileUtils.cp_r(@payload, File.join(target,'dxmt')); File.write(File.join(target,'dxmt/x86_64-unix/winemetal.so'),'corrupt') }
    result = updater(extract: bad).repair # candidate_verification_failed: not a rebuild reason
    assert_equal ['candidate_verification_failed', 'rolled_back'], result.values_at('reason', 'rebuild')
    assert_equal link, File.readlink(File.join(@runtime,'graphics/current-dxmt')); assert_empty retired_sets
    assert_equal 'installed_version_newer', apply['reason']
  end
  def test_rebuild_failing_after_materialize_restores_a_working_install
    apply; BREAKERS['installed_version_newer'].call(self); before = installed_state
    result = updater(fault: ->(p) { raise IOError if p == :before_switch }).repair
    assert_equal 'rolled_back', result['rebuild']
    assert File.exist?(File.join(@runtime,'graphics/current-dxmt')), 'current-dxmt must resolve after a rollback'
    assert_equal before, installed_state; assert_empty retired_sets
  end
  def test_successful_repair_clears_sets_left_by_a_killed_repair
    apply; BREAKERS['current_link_type_unknown'].call(self)
    pid = fork { $stderr.reopen(File::NULL); updater(fault: ->(p) { exit!(9) if p == :rebuild_retired }).repair; exit!(0) }
    Process.wait(pid); assert_equal 1, retired_sets.size
    assert_equal 'ok', apply['status'] # a launch installs fresh
    assert_equal 'ok', updater.repair['status']
    assert_equal 1, retired_sets.size, 'the newest set stays for inspection'
    refute File.exist?(File.join(retired_sets.first, '.moves.json')), 'superseded: never restored later'
  end
  def kill_repair_at(point)
    pid = fork { $stderr.reopen(File::NULL); updater(fault: ->(p) { exit!(9) if p == point }).repair; exit!(0) }
    Process.wait(pid); assert_equal 9, $?.exitstatus, "#{point} not reached"
  end
  def test_restore_of_a_killed_repair_waits_for_idle_trust_and_a_real_graphics_folder
    apply; BREAKERS['installed_version_newer'].call(self); kill_repair_at(:rebuild_retired)
    lock = File.join(@runtime,'graphics/.dxmt-update.lock'); File.unlink(lock) if File.exist?(lock); before = snapshot
    result = updater(probe: -> { :busy }).repair
    assert_nil result['rebuild']; assert_equal before, snapshot, 'busy: nothing restored'
    result = updater(trusted: false).repair
    assert_nil result['rebuild']; assert_equal before, snapshot, 'untrusted bundle: no lock file, no rename'
    graphics = File.join(@runtime,'graphics'); real = graphics + '-real'; File.rename(graphics, real); File.symlink(real, graphics)
    updater(extract: ->(*) { raise IOError }).repair
    File.unlink(graphics); File.rename(real, graphics)
    contents = ->(rows) { rows.map { |path, mode, _, _, data| [path, mode, data] } } # the test's own renames change times
    assert_equal contents.(before), contents.(snapshot), 'linked graphics folder: nothing restored through it'
  end
  def test_killed_rebuild_after_materialize_never_restores_a_dangling_link
    %i[after_object after_engine_link before_switch].each do |point|
      teardown; setup
      apply; BREAKERS['installed_version_newer'].call(self); link = File.readlink(File.join(@runtime,'graphics/current-dxmt')); active = current
      kill_repair_at(point)
      result = updater(extract: ->(*) { raise IOError }).repair
      assert File.exist?(File.join(@runtime,'graphics/current-dxmt')), "#{point}: current-dxmt must resolve (#{result})"
      assert_equal ['rolled_back', link], [result['rebuild'], File.readlink(File.join(@runtime,'graphics/current-dxmt'))], point.to_s
      assert_equal active, current; assert_equal 'installed_version_newer', apply['reason'], point.to_s
    end
  end
  def test_superseded_set_is_not_reported_as_a_rollback
    apply; BREAKERS['current_link_type_unknown'].call(self); kill_repair_at(:rebuild_retired)
    assert_equal 'ok', apply['status'] # a launch installs fresh; the killed run's journal remains
    configure('B'); before = snapshot
    bad = ->(_, target) { FileUtils.cp_r(@payload, File.join(target,'dxmt')); File.write(File.join(target,'dxmt/x86_64-unix/winemetal.so'),'corrupt') }
    result = updater(extract: bad).repair # candidate_verification_failed: not rebuilt
    assert_equal 'candidate_verification_failed', result['reason']
    assert_nil result['rebuild'], result.inspect
    assert File.symlink?(File.join(@runtime,'graphics/current-dxmt')) && File.exist?(File.join(@runtime,'graphics/current-dxmt'))
    assert_equal 1, retired_sets.size, 'the superseded set is left as it is'
  end
  def test_successful_repair_with_nothing_to_change_waits_for_idle_before_pruning
    apply; BREAKERS['current_link_type_unknown'].call(self); kill_repair_at(:rebuild_retired)
    assert_equal 'ok', apply['status']; sets = retired_sets
    assert_equal 'ok', updater(probe: -> { :busy }).repair['status']
    assert_equal sets, retired_sets, 'busy: nothing pruned'
  end
  def test_unusable_journal_never_crashes_repair
    apply; BREAKERS['current_link_type_unknown'].call(self)
    set = File.join(@runtime,'graphics/.dxmt-retired-3333333333333333'); FileUtils.mkdir_p(File.join(set,'.moves.json'))
    result = updater(extract: ->(*) { raise IOError }).repair
    assert_kind_of Hash, result; assert_equal 'deferred', result['status']
    File.write(File.join(@runtime,'graphics/.dxmt-retired-4444444444444444.tmp'), '') # not a set
    assert File.directory?(set), 'a set with an unusable journal is left alone'
  end
  def test_oversized_version_records_fall_through
    apply; root = current; receipt = File.join(root, CyderGraphicsUpdate::RECEIPT)
    File.write(File.join(root, '.cyder-graphics-version'), "0.81\n")
    File.open(receipt, 'w') { |f| f.write(' ' * (9 * 1024 * 1024)) }
    assert_equal '0.81', updater.active_version(root)
  end
  def test_linked_prefix_folders_are_never_followed
    real = File.join(@temp, 'drive_c-real'); FileUtils.mv(File.join(@prefix,'drive_c'), real); File.symlink(real, File.join(@prefix,'drive_c'))
    assert_empty updater.prefix_dirs
    File.unlink(File.join(@prefix,'drive_c')); FileUtils.mv(real, File.join(@prefix,'drive_c'))
    windows = File.join(@prefix,'drive_c/windows'); FileUtils.mv(windows, real); File.symlink(real, windows)
    assert_empty updater.prefix_dirs
  end
  def test_own_rollback_happens_even_when_the_second_trust_check_fails
    apply; BREAKERS['current_link_type_unknown'].call(self)
    update = updater; calls = 0; manifest = @manifest
    update.instance_variable_set(:@manifest_input, nil)
    update.define_singleton_method(:manifest) { (calls += 1) == 1 ? manifest : raise(CyderIntegrity::Unknown, 'Expired') }
    ENV['CYDER_EXECUTION_RUNTIME_MUTATION'] = '1'
    result = update.repair
    assert_equal ['deferred', 'rolled_back'], result.values_at('status', 'rebuild'), result.inspect
    assert File.directory?(File.join(@runtime,'graphics/current-dxmt')), 'this run\'s retired install is back'
    assert_empty retired_sets
  ensure
    ENV.delete('CYDER_EXECUTION_RUNTIME_MUTATION')
  end
  def test_own_set_with_an_unusable_journal_is_not_a_rollback
    apply; BREAKERS['current_link_type_unknown'].call(self)
    update = updater(extract: ->(*) { raise IOError })
    update.define_singleton_method(:read_journal) { |set| set == @retired ? nil : super(set) }
    assert_equal 'restore_incomplete', update.repair['rebuild']
    assert_equal 1, retired_sets.size
  end
  def test_rollback_is_not_claimed_when_restoring_fails
    apply; BREAKERS['current_link_type_unknown'].call(self)
    update = updater(extract: ->(*) { raise IOError })
    failed = false # the first restore rename fails once
    update.define_singleton_method(:place) { |from, to| failed ? super(from, to) : (failed = true; raise Errno::EACCES) }
    result = update.repair
    assert_equal ['deferred', 'restore_incomplete'], result.values_at('status', 'rebuild')
    assert_equal 1, retired_sets.size, 'the retired install stays for the next repair'
    assert File.exist?(File.join(retired_sets.first, '.moves.json')), 'with its journal'
    assert_equal 'rolled_back', updater(extract: ->(*) { raise IOError }).repair['rebuild'], 'the next failing repair restores it'
    assert File.directory?(File.join(@runtime,'graphics/current-dxmt')); assert_empty retired_sets
  end
  def test_journal_outside_the_managed_places_is_ignored
    apply; set = File.join(@runtime,'graphics/.dxmt-retired-1111111111111111'); Dir.mkdir(set, 0700)
    victim = File.join(@temp,'elsewhere'); File.write(File.join(set,'x'), 'retired')
    File.write(File.join(set,'.moves.json'), JSON.generate([[victim, File.join(set,'x')]]))
    BREAKERS['current_link_type_unknown'].call(self)
    updater(extract: ->(*) { raise IOError }).repair
    refute File.exist?(victim), 'a journal may only restore into the runtime, engine link or prefix copies'
  end
  def test_cli_dispatches_repair_only_with_the_flag
    script = File.expand_path('../scripts/cyder-graphics-update.rb', __dir__)
    args = ['apply', '--resources', @resources, '--runtime', @runtime, '--engine', @engine, '--prefix', @prefix]
    [{}, {'CYDER_GRAPHICS_REBUILD' => '1'}].each do |env|
      out = IO.popen(env.merge('CYDER_EXECUTION_RUNTIME_MUTATION' => '1'), ['/usr/bin/ruby', script, *args], err: File::NULL, &:read)
      reason = JSON.parse(out.lines.last)['reason']
      refute_equal 'invalid_or_unavailable_update', reason, "CLI #{env} crashed instead of reaching the updater"
    end
  end
  def test_kill_while_retiring_then_normal_apply_recovers
    apply; reference = fresh_reference
    [0, 1, 2].each do |after|
      BREAKERS['prefix_file_type_unknown'].call(self) unless File.directory?(File.join(@prefix,'drive_c/windows/system32/winemetal.dll'))
      pid = fork { $stderr.reopen(File::NULL); n = after; updater(fault: ->(p) { exit!(9) if p == :rebuild_retire && (n -= 1) < 0 }).repair; exit!(0) }
      Process.wait(pid); assert_equal 9, $?.exitstatus, "kill point #{after} not reached"
      result = updater.repair
      assert_equal 'ok', result['status'], "after kill #{after}: #{result}"
      assert_equal reference, installed_state, "after kill #{after}"
    end
  end
  def test_probe_accepts_cleared_lines_only_before_idle
    update = updater; update.instance_variable_set(:@probe_input, nil)
    run = ->(text, status) { C.stub(:command, ->(*) { [nil, text, status] }) { update.probe } }
    assert_equal :idle, run.("cyder-graphics-v1 cleared pid=4 name=bin path_errno=2 image_unreadable no_live_wineserver\ncyder-graphics-v1 idle\n", 10)
    assert_equal :idle, run.("cyder-graphics-v1 idle\n", 10)
    assert_equal :unknown, run.("noise\ncyder-graphics-v1 idle\n", 10)
    assert_equal :unknown, run.("cyder-graphics-v1 idle\ncyder-graphics-v1 cleared x\n", 10)
    assert_equal :unknown, run.("cyder-graphics-v1 idle\n", 0)
    assert_equal :busy, run.("cyder-graphics-v1 busy\n", 0)
  end
  def test_real_extractor_rejects_traversal_links_and_duplicate_members
    decoder=File.join(@resources,'tools/zstd/zstd'); FileUtils.mkdir_p(File.dirname(decoder))
    File.write(decoder,"#!/bin/sh\nexec /bin/cat \"$2\"\n"); File.chmod(0755,decoder)
    update=updater(extract: nil)
    update.instance_variable_set(:@extract_input,nil)
    ['dxmt/../escape', 'link', 'duplicate'].each do |kind|
      archive=File.join(@temp,'unsafe.tar')
      File.open(archive,'wb') do |f|
        Gem::Package::TarWriter.new(f) do |tar|
          if kind=='link'
            tar.add_symlink('dxmt/link','/tmp/outside',0777)
          else
            name=kind=='duplicate' ? 'dxmt/file' : kind
            tar.add_file_simple(name,0644,1) { |w| w.write('x') }
            tar.add_file_simple(name,0644,1) { |w| w.write('x') } if kind=='duplicate'
          end
        end
      end
      stage=Dir.mktmpdir('extract-',@temp)
      assert_raises(StandardError) { update.extract(archive,stage) }
      refute File.exist?(File.join(@temp,'escape'))
    end
  end
  def test_symlinked_runtime_parent_is_rejected_before_creating_external_directories
    outside=File.join(@temp,'outside'); Dir.mkdir(outside)
    File.symlink(outside, File.join(@runtime,'graphics'))
    assert_equal 'linked_install_directory',apply['reason']
    assert_equal [],Dir.children(outside)
  end
  def test_two_prefixes_share_one_digest_and_busy_defers_switch_for_both
    apply; first=current
    second=File.join(@temp,'second-prefix'); FileUtils.mkdir_p(second)
    configure('B')
    update=CyderGraphicsUpdate.new(resources:@resources,runtime:@runtime,engine:@engine,prefix:second,
      manifest:@manifest,probe:-> { :busy },extract:->(_,stage) { FileUtils.cp_r(@payload,File.join(stage,'dxmt')) })
    assert_equal 'deferred',update.apply['status']; assert_equal first,current; assert_equal '64 A',bytes
    update.instance_variable_set(:@probe_input, -> { :idle })
    assert_equal 'ok',update.apply['status']; refute_equal first,current
    assert_equal '64 A',bytes # other inactive prefix is repaired when it next prepares, not overwritten now
    assert_equal 'ok',apply['status']; assert_equal '64 B',bytes; assert_settings
  end
  def test_global_scope_required_for_actual_mutation
    update=updater(trusted:false); old=ENV['CYDER_EXECUTION_RUNTIME_MUTATION']; ENV['CYDER_EXECUTION_RUNTIME_MUTATION']='0'
    update.stub(:manifest,@manifest) { assert_equal 'global_scope_required',update.apply['reason'] }
  ensure
    ENV['CYDER_EXECUTION_RUNTIME_MUTATION']=old
  end
end
