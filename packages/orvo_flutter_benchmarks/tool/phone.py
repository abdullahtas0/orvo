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
"""
import argparse
import datetime
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time

PACKAGE = pathlib.Path(__file__).resolve().parents[1]
ROOT = PACKAGE.parents[1]
sys.path.insert(0, str(ROOT / '.github' / 'scripts'))
import benchmark_report as report  # noqa: E402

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


def build(run, apks):
    subprocess.run(
        ['flutter', 'build', 'apk', '--profile',
         '--target-platform=android-arm64', f'--target={TARGET}',
         f'--dart-define=BENCH_LIBS={LIBS}', f'--dart-define=BENCH_ROUND={run}'],
        cwd=PACKAGE, check=True)
    apks.mkdir(parents=True, exist_ok=True)
    shutil.copy(PACKAGE / 'build/app/outputs/flutter-apk/app-profile.apk',
                apks / f'run-{run:02}.apk')


def write_origin(apks):
    """What the APKs were built from."""
    (apks / 'commit.txt').write_text(output('git', 'rev-parse', 'HEAD'))
    version = json.loads(output('flutter', '--version', '--machine'))
    (apks / 'flutter.txt').write_text(version['frameworkVersion'])
    (apks / 'versions.json').write_text(json.dumps(report.versions()))


def restore(phone, stay_on):
    """Leaves the phone as it was. A step that fails is reported and does not
    stop the others, nor the report of what was measured."""
    try:
        phone.shell('settings', 'put', 'global', 'stay_on_while_plugged_in',
                    stay_on if stay_on.isdigit() else '0')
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


def measure(phone, apk, target):
    results = PACKAGE / 'build'
    results.mkdir(exist_ok=True)
    patterns = ['*.timeline_summary.json', 'writes_*.json', 'builds_*.json',
                'repeats_*.json']
    for pattern in patterns:
        for old in results.glob(pattern):
            old.unlink()
    subprocess.run(
        ['flutter', 'drive', '--profile', '-d', phone.serial, '--no-pub',
         f'--use-application-binary={apk}',
         # The app reads its own timeline from the VM service, and DDS, which
         # runs on this computer, is out of its reach.
         '--no-dds',
         '--driver=test_driver/perf_driver.dart', f'--target={TARGET}'],
        cwd=PACKAGE, check=True)
    target.mkdir(parents=True)
    for pattern in patterns:
        for file in results.glob(pattern):
            shutil.copy(file, target)


def main():
    args = argparse.ArgumentParser()
    args.add_argument('out', type=pathlib.Path)
    args.add_argument('--name', help='the phone and its chip, for the report')
    args.add_argument('--device', help='the serial number, with several phones')
    args.add_argument('--runs', type=int, default=10)
    args.add_argument('--apks', type=pathlib.Path)
    args.add_argument('--build-only', action='store_true',
                      help='build the APKs into OUT_DIR and stop')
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
    if (out / 'runs').exists():
        sys.exit(f'{out}/runs exists already')
    phone = Phone(args.device)
    apks = given_apks or out / 'apks'
    if not args.apks:
        for run in runs:
            build(run, apks)
        write_origin(apks)
    missing = [n for n in runs if not (apks / f'run-{n:02}.apk').exists()]
    if missing:
        sys.exit(f'No APK for runs {missing} in {apks}')
    if not (apks / 'versions.json').exists():
        sys.exit(f'{apks}/versions.json is missing: build the APKs again')

    temperatures = []
    stay_on = phone.shell('settings', 'get', 'global', 'stay_on_while_plugged_in')
    phone.shell('svc', 'power', 'stayon', 'true')
    try:
        for run in runs:
            temperatures.append(phone.cool_down(args.max_temperature))
            print(f'run {run} of {args.runs}, {temperatures[-1]} °C', flush=True)
            measure(phone, apks / f'run-{run:02}.apk', out / 'runs' / f'run-{run:02}')
    finally:
        restore(phone, stay_on)

    measured = sorted((out / 'runs').glob('run-*'))
    data = {
        'date': datetime.date.today().isoformat(),
        'commit': (apks / 'commit.txt').read_text().strip(),
        'repository': 'abdullahtas0/orvo',
        'by_hand': True,
        'run_count': len(measured),
        'machine': args.name,
        'platform': f"Android {phone.shell('getprop', 'ro.build.version.release')}",
        'temperatures': temperatures,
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
