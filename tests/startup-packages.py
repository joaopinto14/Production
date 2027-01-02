#!/usr/bin/env python3
"""Exercise startup validation, failure handling, privilege drop and literal argv."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class StartupPackages(unittest.TestCase):
    def run_startup(self, packages, uid="0", apk_status="0", command="php", stdout=subprocess.PIPE):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            commands = {
                "id": 'printf "%s\\n" "$TEST_UID"',
                "chown": 'printf "chown:%s:%s\\n" "$1" "$2" >&2',
                "apk": 'printf "apk:"; printf "<%s>" "$@"; printf "\\n"; exit "$APK_STATUS"',
                "su-exec": 'printf "drop:<%s>\\n" "$1"; shift; exec "$@"',
                "tini": 'printf "tini:"; printf "<%s>" "$@"; printf "\\n"',
            }
            for name, body in commands.items():
                path = root / name
                path.write_text('#!/bin/sh\n' + body + '\n')
                path.chmod(0o755)
            source = Path('entrypoint/production.sh').read_text()
            for name in ('su-exec', 'tini'):
                source = source.replace('/sbin/' + name, str(root / name))
            script = root / 'startup'
            script.write_text(source)
            env = dict(os.environ, PATH=f'{root}:' + os.environ['PATH'],
                       EXTRA_PACKAGES=packages, TEST_UID=uid, APK_STATUS=apk_status)
            return subprocess.run(['sh', str(script), command, 'literal * argument'],
                                  env=env, stdout=stdout, stderr=subprocess.PIPE, text=True)

    def test_root_web_only_changes_anonymous_log_pipes(self):
        result = self.run_startup('curl', command='/usr/local/bin/production-runtime')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr.splitlines(), [
            'chown:www:www:/proc/self/fd/1',
            'chown:www:www:/proc/self/fd/2',
        ])
        with tempfile.TemporaryFile() as output:
            result = self.run_startup('', command='production-runtime', stdout=output)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr.splitlines(), ['chown:www:www:/proc/self/fd/2'])

    def test_install_and_drop_preserves_arguments(self):
        result = self.run_startup('curl\n git')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('apk:<add><--no-cache><--><curl><git>', result.stdout)
        self.assertIn('drop:<www:www>', result.stdout)
        self.assertNotIn('chown:', result.stderr)
        self.assertIn('<php><literal * argument>', result.stdout)
        self.assertLess(result.stdout.index('apk:'), result.stdout.index('drop:'))

    def test_invalid_inputs_never_install_or_start(self):
        for packages in ('--help', 'curl;id', '$(id)', '*', 'curl https://example.org/pkg.apk', '   ', 'curl=1'):
            with self.subTest(packages=packages):
                result = self.run_startup(packages)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, '')

    def test_requires_root(self):
        result = self.run_startup('curl', uid='10001')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, '')

    def test_install_failure_stops_startup(self):
        result = self.run_startup('curl', apk_status='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('tini:', result.stdout)
        self.assertNotIn('drop:', result.stdout)

    def test_default_nonroot_and_explicit_root(self):
        for uid in ('10001', '0'):
            result = self.run_startup('', uid=uid)
            self.assertEqual(result.returncode, 0)
            self.assertNotIn('apk:', result.stdout)
            self.assertEqual('drop:' in result.stdout, uid == '0')
            self.assertIn('tini:', result.stdout)


if __name__ == '__main__':
    unittest.main()
