"""Measure Refuge catalogue gestures with Perfetto FrameTimeline and SurfaceFlinger.

Run from any directory with the store at rest, at the top of a scrollable list:
  python store_frames.py capture before
  python store_frames.py capture after
  python store_frames.py analyze before
  python store_frames.py analyze after
  python store_frames.py compare before after
  python store_frames.py startup after
  python store_frames.py capture inventory-after --route hangar --swipe 610 1740 610 1120

Capture does not require the host trace processor. No account text, dump XML,
screenshots, or unrelated logcat tags are retained.

Launch the review build with --ez refuge.benchmark true to emit Flutter
FrameTiming batches. capture --scheduler also records optional scheduler
and render slices; use the same option when comparing two renderers.
"""
import argparse
import csv
import io
import json
import math
from pathlib import Path
import re
import shlex
import statistics
import subprocess
import sys
import time
import uuid
import xml.etree.ElementTree as ET


HERE = Path(__file__).resolve().parent
QA = HERE.parent / 'qa' / 'current' / 'performance'
SAMPLES = ('before', 'intermediate', 'idle', 'opaque', 'preopt', 'after', 'after-standard', 'after-opaque',
           'inventory-before', 'inventory-after', 'inventory-final', 'inventory-tuned')
PKG = 'com.refuge.next.compose'
TAG = 'RefugeFrameBench'
ADB = Path('D:/Android/Sdk/platform-tools/adb.exe')
CONFIG = '''buffers { size_kb: 16384 fill_policy: RING_BUFFER }
duration_ms: 120000
data_sources { config { name: "android.surfaceflinger.frametimeline" } }
data_sources { config { name: "linux.process_stats" process_stats_config { scan_all_processes_on_start: true } } }
data_sources { config { name: "android.log" android_log_config { log_ids: LID_DEFAULT filter_tags: "RefugeFrameBench" filter_tags: "RefugeFrameTiming" } } }
'''

SCHEDULER_CONFIG = '''
buffers { size_kb: 32768 fill_policy: RING_BUFFER }
data_sources { config {
  name: "linux.ftrace" target_buffer: 1
  ftrace_config {
    ftrace_events: "sched/sched_switch"
    ftrace_events: "sched/sched_waking"
    compact_sched { enabled: true }
    atrace_categories: "gfx"
    atrace_categories: "view"
    atrace_apps: "com.refuge.next.compose"
  }
} }
'''


def write(path, value):
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False), encoding='utf-8')


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


def output(argv, stdin=None, timeout=30):
    result = subprocess.run(argv, input=stdin, capture_output=True, timeout=timeout)
    if result.returncode:
        raise RuntimeError(result.stderr.decode('utf-8', 'replace')[-1200:] or f'command failed ({result.returncode})')
    return result.stdout.decode('utf-8', 'replace')


def cli_device(args):
    devices = [s.split()[0] for s in output([str(ADB), 'devices']).splitlines() if s.endswith('\tdevice')]
    if args.serial:
        if args.serial not in devices:
            raise RuntimeError('Requested device is not attached')
        serial = args.serial
    elif len(devices) == 1:
        serial = devices[0]
    else:
        raise RuntimeError('Use --serial to select the shared running emulator')
    av = [str(ADB), '-s', serial]
    return av, lambda script, timeout=30: output(av + ['shell', 'sh'], script.encode(), timeout)


