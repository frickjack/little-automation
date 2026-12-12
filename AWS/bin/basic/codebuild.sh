#!/bin/bash
#
# Some helpers for CI buildspec
#

source "${LITTLE_HOME}/lib/bash/utils.sh"

branch-name() {
    local BRANCH_NAME
    if [ "$CODEBUILD_WEBHOOK_EVENT" = "PULL_REQUEST_MERGED" ] && [ -n "$CODEBUILD_WEBHOOK_BASE_REF" ]; then
        # For PR events, the base ref is the destination branch
        BRANCH_NAME=$(sed 's|refs/heads/||' <<< "$CODEBUILD_WEBHOOK_BASE_REF")
    elif [ -n "$CODEBUILD_WEBHOOK_HEAD_REF" ]; then
        BRANCH_NAME=$(sed 's|refs/heads/||' <<< "$CODEBUILD_WEBHOOK_HEAD_REF")
    elif [ -n "$CODEBUILD_SOURCE_VERSION" ] && [[ "$CODEBUILD_SOURCE_VERSION" != arn:* ]]; then
        BRANCH_NAME=$CODEBUILD_SOURCE_VERSION
    else
        BRANCH_NAME=$(git branch -a --contains HEAD | grep -v 'remotes/origin/HEAD' | head -n 1 | sed 's|^\* ||' | sed 's|remotes/origin/||')
    fi
    echo "$BRANCH_NAME"
}

is-version-num() {
    [[ $1 == 0 || $1 =~ ^[1-9][0-9]*$ ]]
}

tag-name() {
    local major="$1"
    local devMinor="$2"
    local patch="$3"

    is-version-num "$major" || { gen3_log_err "invalid major: $major"; return 1; }
    is-version-num "$devMinor" || { gen3_log_err "invalid devMinor: $devMinor"; return 1; }
    is-version-num "$patch" || { gen3_log_err "invalid patch: $patch"; return 1; }

    [[ $((devMinor % 2)) == 1 ]] || { gen3_log_err "devMinor must be odd: $devMinor"; return 1; }

    local branchName
    local tagName
    branchName="${4:-"$(branch-name)"}" || return 1
    if [[ "main" == "$branchName" ]]; then
        tagName="$major.$((devMinor + 1)).$patch"
    elif [[ "dev" == "$branchName" ]]; then
        tagName="$major.$devMinor.$patch";
    fi
    echo "$tagName"
}

gh-log-filter() {
    awk '/^commit /{ skip="true"; } /^ *$/{ skip="false"; } skip=="false"{ sub(/^ */, ""); print; }'
}

gh-pr-create() {
    local branchName
    branchName="$(git branch --show-current)" || return 1
    local base="dev"
    local -a baseArgs=(--base "$base")
    local -a args=( "$@" )
    local i
    for ((i=0; i < ${#args[@]}; ++i)); do
        local arg="${args[$i]}"
        if [[ "$arg" == "-B" || "$arg" == "--base" ]]; then
            if ((i + 1 < ${#args[@]})); then
                base="${args[$((i + 1))]}"
                baseArgs=()
                ((i += 1))
            fi
        elif [[ "$arg" == --base=* ]]; then
            base="${arg#--base=}"
            baseArgs=()
        elif [[ "$arg" == -B=* ]]; then
            base="${arg#-B=}"
            baseArgs=()
        elif [[ "$arg" == -B?* ]]; then
            base="${arg#-B}"
            baseArgs=()
        fi
    done
    gh pr create "${baseArgs[@]}" "$@" --title "$branchName" --body-file - <<EOM
## Overview

$(git --no-pager log --reverse "origin/$base..HEAD" | gh-log-filter)
EOM
}

gh-main-merge() {
    local tagName="$1"
    [[ "$tagName" =~ ^(0|[1-9][0-9]*)\.([1-9][0-9]*[13579]|[13579])\.(0|[1-9][0-9]*)$ ]] || {
        gen3_log_err "gh-main-merge invalid tag: $tagName"
        return 1
    }
    (
        set -e
        git fetch
        git show-ref --verify --quiet "refs/tags/$tagName" || {
            gen3_log_err "tag does not exist: $tagName"
            return 1
        }
        git checkout main
        git pull --prune
        git checkout -b "chore/merge-$tagName"
        git merge -m "merge $tagName to main" "$tagName"
        git push -u origin "$(git branch --show-current)"
        gh-pr-create --base "main"
    ) 1>&2
}

if [[ $# -lt 1 ]]; then
    little help codebuild
fi

"$@"
