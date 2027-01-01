"""The public benchmark on a connected Android phone.

    python3 tool/phone.py --name "Huawei P40 Pro (Kirin 990)" OUT_DIR

Ten runs in profile mode, each a new process, in the balanced order of
lib/order.dart: the same as .github/workflows/benchmark.yml. Writes README.md
and latest.json to OUT_DIR, and the raw runs to OUT_DIR/runs.

--apks DIR uses APKs that are built already (run-01.apk, ..., commit.txt and
flutter.txt), such as the `phone-apks` artifact of the workflow
phone-benchmark.yml. Without it they are built here.

Before the measurement: unlock the phone, turn off battery saving, close other
apps, and let it cool down. The screen stays on by itself. A run starts only
when the battery is below --max-temperature.

--resume goes on where a measurement stopped, for example because the cable
came loose: finished runs in OUT_DIR are kept, the one cut off is made again.
The APKs and --clock must be the same as before.

--clock also records the clock speed of every CPU to OUT_DIR/runs/run-*/clock.txt
and prints it next to the build times (issue #114). Recording is a load of its
own, so use it to explain a measurement, not to publish one.
"""
import argparse
import contextlib
import datetime
import json
import os
import pathlib
import re
import shutil
import statistics
import subprocess
import sys
import time

PACKAGE = pathlib.Path(__file__).resolve().parents[1]
ROOT = PACKAGE.parents[1]
sys.path.insert(0, str(ROOT / '.github' / 'scripts'))
import benchmark_report as report  # noqa: E402

# One line per sample: the time in seconds, then the speed of each CPU in kHz.
# `read` and EPOCHREALTIME are built into Android's shell (mksh): no process
# is started for a sample except, on some versions, `sleep`.
CLOCK_LOOP = (
    'while :; do line=$EPOCHREALTIME; '
    'for f in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq; do '
    'read khz < $f; line="$line $khz"; done; echo $line; sleep 0.05; done')
BLOCK = 20

APP = 'dev.orvo.orvo_flutter_benchmarks'
LIBS = ','.join(report.LIBRARIES)
TARGET = 'integration_test/rebuild_test.dart'


def output(*command, cwd=ROOT):
    return subprocess.run(command, cwd=cwd, check=True, capture_output=True,
                          text=True).stdout.strip()


def find_adb():
    sdk = os.environ.get('ANDROID_HOME') or pathlib.Path.home() / 'Library/Android/sdk'
    local = pathlib.Path(sdk) / 'platform-tools' / 'adb'
    return shutil.which('adb') or (str(local) if local.exists()
                                   else sys.exit('adb not found: set ANDROID_HOME'))


class Phone:
    def __init__(self, serial):
        self.adb = find_adb()
        lines = output(self.adb, 'devices').splitlines()[1:]
        ready = [line.split()[0] for line in lines if line.endswith('\tdevice')]
        if serial is None and len(ready) != 1:
            sys.exit(f'Connect one phone or name it with --device: {ready}')
        self.serial = serial or ready[0]

    def shell(self, *command):
        return output(self.adb, '-s', self.serial, 'shell', *command)

    def temperature(self):
        """Of the battery, in °C."""
        return int(re.search(r'temperature: (\d+)',
                             self.shell('dumpsys', 'battery'))[1]) / 10

    def cool_down(self, limit):
        waited = 0
        while self.temperature() > limit:
            if waited >= 900:
                sys.exit(f'The phone stays above {limit} °C')
            time.sleep(15)
            waited += 15
        return self.temperature()


@contextlib.contextmanager
def recorded_clock(phone, file):
    """Writes the clock speeds to [file] for as long as the block runs."""
    with open(file, 'w') as out:
        loop = subprocess.Popen(
            [phone.adb, '-s', phone.serial, 'shell', CLOCK_LOOP], stdout=out)
        try:
            yield
        finally:
            ended = loop.poll() is not None
            loop.terminate()
            loop.wait()
    if ended:
        sys.exit(f'Recording the clock ended early: see {file}')


