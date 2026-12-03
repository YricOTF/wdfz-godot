#!/usr/bin/env python3
"""Verify pre-merge CI for the same PR head and source tree as the release."""
import json
import os
import subprocess
import time

REQUIRED_JOBS = {
    'godot.yml': {'Structure and tooling', 'Regression (headless)', 'Regression (windowed)',
                  'Regression (Vulkan Mobile)', 'Regression (windowed integration)',
                  'Regression (Vulkan Mobile integration)', 'Desktop builds'},
    'lan.yml': {'LAN authority and ENet', 'LAN interface (forward_plus, x11)',
                'LAN interface (forward_plus, wayland)', 'LAN interface (mobile, x11)',
                'LAN desktop packages'},
}


def main():
    revision = os.environ['GITHUB_SHA']
    repo = os.environ['GITHUB_REPOSITORY']
    pulls = json.loads(subprocess.check_output(
        ['gh', 'api', f'repos/{repo}/commits/{revision}/pulls'], text=True))
    merged = [pr for pr in pulls if pr['merged_at'] and pr['merge_commit_sha'] == revision
              and pr['base']['ref'] == os.environ['GITHUB_REF_NAME']]
    if len(merged) != 1:
        raise SystemExit('No unique merged PR for release commit ' + revision)
    pr = merged[0]
    head = pr['head']['sha']
    title = f"PR #{pr['number']}"
    tree = subprocess.check_output(['git', 'rev-parse', revision + '^{tree}'], text=True).strip()
    deadline = time.monotonic() + 115 * 60
    previous = {}
    verified = set()
    while time.monotonic() < deadline:
        for workflow, required in REQUIRED_JOBS.items():
            if workflow in verified: continue
            output = subprocess.check_output(['gh', 'run', 'list', '--repo', repo,
                '--workflow', workflow, '--commit', head, '--event', 'pull_request',
                '--json', 'databaseId,headSha,status,conclusion,url,displayTitle', '--limit', '10'], text=True)
            runs = [run for run in json.loads(output) if run['headSha'] == head and run['displayTitle'] == title]
            run = runs[0] if runs else None
            state = (run['databaseId'], run['status'], run['conclusion']) if run else None
            if workflow not in previous or state != previous[workflow]:
                print(workflow, run or 'Waiting for pre-merge CI for ' + title, flush=True)
                previous[workflow] = state
            if run and run['status'] == 'completed':
                if run['conclusion'] != 'success':
                    raise SystemExit('Release blocked by unsuccessful CI: ' + run['url'])
                jobs = json.loads(subprocess.check_output(['gh', 'run', 'view', str(run['databaseId']),
                    '--repo', repo, '--json', 'jobs'], text=True))['jobs']
                passed = {job['name'] for job in jobs if job['conclusion'] == 'success'}
                if not required <= passed:
                    raise SystemExit('Required CI jobs missing or skipped: ' + str(required - passed))
                verified_tree = any(step['name'] == 'Verify source tree ' + tree and step['conclusion'] == 'success'
                                    for job in jobs if job['name'] in required and job['conclusion'] == 'success'
                                    for step in job['steps'])
                if not verified_tree:
                    raise SystemExit('Release tree differs from the verified PR tree: ' + run['url'])
                verified.add(workflow)
        if len(verified) == len(REQUIRED_JOBS):
            print(f'Verified {title} CI for release {revision} (tree {tree})', flush=True)
            return
        time.sleep(20)
    raise SystemExit('Timed out waiting for pre-merge CI on ' + title)


if __name__ == '__main__':
    main()
