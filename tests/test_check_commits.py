import pytest

from scripts.check_commits import PATTERN


@pytest.mark.parametrize(
    "subject",
    [
        "feat: implement the counter",
        "fix(sqlite): serialize initialization",
        "build(deps): lock dependencies",
        "ci: validate the pull request",
        "chore(deps): update dependencies",
        "feat(api)!: change the response",
        "revert: revert an earlier change",
    ],
)
def test_valid_subject(subject):
    assert PATTERN.fullmatch(subject)


@pytest.mark.parametrize(
    "subject",
    [
        "Initial commit",
        "Merge branch main",
        "Update dependencies",
        "feat:",
        "feat: ",
        "feat(): description",
        "feat(scope):description",
        "unknown: description",
        "feat: line one\nline two",
    ],
)
def test_invalid_subject(subject):
    assert not PATTERN.fullmatch(subject)
