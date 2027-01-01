#!/usr/bin/env python3
"""Request releases only after successful main CI."""
import argparse
import base64
import json
import os
from pathlib import Path
import re
import subprocess


STABLE = re.compile(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")


def version(value):
    if not STABLE.fullmatch(value):
        raise ValueError("Expected a stable X.Y.Z version")
    return tuple(map(int, value.split('.')))


def api(repository, path, method="GET", payload=None, missing=False):
    command = ["gh", "api", f"repos/{repository}/{path}", "--method", method]
    if payload is not None:
        command += ["--input", "-"]
    result = subprocess.run(command, input=json.dumps(payload) if payload is not None else None,
                            capture_output=True, text=True)
    if result.returncode:
        if missing and "(HTTP 404)" in result.stderr:
            return None
        raise RuntimeError(result.stderr.strip())
    return json.loads(result.stdout) if result.stdout.strip() else None


def published_versions(repository):
    result = []
    page = 1
    while True:
        releases = api(repository, f"releases?per_page=100&page={page}")
        for release in releases:
            tag = release['tag_name']
            if (not release['draft'] and not release['prerelease'] and tag.startswith('v')
                    and STABLE.fullmatch(tag[1:])):
                result.append(tag[1:])
        if len(releases) < 100:
            return sorted(set(result), key=version)
        page += 1


def previous_version(current, published):
    # All six 2.0.4 images shipped on Docker Hub without a public GitHub
    # Release. Count that verified baseline only for comparisons. An arbitrary
    # Git tag can still be a reserved, unpublished candidate.
    comparison_versions = set(published) | {'2.0.4'}
    prior = [item for item in comparison_versions if version(item) < version(current)]
    if not prior:
        raise ValueError("No previous published stable release for package comparison")
    return max(prior, key=version)


def main_revision(repository):
    return api(repository, "git/ref/heads/main")['object']['sha']


def prepare_release(repository, revision, root=Path('.')):
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("Expected a full commit SHA")
    if subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip() != revision:
        raise ValueError("Checkout does not match the tested revision")
    if main_revision(repository) != revision:
        print("main advanced after this CI run; the newer revision must pass its own CI.")
        return
    current = (root / 'VERSION').read_text().strip()
    version(current)
    published = published_versions(repository)
    if current in published:
        print(f"{current} is already published; no release requested.")
        return
    if published and version(current) <= version(published[-1]):
        raise ValueError("Automatic releases must be newer than the latest published version")
    previous_version(current, published)
    tag = f'v{current}'
    release_revision = revision
    reference = api(repository, f'git/ref/tags/{tag}', missing=True)
    if reference is None:
        api(repository, 'git/refs', 'POST', {'ref': f'refs/tags/{tag}', 'sha': revision})
    else:
        target = reference['object']
        for _ in range(8):
            if target['type'] == 'commit':
                break
            if target['type'] != 'tag':
                raise ValueError("Release tag does not identify a commit")
            target = api(repository, f"git/tags/{target['sha']}")['object']
        if target['type'] != 'commit' or not re.fullmatch(r'[0-9a-f]{40}', target['sha']):
            raise ValueError("Release tag does not identify a complete commit SHA")
        if target['sha'] != revision:
            # A newer main commit must never replace an already reserved source.
            # Resume that original source only when it is part of reviewed main.
            comparison = api(repository, f"compare/{target['sha']}...{revision}")
            if (comparison.get('status') != 'ahead'
                    or comparison.get('merge_base_commit', {}).get('sha') != target['sha']):
                raise ValueError("Existing immutable tag is outside main history; review it or use a new version")
            item = api(repository, 'contents/VERSION?ref=' + target['sha'])
            if base64.b64decode(item['content']).decode().strip() != current:
                raise ValueError("Existing immutable tag does not match VERSION")
            print(f"Recovering {tag} at its original commit {target['sha']}; newer main changes are not included.")
        release_revision = target['sha']
    if main_revision(repository) != revision:
        print("main advanced while preparing the release; its newer CI must complete first.")
        return
    print(f"Prepared Release for {tag} at {release_revision}.")
    return dict(tag=tag, revision=release_revision)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--repository', default=os.environ.get('GITHUB_REPOSITORY'))
    sub = parser.add_subparsers(dest='command', required=True)
    prepare = sub.add_parser('prepare')
    prepare.add_argument('--revision', required=True)
    prepare.add_argument('--output', type=Path, required=True)
    previous = sub.add_parser('previous')
    previous.add_argument('--version', required=True)
    args = parser.parse_args()
    if not args.repository or not re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+', args.repository):
        parser.error('Provide --repository OWNER/REPO or GITHUB_REPOSITORY')
    if args.command == 'prepare':
        result = prepare_release(args.repository, args.revision)
        if result:
            with args.output.open('a') as output:
                output.write(f"tag={result['tag']}\nrevision={result['revision']}\n")
    elif args.command == 'previous':
        print('previous_version=' + previous_version(args.version, published_versions(args.repository)))


if __name__ == '__main__':
    main()
