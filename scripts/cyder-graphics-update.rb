#!/usr/bin/ruby
# Only applies a publisher-verified bundled DXMT; no downloads or signing.
require_relative 'cyder-component-integrity'
require 'fileutils'
require 'tmpdir'
require 'securerandom'
require 'pathname'

class CyderGraphicsUpdate
  C = CyderIntegrity
  class Deferred < StandardError
    attr_reader :evidence
    def initialize(reason, evidence = nil); super(reason); @evidence = evidence; end
  end
  RECEIPT = '.cyder-dxmt-install.json'.freeze
  # Written before the first visible change; removed after a commit or a complete rollback.
  MARKERS = %w[.dxmt-update-in-progress .dxmt-update-uncertain].freeze
  VERSION = /\A\d+(?:\.\d+)*\z/
  PREFIX_DIRS = %w[drive_c/windows/system32 drive_c/windows/syswow64].freeze
  def fault(phase); @fault.call(phase) if @fault; end
  def initialize(resources:, runtime:, engine:, prefix:, manifest: nil, probe: nil, extract: nil, fault: nil)
    @resources, @runtime, @engine, @prefix = [resources, runtime, engine, prefix].map { |p| canonical(p) }
    @manifest_input, @probe_input, @extract_input, @fault = manifest, probe, extract, fault
    @deadline = C.now + 60
  end
  def canonical(path)
    value = File.expand_path(path); tail = []
    until File.exist?(value) || File.symlink?(value)
      tail.unshift(File.basename(value)); value = File.dirname(value)
    end
    File.join(File.realpath(value), *tail)
  end
  def prefix_destination(relative)
    root = File.realpath(@prefix)
    parts = C.safe_relative(relative).split('/')
    parts[0...-1].inject(root) do |parent, part|
      child = File.join(parent, part)
      if File.exist?(child) || File.symlink?(child)
        deferred('linked_prefix_directory') unless File.lstat(child).directory? && !File.symlink?(child)
      end
      child
    end
    File.join(root, relative)
  end
  def prepare_parent(path, created)
    parent = File.dirname(path)
    missing = []
    until File.directory?(parent)
      deferred('linked_prefix_directory') if File.symlink?(parent) || File.exist?(parent)
      missing.unshift(parent); parent = File.dirname(parent)
    end
    missing.each { |directory| Dir.mkdir(directory); created << directory }
  end
  def deferred(reason, evidence = nil); raise Deferred.new(reason, evidence); end
  def manifest
    return @manifest_input if @manifest_input # explicit unit-test seam, never a CLI option
    C.bundle_trust(@resources, @deadline)
    index = JSON.parse(C.read_small(C.locate(@resources, 'component-manifests/index.json')))
    spec = index.fetch('components').fetch('dxmt')
    bytes = C.read_small(C.locate(@resources, 'component-manifests/dxmt.json'))
    deferred('manifest_digest_mismatch') unless Digest::SHA256.hexdigest(bytes) == spec.fetch('manifestSHA256')
    value = JSON.parse(bytes)
    deferred('manifest_source_mismatch') unless value.fetch('source') == spec.fetch('source')
    value
  end
  def scan(root)
    bytes = JSON.generate(@manifest)
    C.scan(bytes, root, Digest::SHA256.hexdigest(bytes), @source, 'full', @deadline)
  end
  def probe
    return @probe_input.call if @probe_input
    helper = File.join(File.dirname(@resources), 'MacOS', 'CyderSwift')
    _, text, status = C.command([helper, '--graphics-runtime-state', File.dirname(@engine), @prefix,
                               File.join(@engine, 'bin/wineserver')], @deadline)
    lines = text.to_s.b.lines.map(&:strip).reject(&:empty?)
    if status == 10 && lines.last == 'cyder-graphics-v1 idle' &&
       lines[0...-1].all? { |line| line.start_with?('cyder-graphics-v1 cleared ') }
      cleared = self.class.helper_evidence(lines[0...-1].join("\n"), 'cleared')
      $stderr.puts("graphics probe: idle; unreadable processes cleared, no wineserver is live: #{cleared}") if cleared
      return :idle
    end
    return :busy if status == 0 && text.strip == 'cyder-graphics-v1 busy'
    @probe_evidence = self.class.unknown_evidence(text)
    :unknown
  end
  # Helper lines name only PID, kernel short name and errno; keep a bounded, printable copy for the log.
  def self.unknown_evidence(text); helper_evidence(text, 'unknown'); end
  def self.helper_evidence(text, kind)
    tag = "cyder-graphics-v1 #{kind} "
    lines = text.to_s.b.lines.map(&:strip).select { |line| line.start_with?(tag) }
    lines = lines.first(9).map { |line| line.delete_prefix(tag).gsub(/[^A-Za-z0-9 =._-]/, '_')[0, 120] }
    lines.empty? ? nil : lines.join('; ')
  end
  def idle!
    @probe_evidence = nil
    state = probe
    return if state == :idle
    deferred('windows_busy_retry_when_idle') if state == :busy
    deferred('process_inventory_unknown', @probe_evidence)
  end
  def regular_bytes(path)
    C.read_small(path, 64 * 1024 * 1024)
  end
  def link_matches?(path, target)
    return File.readlink(path) == target if File.symlink?(path)
    deferred('unexpected_graphics_link_type') if File.exist?(path)
    false
  end
  def current_root
    return nil unless File.exist?(@current) || File.symlink?(@current)
    deferred('current_link_type_unknown') unless File.symlink?(@current)
    begin
      target = File.realpath(@current)
    rescue Errno::ENOENT
      return nil # known dangling link; never remove its old destination
    end
    deferred('current_link_outside_managed_runtime') unless target.start_with?(@base + '/') && File.realpath(@base) == @base
    target
  end
  # nil when missing, unreadable, torn (power loss before the data reached disk) or not an object.
  def read_receipt(root)
    path = File.join(root, RECEIPT)
    return nil unless File.file?(path) && !File.symlink?(path)
    value = JSON.parse(C.read_small(path))
    value.is_a?(Hash) ? value : nil
  rescue SystemCallError, JSON::ParserError, EncodingError
    nil
  end
  # Version records in priority order, each read only if the ones before it give nothing and each
  # failing on its own: an unreadable or torn record falls through to the next. nil when none is
  # readable, which means replace; a readable newer version still blocks a downgrade.
  def active_version(root)
    records = [
      -> { receipt = read_receipt(root); receipt && receipt['displayVersion'] },
      -> { version_record(File.join(root, '.cyder-graphics-version')) { |text| text.strip[/\A\d+(?:\.\d+)*/] } },
      -> { version_record(File.join(root, 'version')) { |text| text[/\b(?:v)?(\d+(?:\.\d+)+)/, 1] } },
    ]
    records.each do |record|
      value = record.call
      return value if value.is_a?(String) && value.match?(VERSION)
    end
    nil
  end
  def version_record(path)
    return nil unless File.file?(path) && !File.symlink?(path)
    yield C.read_small(path).b
  rescue SystemCallError, EncodingError
    nil
  end
  def extract(archive, staging)
    return @extract_input.call(archive, staging) if @extract_input
    zstd = File.join(@resources, 'tools/zstd/zstd')
    Open3.popen3(zstd, '-dc', archive) do |input, output, errors, child|
      input.close
      drain = Thread.new { begin; loop { errors.readpartial(4096) }; rescue EOFError, IOError; end }
      seen = {}; total = 0; pax = {}
      Gem::Package::TarReader.new(C::SequentialTar.new(output)) do |tar|
        tar.each do |entry|
          C.tick(@deadline)
          if entry.header.typeflag == 'x'
            deferred('oversized_pax_metadata') if entry.header.size > 1024 * 1024
            payload = entry.read; position = 0
            while position < payload.bytesize
              length = payload[position..-1].to_i
              deferred('invalid_pax_metadata') unless length > 0 && position + length <= payload.bytesize
              pair = payload.byteslice(position, length).sub(/\A\d+ /, '').chomp.split('=', 2)
              pax[pair[0]] = pair[1]; position += length
            end
            next
          end
          name = (pax['path'] || entry.full_name).sub(/\A\.\//, '').sub(/\/\z/, '')
          pax = {}
          next if name == 'dxmt' && entry.directory?
          deferred('unsafe_archive_entry') unless name.start_with?('dxmt/')
          relative = C.safe_relative(name[5..-1])
          next if entry.directory?
          deferred('unsafe_archive_entry') unless entry.file? && !seen[relative]
          seen[relative] = true; total += entry.header.size
          deferred('archive_budget_exceeded') if seen.length > 20000 || total > 256 * 1024 * 1024
          destination = File.join(staging, 'dxmt', relative)
          FileUtils.mkdir_p(File.dirname(destination))
          File.open(destination, File::WRONLY | File::CREAT | File::EXCL, 0600) do |file|
            until entry.eof?
              C.tick(@deadline); file.write(entry.read(C::CHUNK))
            end
          end
          File.chmod(entry.header.mode & 0777, destination)
        end
      end
      drain.join
      deferred('archive_decompression_failed') unless child.value.success?
    end
  end
  def atomic_link(path, target)
    temporary = path + '.new-' + SecureRandom.hex(8)
    File.symlink(target, temporary)
    File.rename(temporary, path)
  ensure
    File.unlink(temporary) if temporary && File.symlink?(temporary)
  end
  def apply
    deferred('engine_outside_managed_runtime') unless @engine.start_with?(File.join(@runtime, 'Engines') + '/')
    @bundle_verified = false
    @manifest = manifest; @source = @manifest.fetch('source')
    key = @source.fetch('installKey'); display = @source.fetch('displayVersion')
    deferred('invalid_install_identity') unless @source['component'] == 'dxmt' && key.match(/\A[0-9.]+-[0-9a-f]{64}\z/)
    @bundle_verified = true # trust, manifest and identity passed; later faults are local or payload
    @base = File.join(@runtime, 'graphics/dxmt'); @current = File.join(@runtime, 'graphics/current-dxmt')
    ['graphics', 'graphics/dxmt'].each do |relative|
      directory = File.join(@runtime, relative)
      if File.exist?(directory) || File.symlink?(directory)
        deferred('linked_install_directory') unless File.lstat(directory).directory? && !File.symlink?(directory)
      end
    end
    lib = File.join(@engine, 'lib')
    deferred('linked_engine_directory') if File.symlink?(lib) || (File.exist?(lib) && !File.directory?(lib))

    # A marker means an earlier updater stopped before its own cleanup (kill, crash, power loss) or
    # could not finish its rollback. It is stale only while the update lock is free, and it never
    # blocks by itself: every artifact is re-verified by plan, so recovery is "clean up, re-plan".
    unfinished = MARKERS.any? { |name| path = File.join(@runtime, 'graphics', name); File.exist?(path) || File.symlink?(path) }
    work = plan(key, display)
    unless work[:changes]
      clear_stale_markers if unfinished # nothing to change: never waits for idle
      return {'status' => 'ok', 'changed' => false, 'version' => display, 'installKey' => key}
    end
    idle!
    # A prefix-scoped executor cannot mutate shared graphics. Retry under the global barrier.
    deferred('global_scope_required') unless ENV['CYDER_EXECUTION_RUNTIME_MUTATION'] == '1' || @manifest_input
    FileUtils.mkdir_p(@base)
    deferred('linked_install_directory') unless File.realpath(@base) == @base
    File.open(lock_path, File::RDWR | File::CREAT | File::NOFOLLOW, 0600) do |lock|
      deferred('another_graphics_update') unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      idle!
      deferred('selector_changed_retry') unless (File.symlink?(@current) ? File.readlink(@current) : nil) == work[:selector]
      # Lock held and idle proven: whatever an earlier updater left behind is ours to repair.
      recover_leftovers
      work = plan(key, display)
      return {'status' => 'ok', 'changed' => false, 'version' => display, 'installKey' => key} unless work[:changes]
      transaction(work[:root], key, display, work[:materialize], work[:engine_link], work[:engine_target],
                  work[:engine_changed], work[:prefix_changes])
    end
  rescue Deferred => e
    result = {'status' => 'deferred', 'reason' => e.message}
    result['evidence'] = e.evidence if e.evidence
    result
  rescue C::Unknown => e
    reasons = %w[publisher_unverified system_signature_verifier_unavailable]
    reason = reasons.include?(e.message) ? e.message : 'verification_or_io_unknown'
    {'status' => 'deferred', 'reason' => reason}
  rescue StandardError
    {'status' => 'deferred', 'reason' => 'verification_or_io_unknown'}
  end
  def lock_path; File.join(@runtime, 'graphics/.dxmt-update.lock'); end
  # Deferrals caused by the local install, which moving it aside and installing again from the
  # bundle can fix. Process evidence, scope, publisher trust, bundle content and linked engine or
  # prefix folders are never rebuilt: a fresh install would fail the same way or touch user data.
  REBUILDABLE = %w[installed_version_newer installed_verification_unknown current_link_type_unknown
                   current_link_outside_managed_runtime unexpected_graphics_link_type linked_install_directory
                   prefix_file_type_unknown verification_or_io_unknown].freeze
  # Repair only (CYDER_GRAPHICS_REBUILD=1): when apply defers for a REBUILDABLE reason, retire the
  # DXMT state by rename (kept, never deleted, so running copies and evidence survive), then
  # apply again. If that fresh apply does not succeed, the retired items are put back.
  def repair
    first = apply
    if first['status'] == 'ok'
      # A working install after an earlier killed Repair: its retired set is no longer needed.
      finish_retired if retired_sets.any?
      return first
    end
    return restore_earlier(first) unless REBUILDABLE.include?(first['reason'])
    # Never move an install aside for a bundle that would fail the same way: publisher trust,
    # manifest read and parse errors share verification_or_io_unknown with local I/O faults.
    return restore_earlier(first) unless @bundle_verified
    graphics = File.join(@runtime, 'graphics')
    # Shared with DXVK: a link or a non-folder there is not ours to move. A missing one is created.
    return first if File.symlink?(graphics) || (File.exist?(graphics) && !File.directory?(graphics))
    deferred('global_scope_required') unless ENV['CYDER_EXECUTION_RUNTIME_MUTATION'] == '1' || @manifest_input
    Dir.mkdir(graphics, 0755) unless File.directory?(graphics)
    moves = []
    File.open(lock_path, File::RDWR | File::CREAT | File::NOFOLLOW, 0600) do |lock|
      deferred('another_graphics_update') unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      idle!
      retired = File.join(graphics, '.dxmt-retired-' + SecureRandom.hex(8))
      Dir.mkdir(retired, 0700); @retired = retired
      items = ['current-dxmt', 'dxmt', *MARKERS].map { |name| [File.join(graphics, name), File.join(retired, name)] }
      link = File.join(@engine, 'lib/dxmt')
      items << [link, link + '.retired-' + SecureRandom.hex(8)] if File.directory?(File.join(@engine, 'lib')) && !File.symlink?(File.join(@engine, 'lib'))
      prefix_dirs.each do |directory|
        destination = File.join(directory, 'winemetal.dll')
        # Only an entry the updater cannot replace (a link, a folder, or a file it cannot read);
        # a readable regular file is re-verified and replaced by the normal update.
        next unless File.symlink?(destination) || (File.exist?(destination) && !File.file?(destination)) ||
                    (File.file?(destination) && !File.readable?(destination))
        items << [destination, destination + '.retired-' + SecureRandom.hex(8)]
      end
      items.select! { |from, _| File.exist?(from) || File.symlink?(from) }
      # The journal lists every move before the first one, so a later run can put back what a
      # killed run moved: this run's own list lives only in memory.
      write_journal(retired, items)
      items.each do |from, to|
        fault(:rebuild_retire)
        File.rename(from, to)
      end
      fault(:rebuild_retired)
    end
    second = apply
    if second['status'] == 'ok'
      finish_retired
      return second.merge('rebuild' => 'done', 'previousReason' => first['reason'])
    end
    second.merge('rebuild' => rollback_label, 'previousReason' => first['reason']) # strings only: Swift parses [String: String]
  rescue Deferred => e
    {'status' => 'deferred', 'reason' => e.message, 'evidence' => e.evidence, 'rebuild' => @retired && rollback_label,
     'previousReason' => first && first['reason']}.compact
  rescue StandardError
    {'status' => 'deferred', 'reason' => 'verification_or_io_unknown', 'rebuild' => @retired && rollback_label,
     'previousReason' => first && first['reason']}.compact
  end
  JOURNAL = '.moves.json'.freeze
  # A Repair that does not rebuild (its apply deferred for another reason) still puts back what an
  # earlier killed Repair moved aside: otherwise current-dxmt stays missing until a rebuild works.
  def restore_earlier(result)
    return result unless ENV['CYDER_EXECUTION_RUNTIME_MUTATION'] == '1' || @manifest_input
    return result unless retired_sets.any? { |set| read_journal(set) }
    result.merge('rebuild' => rollback_label)
  end
  def retired_sets
    graphics = File.join(@runtime, 'graphics')
    Dir.children(graphics).grep(/\A\.dxmt-retired-/).map { |name| File.join(graphics, name) }
       .select { |path| File.directory?(path) && !File.symlink?(path) }
  rescue SystemCallError
    []
  end
  def write_journal(retired, moves)
    path = File.join(retired, JOURNAL); temporary = path + '.new'
    File.open(temporary, File::WRONLY | File::CREAT | File::EXCL, 0600) { |file| file.write(JSON.generate(moves)); file.fsync }
    File.rename(temporary, path)
  end
  # nil when the set has no readable journal (finished, or killed before writing it: nothing moved).
  def read_journal(retired)
    value = JSON.parse(C.read_small(File.join(retired, JOURNAL)))
    return nil unless value.is_a?(Array) && value.all? { |pair| pair.is_a?(Array) && pair.size == 2 && pair.all?(String) }
    # Only moves this updater makes: out of the managed runtime, the engine link or a prefix copy.
    graphics = File.join(@runtime, 'graphics')
    inside = ['current-dxmt', 'dxmt', *MARKERS].map { |name| [File.join(graphics, name), File.join(retired, name)] }
    beside = [File.join(@engine, 'lib/dxmt'), *prefix_dirs.map { |d| File.join(d, 'winemetal.dll') }]
    ok = value.all? do |from, to|
      inside.include?([from, to]) || (beside.include?(from) && to.match?(/\A#{Regexp.escape(from)}\.retired-[0-9a-f]{16}\z/))
    end
    ok ? value : nil
  rescue SystemCallError, JSON::ParserError, EncodingError
    nil
  end
  # After a successful fresh install: no set is to be restored any more. Then remove all but this
  # run's set, best-effort.
  def finish_retired
    retired_sets.each { |set| File.unlink(File.join(set, JOURNAL)) rescue nil }
    prune_retired(except: @retired)
  end
  # A failed rebuild puts back every journaled move, newest set first, wherever the failed apply
  # left the place free. 'rolled_back' only if every journaled item is back.
  def rollback_label
    restore_retired ? 'rolled_back' : 'restore_incomplete'
  end
  # Only after a successful fresh install, and best-effort: an older set may be the only copy left
  # by a repair that was killed after retiring, so it must outlive any failed attempt.
  def prune_retired(except:)
    graphics = File.join(@runtime, 'graphics')
    Dir.children(graphics).grep(/\A\.dxmt-retired-/).each do |name|
      path = File.join(graphics, name)
      next if path == except
      begin
        # Retired files may be the unreadable ones that caused the rebuild. force: a retired dangling
        # link (current-dxmt, dxmt) must not stop the removal below.
        FileUtils.chmod_R('u+rwx', path, force: true)
        FileUtils.remove_entry_secure(path)
      rescue SystemCallError
        nil
      end
    end
  rescue SystemCallError
    nil
  end
  # Put retired items back where the failed fresh apply left the place free (absent or an empty
  # folder it created), for this run's set and for sets left by earlier killed runs, newest first.
  # Where something newer is in place, the retired copy is kept for inspection. False when a rename
  # failed or the lock was busy: the caller must not claim a rollback.
  def restore_retired
    complete = true
    File.open(lock_path, File::RDWR | File::CREAT | File::NOFOLLOW, 0600) do |lock|
      return false unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      retired_sets.sort_by { |set| [File.lstat(set).mtime, set == @retired ? 1 : 0] }.reverse_each do |set|
        if (moves = read_journal(set))
          moves.reverse_each do |from, to|
            next unless File.exist?(to) || File.symlink?(to)
            Dir.rmdir(from) if File.directory?(from) && !File.symlink?(from) && Dir.empty?(from)
            if File.exist?(from) || File.symlink?(from)
              complete = false if set == @retired # this run's own place must be free after its failed apply
            else
              File.rename(to, from)
            end
          end
          File.unlink(File.join(set, JOURNAL)) if moves.none? { |_, to| File.exist?(to) || File.symlink?(to) }
        end
        Dir.rmdir(set) if Dir.empty?(set)
      end
    end
    complete
  rescue SystemCallError
    false # the retired copies and their journals stay for the next repair
  end
  # Read-only: what this run must change. No mutation if the current scan is unknown.
  def plan(key, display)
    selector = File.symlink?(@current) ? File.readlink(@current) : nil
    active = current_root
    active_scan = active ? scan(active) : {'status' => 'missing'}
    deferred('installed_verification_unknown') if active_scan['status'] == 'unknown'
    if active
      # Only a readable newer version is kept (no downgrade). Metadata torn by power loss or not
      # recognised is replaced rather than blocking forever; a newer Cyder upgrades it again.
      version = active_version(active)
      deferred('installed_version_newer') if version && Gem::Version.new(version) > Gem::Version.new(display)
    end
    receipt = (active && read_receipt(active)) || {}
    materialize = active_scan['status'] != 'ok' || receipt['installKey'] != key
    engine_link = File.join(@engine, 'lib/dxmt')
    engine_target = Pathname.new(@current).relative_path_from(Pathname.new(File.dirname(engine_link))).to_s
    engine_changed = !link_matches?(engine_link, engine_target)
    prefix_changes = []
    if File.directory?(@prefix)
      %w[x86_64 i386].each do |arch|
        relative = 'drive_c/windows/' + (arch == 'x86_64' ? 'system32' : 'syswow64') + '/winemetal.dll'
        destination = prefix_destination(relative) # refuse linked parents
        expected = @manifest.fetch('files').find { |row| row['path'] == arch + '-windows/winemetal.dll' && row['kind'] == 'file' }
        deferred('expected_prefix_member_missing') unless expected
        matches = false
        if File.exist?(destination) || File.symlink?(destination)
          deferred('prefix_file_type_unknown') unless File.lstat(destination).file? && !File.symlink?(destination)
          bytes = regular_bytes(destination)
          matches = bytes.bytesize == expected['size'] && Digest::SHA256.hexdigest(bytes) == expected['sha256']
        end
        prefix_changes << [arch, destination] unless matches
      end
    end
    {selector: selector, root: active, materialize: materialize, engine_link: engine_link, engine_target: engine_target,
     engine_changed: engine_changed, prefix_changes: prefix_changes,
     changes: materialize || engine_changed || !prefix_changes.empty?}
  end
  # Leftovers of an updater that never reached its cleanup. Runs only with the update lock held and
  # an idle proof. Idempotent: a kill at any point here leaves a state the next run resumes.
  def recover_leftovers
    prefix_dirs.each do |directory|
      destination = File.join(directory, 'winemetal.dll')
      # A kill between the two renames leaves the original only as .old-*: put it back first, so the
      # prefix keeps a winemetal.dll even if the update below defers. .old-* goes only after a commit.
      unless File.exist?(destination) || File.symlink?(destination)
        old = leftovers(directory, 'old').max_by { |path| [File.lstat(path).mtime, path] }
        File.rename(old, destination) if old
      end
      fault(:recovery_after_restore)
      leftovers(directory, 'new').each { |path| File.unlink(path) }
    end
    sweep_runtime
    fault(:recovery_before_unmark)
    remove_markers
  end
  # Staging folders and temporary links exist only inside a transaction, which runs under the lock.
  def sweep_runtime
    graphics = File.join(@runtime, 'graphics')
    Dir.children(graphics).sort.each do |name|
      path = File.join(graphics, name)
      if name.start_with?('.dxmt-stage-') && File.lstat(path).directory? && !File.symlink?(path)
        FileUtils.remove_entry_secure(path)
      elsif name.match?(/\Acurrent-dxmt\.new-[0-9a-f]{16}\z/) && File.symlink?(path)
        File.unlink(path)
      end
    end
    lib = File.join(@engine, 'lib')
    if File.directory?(lib) && !File.symlink?(lib)
      Dir.children(lib).grep(/\Adxmt\.new-[0-9a-f]{16}\z/).each { |name| path = File.join(lib, name); File.unlink(path) if File.symlink?(path) }
    end
  end
  # Nothing to change: plan verified every artifact, including this prefix's winemetal.dll, so only
  # leftovers are stale (a kill after commit). Exempt from the idle proof and the global scope,
  # which protect files Wine loads: this removes only markers, .new-/.old- copies, staging folders
  # and temporary links, none of which Wine loads and none of which an updater uses without
  # holding this lock. Never waits: a live updater (lock held) keeps its marker and files.
  def clear_stale_markers
    File.open(lock_path, File::RDWR | File::CREAT | File::NOFOLLOW, 0600) do |lock|
      next unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      prefix_dirs.each { |directory| %w[new old].each { |kind| leftovers(directory, kind).each { |path| File.unlink(path) } } }
      sweep_runtime
      remove_markers
    end
  rescue SystemCallError
    nil # bookkeeping only; the install itself was verified by plan
  end
  def remove_markers
    MARKERS.each do |name|
      path = File.join(@runtime, 'graphics', name)
      File.unlink(path) if File.exist?(path) || File.symlink?(path)
    end
  end
  def prefix_dirs
    return [] unless File.directory?(@prefix)
    PREFIX_DIRS.map { |relative| File.join(File.realpath(@prefix), relative) }
               .select { |directory| File.directory?(directory) && !File.symlink?(directory) }
  end
  def leftovers(directory, kind)
    Dir.children(directory).grep(/\Awinemetal\.dll\.#{kind}-[0-9a-f]{16}\z/).sort
       .map { |name| File.join(directory, name) }.select { |path| File.lstat(path).file? }
  end
  def transaction(root, key, display, materialize, engine_link, engine_target, engine_changed, prefix_changes)
    staging = Dir.mktmpdir('.dxmt-stage-', File.join(@runtime, 'graphics'))
    object = nil; backups = []; links = []; created = []; committed = false; uncertain = false
    marker = File.join(@runtime, 'graphics/.dxmt-update-in-progress'); marked = false
    begin
      if materialize
        archive = C.locate(@resources, 'graphics/' + C.safe_relative(@source.fetch('archive')))
        deferred('source_archive_digest_mismatch') unless Digest::SHA256.file(archive).hexdigest == @source.fetch('archiveSHA256')
        extract(archive, staging)
        root = File.join(staging, 'dxmt')
        report = scan(root)
        deferred(report['status'] == 'unknown' ? 'candidate_verification_unknown' : 'candidate_verification_failed') unless report['status'] == 'ok'
        File.write(File.join(root, RECEIPT), JSON.generate('schemaVersion' => 1, 'displayVersion' => display, 'installKey' => key))
        File.write(File.join(root, '.cyder-graphics-version'), display + "\n")
        object = File.join(@base, key + '-' + SecureRandom.hex(8))
      end
      # Revalidate immediately before any visible changes under the global executor barrier.
      idle!
      File.open(marker, File::WRONLY | File::CREAT | File::EXCL | File::NOFOLLOW, 0600) { |f| f.write(JSON.generate('installKey' => key)); f.fsync }; marked = true
      fault(:after_marker)
      if object
        File.rename(root, object); root = object
        fault(:after_object)
      end
      prefix_changes.each do |arch, destination|
        fault(:before_prefix)
        source = File.join(root, arch + '-windows/winemetal.dll')
        deferred('candidate_prefix_member_missing') unless File.file?(source)
        old = destination + '.old-' + SecureRandom.hex(8)
        fresh = destination + '.new-' + SecureRandom.hex(8)
        prepare_parent(destination, created)
        existed = File.exist?(destination)
        original_digest = existed ? Digest::SHA256.hexdigest(regular_bytes(destination)) : nil
        new_digest = Digest::SHA256.hexdigest(regular_bytes(source))
        backups << [destination, old, fresh, existed, original_digest, new_digest]
        FileUtils.cp(source, fresh)
        File.rename(destination, old) if existed
        fault(:between_prefix_renames)
        File.rename(fresh, destination)
      end
      if engine_changed
        FileUtils.mkdir_p(File.dirname(engine_link))
        links << [engine_link, File.symlink?(engine_link) ? File.readlink(engine_link) : nil]
        atomic_link(engine_link, engine_target)
        fault(:after_engine_link)
      end
      if object
        links << [@current, File.symlink?(@current) ? File.readlink(@current) : nil]
        fault(:before_switch)
        atomic_link(@current, Pathname.new(root).relative_path_from(Pathname.new(File.dirname(@current))).to_s)
      end
      fault(:after_switch)
      committed = true
      {'status' => 'ok', 'changed' => true, 'version' => display, 'installKey' => key}
    ensure
      unless committed
        begin
          links.reverse_each { |path, old| old ? atomic_link(path, old) : (File.unlink(path) if File.symlink?(path)) }
          backups.reverse_each do |destination, old, fresh, existed, original_digest, new_digest|
            if existed
              if File.file?(old)
                File.rename(old, destination)
              else
                raise IOError unless File.file?(destination) && Digest::SHA256.file(destination).hexdigest == original_digest
              end
            elsif File.file?(destination)
              raise IOError unless Digest::SHA256.file(destination).hexdigest == new_digest
              File.unlink(destination)
            end
            File.unlink(fresh) if File.file?(fresh)
          end
        rescue StandardError
          uncertain = true
          File.write(File.join(@runtime, 'graphics/.dxmt-update-uncertain'), 'rollback-incomplete')
        end
      end
      unless uncertain
        backups.each { |_, old, fresh, _| [old, fresh].each { |p| begin; File.unlink(p) if File.file?(p); rescue SystemCallError; end } }
        # Committed: every destination is new, so originals kept from earlier interrupted runs can go.
        prefix_dirs.each { |directory| leftovers(directory, 'old').each { |path| File.unlink(path) } } if committed
        fault(:before_unmark)
        File.unlink(marker) if marked && File.file?(marker)
        FileUtils.rm_rf(object) if object && !committed
        FileUtils.rm_rf(staging)
        created.reverse_each { |directory| begin; Dir.rmdir(directory); rescue Errno::ENOENT, Errno::ENOTEMPTY; end } unless committed
      end
    end
  end
end

if __FILE__ == $PROGRAM_NAME
  require 'pathname'
  begin
    args = {}; action = ARGV.shift
    OptionParser.new { |p| %w[resources runtime engine prefix].each { |k| p.on("--#{k} PATH") { |v| args[k.to_sym] = v } } }.parse!
    raise 'invalid action' unless action == 'apply' && ARGV.empty? && args.length == 4
    update = CyderGraphicsUpdate.new(**args)
    # Set only by Repair (cyder_repair_shared_prefix); a normal launch never rebuilds.
    result = ENV['CYDER_GRAPHICS_REBUILD'] == '1' ? update.repair : update.apply
    puts JSON.generate(result)
    exit(result['status'] == 'ok' ? 0 : 75)
  rescue StandardError
    puts JSON.generate('status' => 'deferred', 'reason' => 'invalid_or_unavailable_update')
    exit 75
  end
end
