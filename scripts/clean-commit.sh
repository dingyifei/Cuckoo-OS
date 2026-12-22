# Read by turbo-gate.sh and turbo-package.sh (source), which set REPO first, clear git's own variables and turn replacement objects off.
# clean_commit prints the commit that is checked out, when it is exactly what the working tree holds. A git that cannot say is a no, and
# so is a file whose changes git is told not to show: assume-unchanged (a lower-case letter in ls-files -v) or skip-worktree (S).
clean_commit() {
  local changes files hidden
  changes=$(git -C "$REPO" status --porcelain --untracked-files=all) || { echo 'git status failed' >&2; return 1; }
  [[ -z $changes ]] || { printf 'the checkout has changes or untracked files:\n%s\n' "$changes" >&2; return 1; }
  files=$(git -C "$REPO" ls-files -v) || { echo 'git ls-files failed' >&2; return 1; }
  hidden=$(LC_ALL=C grep '^[a-zS]' <<<"$files" || true)
  [[ -z $hidden ]] || { printf 'git is told to ignore changes to these files (git update-index --no-assume-unchanged --no-skip-worktree):\n%s\n' "$hidden" >&2; return 1; }
  git -C "$REPO" rev-parse --verify 'HEAD^{commit}'
}
