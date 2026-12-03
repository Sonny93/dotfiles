#!/usr/bin/env bash
# PreToolUse hook on the Claude in Chrome tools: refuses calls from the main session, lets subagents through.
set -euo pipefail

readonly BLOCKING_EXIT_STATUS=2
readonly DENY_REASON="Browser tools are refused in the main session. Delegate this browser work to the browser-check subagent with the Agent tool, giving it the URL, what to do or check, and the expected result."

block_unreadable_input() {
    echo "require-browser-check: unreadable hook input, browser call blocked." >&2
    exit "$BLOCKING_EXIT_STATUS"
}

deny_main_session() {
    jq -n --arg reason "$DENY_REASON" '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: $reason
      }
    }'
}

hook_input=$(cat)
agent_id=$(jq -r '.agent_id // empty' <<<"$hook_input") || block_unreadable_input

if [ -n "$agent_id" ]; then
    exit 0
fi

deny_main_session