def label_center(adb, label):
    # Flutter only exports semantics while an accessibility client is attached.
    for _ in range(3):
        xml = output(adb + ['exec-out', 'uiautomator', 'dump', '/dev/tty'], timeout=18)
        start, end = xml.find('<hierarchy'), xml.rfind('</hierarchy>')
        if start < 0 or end < 0:
            continue
        for node in ET.fromstring(xml[start:end+12]).iter('node'):
            if node.get('package') != PKG or node.get('enabled') != 'true':
                continue
            labels = (node.get('text', '') + '\n' + node.get('content-desc', '')).splitlines()
            if label not in [s.strip() for s in labels]:
                continue
            bounds = [int(s) for s in re.findall(r'-?\d+', node.get('bounds', ''))]
            if len(bounds) == 4 and bounds[2] > bounds[0] and bounds[3] > bounds[1]:
                return ((bounds[0]+bounds[2])//2, (bounds[1]+bounds[3])//2)
    raise RuntimeError(f'No visible {label}. Open the requested route at the top, or supply measured tap coordinates.')


def installed_digest(shell):
    paths = shell('pm path ' + PKG).splitlines()
    base = next((p.removeprefix('package:') for p in paths
                 if p.startswith('package:/data/app/') and p.endswith('/base.apk')), None)
    if not base:
        raise RuntimeError('Cannot identify the installed base APK')
    digest = shell('sha256sum ' + shlex.quote(base)).split()[0]
    if not re.fullmatch(r'[a-fA-F0-9]{64}', digest):
        raise RuntimeError('Cannot identify the installed build by SHA-256')
    return digest.lower()


def measure_startup(args, dest):
    adb, shell = cli_device(args)
    report = dict(serial=adb[-1], apkSha256=installed_digest(shell), samples=[])
    for i in range(args.repetitions):
        launch = shell('am start -S -W -n ' + PKG + '/com.refuge.next.MainActivity --ez refuge.benchmark true', timeout=120)
        app_pid = shell('pidof ' + PKG).strip()
        if not app_pid.isdigit():
            raise RuntimeError('The optimized app exited during launch')
        deadline = time.monotonic() + 180
        while time.monotonic() < deadline:
            lines = output(adb + ['logcat', '--pid=' + app_pid, '-d', '-v', 'raw', 'RefugeStartup:I', '*:S'])
            content = re.findall(r'(?m)^processToContentMs=(\d+)\s*$', lines)
            if content:
                break
            if shell('pidof ' + PKG).strip() != app_pid:
                raise RuntimeError('The application exited before its first usable frame')
            time.sleep(.5)
        else:
            raise RuntimeError('Timed out waiting for the first usable frame')
        first_frame = re.search(r'(?m)^TotalTime:\s*(\d+)', launch)
        status = re.search(r'(?m)^Status:\s*(\w+)', launch)
        row = dict(androidStatus=status[1] if status else None,
                   androidFirstFrameMs=int(first_frame[1]) if first_frame else None,
                   processToContentMs=int(content[-1]))
        cache = re.findall(r'cacheLoadMs=(\d+) replyMs=(\d+)', lines)
        if cache:
            row['cacheLoadMs'], row['cacheReplyMs'] = map(int, cache[-1])
        report['samples'].append(row)
        write(dest / 'startup.json', report)
        print(f'Cold launch {i+1}: {row}', flush=True)
        if i + 1 < args.repetitions:
            time.sleep(38)


def layer_history(shell, names):
    # No --latency-clear: compare successive snapshots of the non-destructive
    # per-layer ring buffer. Second column is the actual present fence time.
    script = '\n'.join(f"echo '@@{i}'; dumpsys SurfaceFlinger --latency {shlex.quote(n)}" for i, n in enumerate(names))
    result = {}
    for block in re.split(r'(?m)^@@', shell(script))[1:]:
        head, _, body = block.partition('\n')
        rows = [row.split() for row in body.strip().splitlines()]
        period = int(rows[0][0]) if rows and len(rows[0]) == 1 and rows[0][0].isdigit() else 0
        data = {int(row[1]) for row in rows if len(row) == 3 and row[1].isdigit() and 0 < int(row[1]) < 2**63-1}
        result[names[int(head.strip())]] = (period, sorted(data))
    return result


def capture(args, dest):
    adb, shell = cli_device(args)
    if PKG not in '\n'.join(l for l in shell('dumpsys window').splitlines() if 'mCurrentFocus=' in l):
        raise RuntimeError('Bring Refuge to the foreground at the top of the requested route')
    search_label = '搜索机库' if args.route == 'hangar' else '搜索商品'
    open_point = args.open or label_center(adb, search_label)
    shell('input tap %d %d' % tuple(open_point))
    time.sleep(.95)
    close_point = args.close or label_center(adb, '关闭搜索')
    shell('input tap %d %d' % tuple(close_point))
    time.sleep(.95)
    if not args.open:
        label_center(adb, search_label)
    # API 35 lists RequestedLayerState debug objects but --latency matches
    # Layer::getName(), which ends at #sequence (no wrapper/parent metadata).
    layers = []
    for line in shell('dumpsys SurfaceFlinger --list').splitlines():
        if PKG not in line or PKG + '.test/' in line:
            continue
        layer = line.strip()
        if layer.startswith('RequestedLayerState{'):
            match = re.search(r'^RequestedLayerState\{(.+?#\d+)(?:[ }]|$)', layer)
            if not match:
                continue
            layer = match[1]
        if layer not in layers:
            layers.append(layer)
    run_id = uuid.uuid4().hex[:12]
    remote = f'/data/misc/perfetto-traces/refuge-{run_id}.pftrace'
    trace = dest / 'store.pftrace'
    result = dict(package=PKG, route=args.route, id=run_id, layers=layers, phases=[], repetitions=args.repetitions,
                  open=open_point, close=close_point, swipe=[args.swipe, 425],
                  wm=shell('wm size; wm density').strip(), serial=adb[-1],
                  sdk=shell('getprop ro.build.version.sdk').strip(),
                  version=[l.strip() for l in shell('dumpsys package ' + PKG).splitlines()
                           if 'versionName=' in l or 'versionCode=' in l][:2])
    result['apkSha256'] = installed_digest(shell)
    result['renderer'] = args.renderer
    result['guestLoadBefore'] = shell('cat /proc/loadavg').strip()
    # The recorder is stopped after the last gesture. Allow extra wall time
    # for SurfaceFlinger queries on a busy device without truncating the trace.
    duration = 90 + 30 * args.repetitions
    config = CONFIG.replace('120000', str(duration*1000)) + (SCHEDULER_CONFIG if args.scheduler else '')
    result['scheduler'] = args.scheduler
    start = output(adb + ['shell', 'perfetto', '--txt', '-c', '-', '-o', remote, '--background-wait'],
                   config.encode(), timeout=35)
    match = re.search(r'(?m)^\s*(\d+)\s*$', start)
    if not match:
        raise RuntimeError('Perfetto did not return its background tracing PID: ' + start[-220:])
    pid = int(match[1])
    x1, y1, x2, y2 = args.swipe
    actions = [('open', 'input tap %d %d' % tuple(open_point), .62, .33),
               ('close', 'input tap %d %d' % tuple(close_point), .62, .33),
               ('up', f'input swipe {x1} {y1} {x2} {y2} 425', .24, .46),
               ('down', f'input swipe {x2} {y2} {x1} {y1} 425', .30, .60)]
    try:
        for group in (actions[:2], actions[2:]):
            for i in range(args.repetitions):
                for name, command, active_tail, rest in group:
                    before = layer_history(shell, layers)
                    phase = f'{name}-{i+1}'
                    prefix = f'log -t {TAG} {run_id}.{phase}.'
                    shell(f'{prefix}begin\n{command}\nsleep {active_tail}\n{prefix}end')
                    after = layer_history(shell, layers)
                    layer_info = {}
                    for layer, (period, new) in after.items():
                        old = before.get(layer, (0, []))[1]
                        layer_info[layer] = dict(period=period, presents=sorted(set(new)-set(old)))
                    result['phases'].append(dict(name=phase, layer_history=layer_info))
                    time.sleep(rest)
        # The engine batches timings after a frame. All measured windows are
        # already closed, so this flush interval never contributes to FPS.
        time.sleep(1.5)
    finally:
        # Stop only the exact recording created above, then wait for its flush.
        shell(f'kill -TERM {pid} 2>/dev/null || true')
        result['guestLoadAfter'] = shell('cat /proc/loadavg').strip()
        last_size = 0
        flush_deadline = time.monotonic() + 30
        while time.monotonic() < flush_deadline:
            size_text = shell('stat -c %s ' + shlex.quote(remote)).strip()
            size = int(size_text) if size_text.isdigit() else 0
            if size and last_size == size:
                break
            last_size = size
            time.sleep(1)
        write(dest / 'capture.json', result)
        if not last_size:
            raise RuntimeError('Perfetto did not flush a trace before its deadline: ' + remote)
        output(adb + ['pull', remote, str(trace)], timeout=40)
        if trace.stat().st_size != last_size:
            raise RuntimeError('Trace pull was incomplete; recover it from ' + remote)
        shell('rm -f ' + shlex.quote(remote))
    if len(result['phases']) != args.repetitions * 4:
        raise RuntimeError('Incomplete collection')
    print(trace)


def query(tool, trace, sql):
    cmd = [str(tool)] if tool.suffix == '.exe' else [sys.executable, str(tool)]
    # -Q selects one CSV result, including on older trace_processor_shell releases.
    raw = output(cmd + ['-Q', sql, str(trace)], timeout=200)
    return list(csv.DictReader(io.StringIO(raw)))


def describe(gaps):
    if not gaps:
        return {'intervals': 0, 'active_fps': None}
    ordered = sorted(gaps)
    return {'intervals': len(gaps), 'active_fps': round(1000*len(gaps)/sum(gaps), 2),
            'median_ms': round(statistics.median(gaps), 2),
            'p95_ms': round(ordered[math.ceil(len(gaps)*.95)-1], 2), 'max_ms': round(max(gaps), 2)}


def flutter_costs(rows):
    result = {'frames': len(rows)}
    if not rows:
        return result
    for index, field in enumerate(('ui', 'raster', 'total', 'vsync_overhead'), start=1):
        values = sorted(row[index] / 1000 for row in rows)
        result[field] = {'median_ms': round(statistics.median(values), 2),
                         'p95_ms': round(values[math.ceil(len(values)*.95)-1], 2),
                         'max_ms': round(values[-1], 2)}
    return result


def analyze(args, dest):
    trace = dest / 'store.pftrace'
    meta = read(dest / 'capture.json')
    q = lambda sql: query(args.processor, trace, sql)
    events = q(f"SELECT ts,msg FROM android_logs WHERE tag='{TAG}' AND msg GLOB '{meta['id']}.*' ORDER BY ts")
    marks = {r['msg'].split('.', 1)[1]:int(r['ts']) for r in events}
    missing = [f"{phase['name']}.{edge}" for phase in meta['phases']
               for edge in ('begin', 'end') if f"{phase['name']}.{edge}" not in marks]
    if missing:
        raise RuntimeError('Incomplete gesture trace: missing ' + ', '.join(missing))
    frames = q(f"""
        WITH display AS (
          SELECT f.display_frame_token AS token, MAX(f.ts+f.dur) AS present, MAX(f.dur) AS sfdur
          FROM actual_frame_timeline_slice f JOIN process p USING(upid)
          WHERE p.name GLOB '*surfaceflinger' AND f.dur>0 AND f.present_type NOT LIKE '%Dropped%'
          GROUP BY token
        )
        SELECT f.ts,f.dur AS appdur,e.dur AS budget,d.sfdur,f.display_frame_token AS token,d.present,f.layer_name AS layer,
               f.jank_type AS jank,f.present_type AS kind
        FROM actual_frame_timeline_slice f JOIN process p USING(upid)
        LEFT JOIN expected_frame_timeline_slice e ON e.upid=f.upid AND e.surface_frame_token=f.surface_frame_token
        LEFT JOIN display d ON d.token=f.display_frame_token
        WHERE (p.name='{PKG}' OR p.name GLOB '{PKG}:*') AND f.dur>0 ORDER BY f.ts
    """)
    clock_rows = q('SELECT ts,ts-clock_value AS offset FROM clock_snapshot WHERE clock_id=3 ORDER BY ts')
    clock = [(int(r['ts']), int(r['offset'])) for r in clock_rows] # builtin MONOTONIC to trace clock
    batches = q("SELECT ts,msg FROM android_logs WHERE tag='RefugeFrameTiming' ORDER BY ts")
    timings = {}
    if clock:
        for batch in batches:
            offset = min(clock, key=lambda snapshot: abs(snapshot[0]-int(batch['ts'])))[1]
            for row in batch['msg'].split(';'):
                if re.fullmatch(r'-?\d+(?:,-?\d+){5}', row):
                    values = tuple(map(int,row.split(',')))
                    timings[(values[0]*1000+offset, values[-1])] = values
    schedules = []
    if meta.get('scheduler'):
        schedules = q(f"""
            SELECT s.ts,s.dur,t.tid,t.name AS thread,s.state
            FROM thread_state s JOIN thread t ON s.utid=t.utid JOIN process p ON p.upid=t.upid
            WHERE p.name='{PKG}' AND s.dur>0 AND s.state IN ('Running','R','R+')
            ORDER BY s.ts
        """)
    engine = {}
    thread_costs = {}
    summary = {}
    raw = {}
    costs = {}
    for phase in meta['phases']:
        name = phase['name']
        lo, hi = marks[name+'.begin'], marks[name+'.end']
        bucket = name.split('-')[0]
        engine.setdefault(bucket, []).extend(row for (ts,_),row in timings.items() if lo <= ts <= hi)
        if schedules:
            times = thread_costs.setdefault(bucket, {})
            for row in schedules:
                start, duration = int(row['ts']), int(row['dur'])
                overlap = min(start + duration, hi) - max(start, lo)
                if overlap > 0:
                    thread = times.setdefault(row['thread'] or row['tid'], {'running_ms':0.0,'runnable_ms':0.0})
                    thread['running_ms' if row['state']=='Running' else 'runnable_ms'] += overlap / 1e6
        data = {}
        def series(key, times):
            points = sorted(set(times))
            gaps = [(b-a)/1e6 for a,b in zip(points,points[1:])]
            data[key] = {'presents': len(points), **describe(gaps)}
            summary.setdefault(bucket, {}).setdefault(key, []).extend(gaps)
        phase_frames = [r for r in frames if lo <= int(r['ts']) <= hi]
        pool = costs.setdefault(bucket, [])
        pool.extend(phase_frames)
        layer_names = {r['layer'] for r in phase_frames}
        def actual(rows):
            return [int(r['present']) for r in rows if str(r['present']).isdigit() and 'Dropped' not in r['kind']]
        # Join app-submitted frames to their display token. App slice end alone
        # is a GPU/post timestamp, not the hardware presentation timestamp.
        series('timeline:app-union', actual(phase_frames))
        for layer in sorted(layer_names):
            rows = [r for r in phase_frames if r['layer'] == layer]
            key = 'timeline:'+layer
            series(key, actual(rows))
            data[key].update(submitted=len(rows), late=sum('Late' in r['kind'] for r in rows),
                             dropped=sum('Dropped' in r['kind'] for r in rows),
                             jank={k:sum(r['jank']==k for r in rows) for k in sorted({r['jank'] for r in rows})})
        if clock:
            offset = min(clock, key=lambda p:abs(p[0]-lo))[1]
            all_actual = set()
            for layer, hist in phase['layer_history'].items():
                pts = [n+offset for n in hist['presents'] if lo <= n+offset <= hi]
                if not pts:
                    continue
                key = 'fence:'+layer
                series(key, pts)
                period = hist['period']
                if period:
                    ordered = sorted(set(pts))
                    data[key]['estimated_missed_vsyncs'] = sum(max(0, round((b-a)/period)-1) for a,b in zip(ordered,ordered[1:]))
                all_actual.update(pts)
            series('fence:app-union', all_actual)
        raw[name] = data
    def median_ms(rows, col):
        values = [int(r[col])/1e6 for r in rows if str(r[col]).isdigit()]
        return round(statistics.median(values), 2) if values else None
    report = dict(capture=meta['version'], wm=meta['wm'], layers=meta['layers'], phases=raw,
        frame_costs={name:dict(surface_frames=len(rows),
            app_post_gpu_median_ms=median_ms(rows, 'appdur'), app_budget_median_ms=median_ms(rows, 'budget'),
            sf_to_present_median_ms=median_ms(rows, 'sfdur'),
            app_missed=sum('App Deadline Missed' in r['jank'] for r in rows),
            sf_cpu_missed=sum('SurfaceFlinger CPU Deadline Missed' in r['jank'] for r in rows),
            buffer_stuffing=sum('Buffer Stuffing' in r['jank'] for r in rows))
            for name,rows in costs.items()},
        summaries={bucket:{key:describe(gaps) for key,gaps in metrics.items()} for bucket,metrics in summary.items()},
        clock_snapshot=bool(clock),
        notes=['Intervals are computed within each input window, from first to last actual present, never across idle/repeats.',
               'App frame tokens are joined to SurfaceFlinger DisplayFrame ends. Missing SurfaceView tokens require layer fence data.',
               'Named layer fences are filtered by trace-aligned input marker time. Empty series are unmeasured.'])
    report['flutter_timings'] = {k:flutter_costs(v) for k,v in engine.items()}
    if timings:
        report['notes'].append('Flutter timings use FrameTiming.vsyncStart in the trace clock. Raster measures engine raster work; hardware presents come from SurfaceFlinger.')
    if thread_costs:
        report['thread_cpu'] = {phase:{name:{k:round(v,2) for k,v in row.items()} for name,row in
            sorted(threads.items(),key=lambda entry:entry[1]['running_ms'],reverse=True)}
            for phase,threads in thread_costs.items()}
    write(dest / 'frames.json', report)
    if not frames or not any(v['timeline:app-union']['presents'] >= 2 or v.get('fence:app-union', {}).get('presents', 0) >= 2 for v in raw.values()):
        raise RuntimeError('Insufficient presented frames. See frames.json for layer coverage.')
    print(dest / 'frames.json')


def compare(args):
    reports = [read(QA / label / 'frames.json') for label in args.labels]
    routes = [read(QA / label / 'capture.json').get('route', 'store') for label in args.labels]
    if routes[0] != routes[1]:
        raise RuntimeError('Cannot compare different routes')
    if reports[0]['wm'] != reports[1]['wm']:
        raise RuntimeError('The display dimensions or density differ')
    for bucket in ('open','close','up','down'):
        print('\n'+bucket)
        for label,report in zip(args.labels, reports):
            focus = {k:v for k,v in report['summaries'][bucket].items() if 'app-union' in k or 'SurfaceView' in k}
            print(label, json.dumps(focus, ensure_ascii=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest='command', required=True)
    for action in ('capture','analyze'):
        p = sub.add_parser(action)
        p.add_argument('label', choices=SAMPLES)
        if action == 'capture':
            p.add_argument('--route', choices=('store','hangar'), default='store')
            p.add_argument('--serial')
            p.add_argument('--renderer', help='Rendering architecture and appearance for this measurement')
            p.add_argument('--scheduler', action='store_true', help='Record CPU scheduler and render slices')
            p.add_argument('--repetitions', type=int, choices=range(1,7), default=3)
            p.add_argument('--open', nargs=2, type=int)
            p.add_argument('--close', nargs=2, type=int)
            p.add_argument('--swipe', nargs=4, type=int, default=[610,1610,610,930])
        else:
            p.add_argument('--processor', type=Path, default=HERE.parent / 'app' / 'build' / 'performance-tools' / 'trace_processor')
    p = sub.add_parser('compare')
    p.add_argument('labels', nargs=2, choices=SAMPLES)
    p = sub.add_parser('startup')
    p.add_argument('label', choices=SAMPLES)
    p.add_argument('--serial')
    p.add_argument('--repetitions', type=int, choices=range(1, 7), default=3)
    args = parser.parse_args()
    if args.command == 'compare':
        compare(args)
    else:
        dest = QA / args.label
        if args.command == 'capture':
            dest.mkdir(parents=True, exist_ok=True)
            capture(args, dest)
        elif args.command == 'startup':
            dest.mkdir(parents=True, exist_ok=True)
            measure_startup(args, dest)
        else:
            analyze(args, dest)


if __name__ == '__main__':
    main()