def clock_samples(text):
    """[(seconds, [MHz of each CPU])] of a clock.txt; its last line may be
    cut off."""
    rows = [line.split() for line in text.splitlines()[:-1]]
    if not rows or len(rows[0]) < 2:
        sys.exit('clock.txt has no clock speeds')
    return [(float(row[0]), [int(khz) // 1000 for khz in row[1:]])
            for row in rows]


def clock_blocks(run):
    """For every measurement of [run], in its blocks of 20 frames: the mean
    build time in ms and the mean speed in MHz of the CPU that was fastest at
    each sample. None: no sample fell in the block."""
    samples = clock_samples((run / 'clock.txt').read_text())
    blocks = {}
    for file in sorted(run.glob('starts_*.json')):
        name = file.stem.removeprefix('starts_')
        starts = [us / 1e6 for us in json.loads(file.read_text())]
        builds = [us / 1e3 for us in
                  json.loads((run / f'builds_{name}.json').read_text())]
        rows = blocks[name] = []
        for i in range(0, len(starts), BLOCK):
            first = starts[i]
            end = min(i + BLOCK, len(starts)) - 1
            last = starts[end] + builds[end] / 1e3
            speeds = [max(mhz) for at, mhz in samples if first <= at <= last]
            rows.append((statistics.fmean(builds[i:i + BLOCK]),
                         statistics.fmean(speeds) if speeds else None))
    return blocks


def clock_report(runs):
    lines = ['Build time in ms @ MHz of the fastest CPU, per 20 frames', '']
    for run in runs:
        for name, rows in clock_blocks(run).items():
            lines.append(f'{run.name} {name}: ' + ', '.join(
                f'{ms:.1f} @ ' + ('?' if mhz is None else f'{mhz:.0f}')
                for ms, mhz in rows))
        pairs = [row for rows in clock_blocks(run).values() for row in rows
                 if row[1] is not None]
        lines.append(f'{run.name}: {len(pairs)} blocks with a clock speed')
    return '\n'.join(lines)


def build(run, apks):
    subprocess.run(
        ['flutter', 'build', 'apk', '--profile',
         '--target-platform=android-arm64', f'--target={TARGET}',
         f'--dart-define=BENCH_LIBS={LIBS}', f'--dart-define=BENCH_ROUND={run}',
         # The clock of a phone follows the load: see lib/busy.dart.
         '--dart-define=BENCH_BUSY=true'],
        cwd=PACKAGE, check=True)
    apks.mkdir(parents=True, exist_ok=True)
    shutil.copy(PACKAGE / 'build/app/outputs/flutter-apk/app-profile.apk',
                apks / f'run-{run:02}.apk')


def write_origin(apks):
    """What the APKs were built from."""
    version = json.loads(output('flutter', '--version', '--machine'))
    (apks / 'flutter.txt').write_text(version['frameworkVersion'])
    (apks / 'versions.json').write_text(json.dumps(report.versions()))
    (apks / 'commit.txt').write_text(output('git', 'rev-parse', 'HEAD'))


def stay_on_setting(phone, saved):
    """The setting of the phone before the first attempt. It is kept in the file
    [saved] until it is restored: after a cable came loose the phone still has
    ours."""
    if not saved.exists():
        saved.write_text(phone.shell('settings', 'get', 'global',
                                     'stay_on_while_plugged_in'))
    return saved.read_text()


def restore(phone, saved):
    """Leaves the phone as it was. A step that fails is reported and does not
    stop the others, nor the report of what was measured."""
    stay_on = saved.read_text()
    try:
        phone.shell('settings', 'put', 'global', 'stay_on_while_plugged_in',
                    stay_on if stay_on.isdigit() else '0')
        saved.unlink()
    except subprocess.CalledProcessError as error:
        print(f'WARNING: stay_on_while_plugged_in is not back to {stay_on}: '
              f'{error.stderr}', file=sys.stderr)
    # `flutter drive` has usually removed it already, so not its exit code but
    # the list tells whether the app is gone.
    subprocess.run([phone.adb, '-s', phone.serial, 'uninstall', APP],
                   capture_output=True)
    try:
        left = APP in phone.shell('pm', 'list', 'packages', APP)
    except subprocess.CalledProcessError:
        left = True
    if left:
        print(f'WARNING: {APP} may still be on the phone', file=sys.stderr)


def measure(phone, apk, target, clock=False):
    results = PACKAGE / 'build'
    results.mkdir(exist_ok=True)
    patterns = ['*.timeline_summary.json', 'writes_*.json', 'builds_*.json',
                'repeats_*.json', 'starts_*.json']
    for pattern in patterns:
        for old in results.glob(pattern):
            old.unlink()
    target.mkdir(parents=True)
    with (recorded_clock(phone, target / 'clock.txt') if clock
          else contextlib.nullcontext()):
        drive(phone, apk)
    for pattern in patterns:
        for file in results.glob(pattern):
            shutil.copy(file, target)


def finished_runs(folder):
    """The numbers of the runs in [folder] that ended; the results are copied
    there last. What a run that was cut off left is removed."""
    done = set()
    for run in sorted(folder.glob('run-*')):
        if (run / 'temperature.txt').exists():
            done.add(int(run.name.removeprefix('run-')))
        else:
            shutil.rmtree(run)
    return done


def check_session(out, session):
    """Stops when [out] has finished runs of other APKs or measured in another
    way: one report cannot describe both."""
    file = out / 'session.json'
    if any((out / 'runs').glob('run-*/temperature.txt')):
        before = json.loads(file.read_text()) if file.exists() else None
        if before != session:
            sys.exit(f'The finished runs in {out} were made with {before}, '
                     f'these would be with {session}: use another OUT_DIR')
    out.mkdir(parents=True, exist_ok=True)
    file.write_text(json.dumps(session))


def drive(phone, apk):
    subprocess.run(
        ['flutter', 'drive', '--profile', '-d', phone.serial, '--no-pub',
         f'--use-application-binary={apk}',
         # The app reads its own timeline from the VM service, and DDS, which
         # runs on this computer, is out of its reach.
         '--no-dds',
         '--driver=test_driver/perf_driver.dart', f'--target={TARGET}'],
        cwd=PACKAGE, check=True)


def main():
    args = argparse.ArgumentParser()
    args.add_argument('out', type=pathlib.Path)
    args.add_argument('--name', help='the phone and its chip, for the report')
    args.add_argument('--device', help='the serial number, with several phones')
    args.add_argument('--runs', type=int, default=10)
    args.add_argument('--apks', type=pathlib.Path)
    args.add_argument('--build-only', action='store_true',
                      help='build the APKs into OUT_DIR and stop')
    args.add_argument('--resume', action='store_true',
                      help='keep the finished runs in OUT_DIR')
    args.add_argument('--clock', action='store_true',
                      help='also record the clock speed of the CPUs')
    args.add_argument('--max-temperature', type=float, default=35)
    args = args.parse_args()
    out = args.out.resolve()
    given_apks = args.apks and args.apks.resolve()
    os.chdir(ROOT)  # report.versions() reads from the root
    runs = range(1, args.runs + 1)

    if args.build_only:
        for run in runs:
            build(run, out)
        return write_origin(out)

    if not args.name:
        sys.exit('--name is needed: the report names the phone')
    if (out / 'runs').exists() and not args.resume:
        sys.exit(f'{out}/runs exists already: --resume goes on with it')
    phone = Phone(args.device)
    apks = given_apks or out / 'apks'
    # Written last: the APKs of the attempt before are complete.
    built = args.resume and (apks / 'commit.txt').exists()
    if not args.apks and not built:
        for run in runs:
            build(run, apks)
        write_origin(apks)
    missing = [n for n in runs if not (apks / f'run-{n:02}.apk').exists()]
    if missing:
        sys.exit(f'No APK for runs {missing} in {apks}')
    if not (apks / 'versions.json').exists():
        sys.exit(f'{apks}/versions.json is missing: build the APKs again')

    check_session(out, {
        'commit': (apks / 'commit.txt').read_text().strip(),
        'flutter': (apks / 'flutter.txt').read_text().strip(),
        'clock': args.clock,
    })
    done = finished_runs(out / 'runs')

    saved = out / 'stay_on.txt'
    stay_on_setting(phone, saved)
    phone.shell('svc', 'power', 'stayon', 'true')
    try:
        for run in runs:
            if run in done:
                continue
            temperature = phone.cool_down(args.max_temperature)
            print(f'run {run} of {args.runs}, {temperature} °C', flush=True)
            measure(phone, apks / f'run-{run:02}.apk',
                    out / 'runs' / f'run-{run:02}', args.clock)
            (out / 'runs' / f'run-{run:02}' / 'temperature.txt').write_text(
                str(temperature))
    finally:
        restore(phone, saved)

    measured = sorted((out / 'runs').glob('run-*'))
    if args.clock:
        (out / 'clock.md').write_text(clock_report(measured) + '\n')
        print(clock_report(measured))
    data = {
        'date': datetime.date.today().isoformat(),
        'commit': (apks / 'commit.txt').read_text().strip(),
        'repository': 'abdullahtas0/orvo',
        'by_hand': True,
        'run_count': len(measured),
        'machine': args.name,
        'platform': f"Android {phone.shell('getprop', 'ro.build.version.release')}",
        'temperatures': [float((run / 'temperature.txt').read_text())
                         for run in measured],
        # Measurements made again because the phone dropped a frame.
        'repeats': sum(json.loads(file.read_text()) for run in measured
                       for file in run.glob('repeats_*.json')),
        'flutter': (apks / 'flutter.txt').read_text().strip(),
        'versions': json.loads((apks / 'versions.json').read_text()),
        'results': report.collect(measured),
    }
    (out / 'README.md').write_text(report.page(data))
    (out / 'latest.json').write_text(json.dumps(data, indent=2) + '\n')
    print(report.page(data))


if __name__ == '__main__':
    main()
