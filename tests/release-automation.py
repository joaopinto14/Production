#!/usr/bin/env python3
"""Exercise release failure gates without registry or repository writes."""
import base64
import importlib.util
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('automation', ROOT / 'scripts/release-automation.py')
automation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(automation)
spec = importlib.util.spec_from_file_location('notes', ROOT / 'scripts/release-notes.py')
notes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notes)
spec = importlib.util.spec_from_file_location('settings', ROOT / 'scripts/configure-repository.py')
settings = importlib.util.module_from_spec(spec)
spec.loader.exec_module(settings)
MAIN, CANDIDATE, MERGE = 'a' * 40, 'b' * 40, 'c' * 40
REPO = 'owner/production'


class PolicyTests(unittest.TestCase):
    def test_ci_is_read_only_and_release_owns_publication(self):
        workflows = ROOT / '.github/workflows'
        ci = (workflows / 'ci.yml').read_text()
        self.assertIn('contents: read', ci)
        self.assertNotIn(': write', ci)
        for token in ('release-automation.py', 'promote-release.py', '--push', 'gh release'):
            self.assertNotIn(token, ci)
        release = (workflows / 'release.yml').read_text()
        for token in ('workflow_run:', 'workflows: [CI]', 'branches: [main]',
                      "workflow_run.conclusion == 'success'", 'release-automation.py prepare',
                      'promote-release.py'):
            self.assertIn(token, release)

    def test_no_scheduled_updates(self):
        for workflow in (ROOT / '.github/workflows').glob('*.y*ml'):
            self.assertNotRegex(workflow.read_text(), r'(?m)^\s*schedule\s*:', workflow.name)
        self.assertNotIn('can_approve_pull_request_reviews', Path(settings.__file__).read_text())


    def test_previous_version_is_numeric_and_published_not_an_unreleased_tag(self):
        self.assertEqual(automation.previous_version('2.0.11', ['2.0.2', '2.0.9', '2.0.10']), '2.0.10')
        with self.assertRaises(ValueError):
            automation.previous_version('2.0.4', ['2.0.4', '2.1.0'])
        for value in ('2.0.4-rc.1', 'v2.0.4', '02.0.4', '2.0.4\n'):
            with self.subTest(value=value), self.assertRaises(ValueError):
                automation.version(value)

    def test_drafts_prereleases_and_non_version_tags_are_excluded(self):
        releases = [dict(tag_name='v2.0.4', draft=False, prerelease=False),
                    dict(tag_name='v2.1.0', draft=True, prerelease=False),
                    dict(tag_name='v2.1.0', draft=False, prerelease=True),
                    dict(tag_name='other', draft=False, prerelease=False)]
        with patch.object(automation, 'api', return_value=releases):
            self.assertEqual(automation.published_versions(REPO), ['2.0.4'])

    def test_previous_command_uses_docker_hub_baseline_without_github_release(self):
        releases = [dict(tag_name='v2.0.3', draft=False, prerelease=False),
                    dict(tag_name='v2.0.5', draft=True, prerelease=False),
                    dict(tag_name='v2.0.6', draft=False, prerelease=True)]
        with patch.object(automation, 'api', return_value=releases), \
                patch.object(sys, 'argv', ['release-automation.py', '--repository', REPO,
                                           'previous', '--version', '2.1.0']), \
                patch.object(sys, 'stdout', new_callable=io.StringIO) as output:
            automation.main()
            self.assertEqual(output.getvalue(), 'previous_version=2.0.4\n')
            self.assertEqual(automation.published_versions(REPO), ['2.0.3'])

    def test_docker_hub_baseline_never_overrides_newer_releases_or_compares_to_itself(self):
        self.assertEqual(automation.previous_version('2.0.4', ['2.0.3']), '2.0.3')
        self.assertEqual(automation.previous_version('2.1.0', ['2.0.4']), '2.0.4')
        self.assertEqual(automation.previous_version('2.1.0', ['2.0.10']), '2.0.10')
        self.assertEqual(automation.previous_version('2.1.1', ['2.1.0']), '2.1.0')

    def test_only_explicit_404_is_treated_as_absent(self):
        for error in ('gh: Not Found (HTTP 404)', 'gh: unauthorized (HTTP 401)', 'connection timeout'):
            result = subprocess.CompletedProcess([], 1, '', error)
            with self.subTest(error=error), patch.object(automation.subprocess, 'run', return_value=result):
                if '(HTTP 404)' in error:
                    self.assertIsNone(automation.api(REPO, 'git/ref/tags/v2.1.0', missing=True))
                else:
                    with self.assertRaises(RuntimeError):
                        automation.api(REPO, 'git/ref/tags/v2.1.0', missing=True)


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        (self.root / 'VERSION').write_text('2.1.0\n')
        for name, value in (('main_revision', MAIN), ('published_versions', ['2.0.4'])):
            mock = patch.object(automation, name, return_value=value)
            mock.start()
            self.addCleanup(mock.stop)
        mock = patch.object(automation.subprocess, 'check_output', return_value=MAIN + '\n')
        mock.start()
        self.addCleanup(mock.stop)

    def test_prepare_continues_in_the_same_workflow_without_dispatching_another_run(self):
        with patch.object(automation, 'api', return_value=None) as api:
            result = automation.prepare_release(REPO, MAIN, self.root)
        self.assertEqual(result, dict(tag='v2.1.0', revision=MAIN))
        writes = [call.args for call in api.call_args_list if len(call.args) > 2]
        self.assertEqual(writes, [(REPO, 'git/refs', 'POST', {'ref': 'refs/tags/v2.1.0', 'sha': MAIN})])

    def test_prepare_outputs_the_original_source_and_leaves_skipped_runs_empty(self):
        for result in (dict(tag='v2.1.0', revision=CANDIDATE), None):
            output = self.root / 'output'
            output.write_text('')
            with self.subTest(result=result), patch.object(sys, 'argv', [
                    'release-automation.py', '--repository', REPO, 'prepare',
                    '--revision', MAIN, '--output', str(output)]), \
                    patch.object(automation, 'prepare_release', return_value=result) as start:
                automation.main()
            start.assert_called_once_with(REPO, MAIN)
            self.assertEqual(output.read_text(), f'tag=v2.1.0\nrevision={CANDIDATE}\n' if result else '')

    def test_published_version_and_superseded_ci_never_dispatch(self):
        for name, value in (('published_versions', ['2.0.4', '2.1.0']), ('main_revision', MERGE)):
            with self.subTest(name=name), patch.object(automation, name, return_value=value), \
                    patch.object(automation, 'api') as api:
                automation.prepare_release(REPO, MAIN, self.root)
                api.assert_not_called()

    def test_conflicting_existing_tag_is_never_moved_or_rebuilt(self):
        with patch.object(automation, 'api', side_effect=[
                {'object': {'type': 'commit', 'sha': CANDIDATE}},
                {'status': 'diverged', 'merge_base_commit': {'sha': MERGE}}]) as api:
            with self.assertRaisesRegex(ValueError, 'immutable tag'):
                automation.prepare_release(REPO, MAIN, self.root)
        self.assertEqual(api.call_count, 2)
        self.assertTrue(all(len(call.args) == 2 for call in api.call_args_list))

    def test_older_tag_on_main_resumes_original_source_without_moving_it(self):
        for annotated in (False, True):
            responses = ([{'object': {'type': 'tag', 'sha': MERGE}}] if annotated else []) + [
                {'object': {'type': 'commit', 'sha': CANDIDATE}},
                {'status': 'ahead', 'merge_base_commit': {'sha': CANDIDATE}},
                {'content': base64.b64encode(b'2.1.0\n').decode()}, None]
            with self.subTest(annotated=annotated), patch.object(automation, 'api', side_effect=responses) as api:
                automation.prepare_release(REPO, MAIN, self.root)
            reads = [call.args[1] for call in api.call_args_list if len(call.args) == 2]
            self.assertIn(f'compare/{CANDIDATE}...{MAIN}', reads)
            self.assertIn('contents/VERSION?ref=' + CANDIDATE, reads)
            self.assertTrue(all(len(call.args) == 2 for call in api.call_args_list))

    def test_recovery_rejects_wrong_tag_version_and_unproven_ancestry(self):
        for comparison, tag_version in (
                ({'status': 'ahead', 'merge_base_commit': {'sha': MERGE}}, b'2.1.0'),
                ({'status': 'ahead', 'merge_base_commit': {'sha': CANDIDATE}}, b'2.0.4')):
            responses = [{'object': {'type': 'commit', 'sha': CANDIDATE}}, comparison,
                         {'content': base64.b64encode(tag_version).decode()}]
            with self.subTest(comparison=comparison), patch.object(automation, 'api', side_effect=responses) as api:
                with self.assertRaisesRegex(ValueError, 'immutable tag'):
                    automation.prepare_release(REPO, MAIN, self.root)
            self.assertTrue(all(len(call.args) == 2 for call in api.call_args_list))

    def test_main_advancing_during_preparation_prevents_dispatch(self):
        with patch.object(automation, 'main_revision', side_effect=[MAIN, MERGE]), \
                patch.object(automation, 'api', side_effect=[
                    {'object': {'type': 'commit', 'sha': MAIN}}]) as api:
            automation.prepare_release(REPO, MAIN, self.root)
        self.assertEqual(api.call_count, 1)

    def test_matching_annotated_tag_can_resume_publication(self):
        with patch.object(automation, 'api', side_effect=[
                {'object': {'type': 'tag', 'sha': CANDIDATE}},
                {'object': {'type': 'commit', 'sha': MAIN}}]) as api:
            result = automation.prepare_release(REPO, MAIN, self.root)
        self.assertEqual(result, dict(tag='v2.1.0', revision=MAIN))
        self.assertTrue(all(len(call.args) == 2 for call in api.call_args_list))


