#!/bin/sh
# The processed Info.plist can survive an incremental build.
plist=$1
cd "$2" || exit 0

modified=false
if [ -e .git ]; then
    # Pin Git to this checkout (including linked worktrees) and leave its index alone.
    export GIT_DIR=.git GIT_WORK_TREE=. GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1
    commit=$(git rev-parse --verify HEAD) &&
        changes=$(git status --porcelain --untracked-files=normal) || commit=
    if [ -n "$changes" ]; then modified=true; fi
else
    commit=$(cat git-commit.txt)
fi

case "$commit" in
    *[!0-9a-fA-F]*) commit= ;;
esac
if [ "${#commit}" -eq 40 ]; then
    plutil -replace ResutGitCommit -string "$commit" "$plist"
    plutil -replace ResutGitModified -bool "$modified" "$plist"
else
    plutil -remove ResutGitCommit "$plist"
    plutil -remove ResutGitModified "$plist"
fi
exit 0
