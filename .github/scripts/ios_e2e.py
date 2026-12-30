"""Runs one integration test on an iPhone simulator, with a limit per attempt.

Usage: python3 ios_e2e.py <app directory>

On hosted macOS runners about half of the iOS jobs hung after "Xcode build
done", with a `simctl` process that never returned, until the job's own limit
(45 minutes) cancelled them. Two things here:

- The simulator is booted completely before the build starts. `simctl boot`
  returns while it is still booting, and the build then competes with it.
- An attempt that hangs is stopped with everything it started, and tried
  once more on an erased simulator. Only a hang is retried: a test that fails
  fails the job at once, so a flaky test is not hidden.
"""
import json
import os
import signal
import subprocess
import sys
import time

BOOT_LIMIT = 5 * 60
TEST_LIMIT = 14 * 60  # a run that works takes 7 to 11 minutes
ATTEMPTS = 2


def log(message):
    print(f'[ios_e2e] {message}', flush=True)


def run(command, limit, cwd=None):
    """The exit code, or None if [command] was stopped at its limit."""
    log(' '.join(command))
    started = time.monotonic()
    # Its own process group, so its children (xcodebuild, simctl) stop too.
    process = subprocess.Popen(command, cwd=cwd, start_new_session=True)
    try:
        code = process.wait(timeout=limit)
        log(f'exit code {code} after {time.monotonic() - started:.0f} s')
        return code
    except subprocess.TimeoutExpired:
        log(f'no result after {limit} s; still running:')
        subprocess.run('ps -axo pid,etime,command | grep "[s]imctl"', shell=True)
        stop_group(process)
        return None


def stop_group(process):
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(process.pid, sig)
        except (ProcessLookupError, PermissionError):
            # Nothing left to stop. macOS answers EPERM, not ESRCH, when only
            # processes that already ended are in the group.
            break
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            continue
        time.sleep(1)  # its children may take a moment longer
    process.wait()


def find_iphone():
    devices = json.loads(subprocess.check_output(
        ['xcrun', 'simctl', 'list', 'devices', 'available', '--json'],
        timeout=BOOT_LIMIT))['devices']
    for runtime, items in sorted(devices.items(), reverse=True):
        if 'iOS' in runtime:
            for device in items:
                if device['name'].startswith('iPhone'):
                    log(f"{device['name']}, {runtime.rsplit('.', 1)[-1]}")
                    return device['udid']
    sys.exit('no iPhone simulator found')


def main():
    app = sys.argv[1]
    udid = find_iphone()
    for attempt in range(1, ATTEMPTS + 1):
        log(f'attempt {attempt} of {ATTEMPTS}')
        if attempt > 1:
            run(['xcrun', 'simctl', 'shutdown', udid], 60)
            if run(['xcrun', 'simctl', 'erase', udid], 60) != 0:
                sys.exit('the simulator hung and could not be erased')
        # Boots it if needed and waits until it has booted.
        if run(['xcrun', 'simctl', 'bootstatus', udid, '-b'], BOOT_LIMIT) != 0:
            continue
        code = run(['flutter', 'test', 'integration_test/app_test.dart',
                    '-d', udid], TEST_LIMIT, cwd=app)
        if code is not None:
            sys.exit(code)
    sys.exit('the simulator hung in every attempt')


if __name__ == '__main__':
    main()