class SourceNotesTests(unittest.TestCase):
    def test_real_git_diff_includes_added_changed_removed_and_commits(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args):
                return subprocess.check_output(['git', '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', *args], cwd=root).decode().strip()
            git('init', '-q')
            for name in ('modified', 'removed'):
                (root / name).write_text('old\n')
            git('add', '.')
            git('commit', '-qm', 'Previous release')
            git('tag', 'v2.0.4')
            (root / 'modified').write_text('new\n')
            (root / 'removed').unlink()
            (root / 'added').write_text('added\n')
            git('add', '-A')
            git('commit', '-qm', 'Update package inventory')
            git('tag', 'v2.1.0')
            revision = git('rev-parse', 'HEAD')
            report = notes.source_changes(root, REPO, '2.0.4', '2.1.0', revision)
            self.assertEqual({item['change']: item['path'] for item in report['files']},
                             {'A': 'added', 'M': 'modified', 'D': 'removed'})
            rendered = notes.markdown(report)
            self.assertIn('compare/v2.0.4...v2.1.0', rendered)
            self.assertIn('Update package inventory', rendered)
            self.assertIn('### Added files', rendered)
            with self.assertRaisesRegex(ValueError, 'does not match'):
                notes.source_changes(root, REPO, '2.0.4', '2.1.0', MAIN)


class RepositorySettingsTests(unittest.TestCase):
    def test_existing_reviews_are_preserved(self):
        protection = dict(required_pull_request_reviews=dict(required_approving_review_count=2,
                          dismiss_stale_reviews=True, require_code_owner_reviews=True),
                          enforce_admins={'enabled': True}, allow_force_pushes={'enabled': False})
        payload = settings.initial_protection(protection, {'strict': True})
        self.assertEqual(payload['required_pull_request_reviews'], protection['required_pull_request_reviews'])
        self.assertTrue(payload['enforce_admins'])
        self.assertFalse(payload['allow_force_pushes'])


if __name__ == '__main__':
    unittest.main()
