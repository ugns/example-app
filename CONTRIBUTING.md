# Contributing

This repository is an educational reference application. Keep changes small, focused,
and justified by the infrastructure teaching objectives.

Use a branch and pull request for all changes. Do not commit directly to main.
Follow [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)
for each commit subject and PR title: `type(optional-scope): description`.
Allowed types are feat, fix, docs, style, refactor, perf, test, build, ci, chore, and revert.
Use an exclamation mark or BREAKING CHANGE footer for breaking changes. The original
repository initialization commit is exempt.

Describe the change, motivation, tests, and known limitations in the PR body.
Run the checks from the README, review CI results, and squash merge only after approval.
The PR title and body become the default squash commit message. Verify main after merge.

Renovate manages dependency updates. Review its proposed changes and lockfile changes;
do not enable automatic merging until explicitly agreed. Keep workflow permissions
minimal and pin actions to full commit SHAs.

The application owns code, dependencies, tests, image packaging and release artifacts.
Host configuration, networking, volumes and deployment policies belong in
[example-infrastructure](https://github.com/ugns/example-infrastructure).
Releases and visibility changes require maintainer approval.

Report suspected vulnerabilities through the private channels described in
[SECURITY.md](SECURITY.md), not through public issues or pull requests.
