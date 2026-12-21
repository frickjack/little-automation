#!/bin/bash
#
# Some helpers for AWS bedrock
#

source "${LITTLE_HOME}/lib/bash/utils.sh"

claude-aws() {
    unset AWS_PROFILE
    claude "$@"
}

opencode-aws() {
    unset AWS_PROFILE
    opencode "$@"
}

if [[ $# -lt 1 ]]; then
    little help bedrock
fi

"$@"
