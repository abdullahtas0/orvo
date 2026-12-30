"""Decides which CI jobs a change needs, and writes them to $GITHUB_OUTPUT.

Usage: changed_areas.py <ci|e2e>   (run by the `changes` job of ci.yml and
e2e.yml, in a checkout with fetch-depth 2)

The change is measured from the last commit on which this workflow passed on
this branch, so a small commit on a large pull request runs only what that
commit affects. This stays safe: a failed or cancelled run never becomes the
starting point, so what it did not prove is checked again. Without such a run
a pull request is measured from its base, and a push runs everything.

When in doubt, everything runs: an unknown file, a changed workflow, a manual
run, or an error in this script (the jobs also run if this job fails).
"""
import datetime
import json
import os
import re
import subprocess
import sys

EXAMPLE = 'packages/orvo/example'
NEWS = 'apps/orvo_news'

# The first pattern that matches a path gives its areas. No match: all.
RULES = [
    (r'\.github/workflows/(?P<workflow>ci|e2e)\.yml$', None),
    (r'\.github/scripts/changed_areas(_test)?\.py$', {'all'}),
    (r'\.github/', set()),
    # Text. The orvo VM tests always run, and check the generated documents.
    (r'packages/orvo/(README\.md|CHANGELOG\.md|LICENSE|doc/)', {'pana'}),
    (r'packages/orvo/(tool|skills|benchmark)/', set()),
    (r'docs/|llms(-full)?\.txt$|LICENSE$|\.gitignore$', set()),
    (r'(.*/)?[^/]+\.md$', set()),
    # Only the format and analysis job reads these; it always runs.
    (r'(analysis|devtools)_options\.yaml$', set()),
    # Code.
    (r'packages/orvo/test/', {'orvo_test'}),
    (r'packages/orvo/example/', {'example'}),
    (r'packages/orvo/extension/', {'devtools', 'pana'}),
    (r'packages/orvo/', {'orvo'}),
    (r'packages/orvo_lint/', {'lint'}),
    (r'packages/orvo_devtools_extension/', {'devtools'}),
    (r'packages/orvo_benchmarks/', {'bench'}),
    (r'packages/orvo_flutter_benchmarks/', {'timing'}),
    (r'apps/orvo_news/', {'news'}),
]

# The areas that make a job (or a step of the VM job) run.
CI_JOBS = {
    'vm_example': {'orvo', 'example'},
    'vm_lint': {'lint'},
    'vm_news': {'orvo', 'news'},
    'vm_devtools': {'orvo', 'devtools'},
    'web': {'orvo', 'orvo_test'},
    'build': {'orvo', 'example', 'news'},
    'bench': {'orvo', 'bench'},
    'timing': {'orvo', 'bench', 'timing'},
    'pana': {'orvo', 'example', 'pana'},
}


def areas_of(path, workflow):
    for pattern, areas in RULES:
        match = re.match(pattern, path)
        if match:
            if areas is None:  # a workflow file concerns only itself
                return {'all'} if match['workflow'] == workflow else set()
            return areas
    return {'all'}


def outputs(paths, workflow):
    """The outputs for changed [paths]; None means everything."""
    areas = {'all'} if paths is None else set().union(
        *(areas_of(p, workflow) for p in paths))
    everything = 'all' in areas
    if workflow == 'ci':
        return {job: everything or bool(areas & needs)
                for job, needs in CI_JOBS.items()}
    apps = [app for app, area in ((EXAMPLE, 'example'), (NEWS, 'news'))
            if everything or areas & {'orvo', area}]
    return {'any': bool(apps), 'apps': apps}


def sh(*command):
    return subprocess.run(command, check=True, capture_output=True,
                          text=True).stdout


def last_passed(workflow, event, branch):
    """The commit of the last run of [workflow] that passed, or None."""
    repo = os.environ['GITHUB_REPOSITORY']
    runs = json.loads(sh(
        'gh', 'api', '-X', 'GET',
        f'repos/{repo}/actions/workflows/{workflow}.yml/runs',
        '-f', f'branch={branch}', '-f', f'event={event}',
        '-f', 'status=success', '-f', 'per_page=20'))['workflow_runs']
    head_repo = os.environ.get('HEAD_REPO') or repo
    for run in runs:
        # A fork's branch may have the same name.
        if (run['head_repository'] or {}).get('full_name') == head_repo:
            return run['head_sha']
    return None


def changed_paths(workflow):
    event = os.environ['GITHUB_EVENT_NAME']
    if event == 'schedule':
        return nightly(workflow)
    if event not in ('pull_request', 'push'):
        return None, f'{event}: everything runs'
    pull = event == 'pull_request'
    if pull and os.environ.get('FULL') == 'true':
        return None, 'labelled e2e-full: everything runs'
    # A pull request is checked out as a merge: its parents are the base and
    # the pull request's own commit.
    head = 'HEAD^2' if pull else 'HEAD'
    branch = os.environ['HEAD_REF'] if pull else os.environ['GITHUB_REF_NAME']
    try:
        passed = last_passed(workflow, event, branch)
        if passed:
            sh('git', 'fetch', '--quiet', '--depth=1', 'origin', passed)
            return (diff(passed, head),
                    f'since {passed[:9]}, the last commit that passed')
    except (subprocess.CalledProcessError, KeyError, ValueError) as error:
        print(f'no usable earlier run: {error}')
    if pull:
        return diff('HEAD^1', 'HEAD'), 'since the base of the pull request'
    return None, 'no earlier run that passed: everything runs'


def nightly(workflow):
    # Weekly even without a commit: Flutter and the runner images change.
    if datetime.datetime.now(datetime.timezone.utc).weekday() == 0:
        return None, 'Monday: everything runs'
    commit = os.environ['GITHUB_SHA']
    if last_passed(workflow, 'schedule', os.environ['GITHUB_REF_NAME']) == commit:
        return [], f'{commit[:9]} passed on an earlier night'
    return None, 'nightly: everything runs'


def diff(old, new):
    # Without rename detection a moved file counts at both places.
    return sh('git', 'diff', '--name-only', '--no-renames', '-z',
              old, new).split('\0')[:-1]


def main():
    workflow = sys.argv[1]
    paths, reason = changed_paths(workflow)
    result = outputs(paths, workflow)
    lines = [f'{k}={json.dumps(v)}' for k, v in result.items()]
    with open(os.environ['GITHUB_OUTPUT'], 'a') as f:
        f.write('\n'.join(lines) + '\n')
    report = [f'Compared {reason}.', *(paths or []), '', *lines]
    print('\n'.join(report))
    with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
        f.write(f'Compared {reason}.\n\n```\n' + '\n'.join(lines) + '\n```\n')


if __name__ == '__main__':
    main()
