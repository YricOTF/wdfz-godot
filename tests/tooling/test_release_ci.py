import contextlib
import io
import json
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
from ci import wait_for_ci


class ReleaseCITests(unittest.TestCase):
    revision = 'a' * 40
    head = 'b' * 40
    tree = 'c' * 40

    def run_gate(self, skipped=None, stale=False, failed=False, wrong_tree=False, other_pr=False, merged=True):
        workflows = list(wait_for_ci.REQUIRED_JOBS)

        def github(command, **_kwargs):
            if command[0] == 'git':
                self.assertEqual(command[2], self.revision + '^{tree}')
                return self.tree + '\n'
            if command[1] == 'api':
                self.assertTrue(command[2].endswith('/commits/' + self.revision + '/pulls'))
                return json.dumps([{'number': 27, 'merged_at': 'today' if merged else None,
                                    'merge_commit_sha': self.revision, 'head': {'sha': self.head},
                                    'base': {'ref': 'main'}}])
            if command[2] == 'list':
                self.assertEqual(command[command.index('--commit') + 1], self.head)
                self.assertEqual(command[command.index('--event') + 1], 'pull_request')
                workflow = command[command.index('--workflow') + 1]
                run_id = workflows.index(workflow) + 1
                return json.dumps([{'databaseId': run_id, 'headSha': self.revision if stale else self.head,
                                    'displayTitle': 'PR #28' if other_pr else 'PR #27',
                                    'status': 'completed', 'conclusion': 'failure' if failed and workflow == 'lan.yml' else 'success',
                                    'url': f'https://example.invalid/runs/{run_id}'}])
            workflow = workflows[int(command[3]) - 1]
            stamp = {'name': 'Verify source tree ' + (self.head if wrong_tree else self.tree), 'conclusion': 'success'}
            return json.dumps({'jobs': [{'name': name, 'conclusion': 'skipped' if name == skipped else 'success',
                                        'steps': [stamp] if name in ('Desktop builds', 'LAN desktop packages') else []}
                                       for name in wait_for_ci.REQUIRED_JOBS[workflow]]})

        with patch.dict(os.environ, {'GITHUB_SHA': self.revision, 'GITHUB_REPOSITORY': 'fixture/game', 'GITHUB_REF_NAME': 'main'}), \
             patch.object(wait_for_ci.subprocess, 'check_output', side_effect=github), \
             patch.object(wait_for_ci.time, 'monotonic', side_effect=[0, 0, 7000]), \
             patch.object(wait_for_ci.time, 'sleep'), contextlib.redirect_stdout(io.StringIO()):
            wait_for_ci.main()

    def test_exact_source_requires_both_workflows(self):
        self.run_gate()

    def test_skipped_network_checks_do_not_satisfy_release_gate(self):
        with self.assertRaisesRegex(SystemExit, 'missing or skipped'):
            self.run_gate(skipped='LAN authority and ENet')

    def test_each_native_backend_requires_campus_integration(self):
        for job in ('Regression (windowed integration)', 'Regression (Vulkan Mobile integration)'):
            with self.subTest(job=job), self.assertRaisesRegex(SystemExit, 'missing or skipped'):
                self.run_gate(skipped=job)

    def test_failed_network_workflow_blocks_release(self):
        with self.assertRaisesRegex(SystemExit, 'unsuccessful CI'):
            self.run_gate(failed=True)

    def test_success_for_another_commit_is_not_accepted(self):
        with self.assertRaisesRegex(SystemExit, 'Timed out'):
            self.run_gate(stale=True)

    def test_same_head_in_a_different_pr_is_not_accepted(self):
        with self.assertRaisesRegex(SystemExit, 'Timed out'):
            self.run_gate(other_pr=True)

    def test_tree_changed_at_merge(self):
        with self.assertRaisesRegex(SystemExit, 'differs'):
            self.run_gate(wrong_tree=True)

    def test_open_pr_cannot_supply_release_result(self):
        with self.assertRaisesRegex(SystemExit, 'No unique merged PR'):
            self.run_gate(merged=False)
