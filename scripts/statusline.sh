#!/bin/bash
input=$(cat)

STAMP="${TMPDIR:-/tmp}/cc-o11y-rate-limit.stamp"
# ok/fail of the last push; downstream display scripts can read it to detect outages
STATUS="${TMPDIR:-/tmp}/cc-o11y-push.status"
# last accepted value per window, shared across sessions (freshness-filter baseline)
STATE="${TMPDIR:-/tmp}/cc-o11y-rate-limit.state.json"

# Debounce concurrent sessions: skip if pushed within the last 10s. Checked
# before any jq spawn since the statusline redraws frequently.
if [ -n "$(find "$STAMP" -newermt '-10 seconds' 2>/dev/null)" ]; then
  printf '%s\n' "$input"
  exit 0
fi

# Freshness filter: rate_limits is a snapshot from the session's last API
# response, so idle sessions push stale values that roll metrics backwards.
# Using resets_at as a logical clock (used_percentage is monotonically
# non-decreasing within a window period), drop samples older than the last
# accepted value, per window.
state=$(jq -c . "$STATE" 2>/dev/null || echo '{}')
accepted=$(echo "$input" | jq -c --argjson state "$state" '
  .rate_limits // {} | to_entries
  | map(select(.value.used_percentage != null)
      | select($state[.key] == null
          or (.value.resets_at // 0) > ($state[.key].resets_at // 0)
          or ((.value.resets_at // 0) == ($state[.key].resets_at // 0)
              and .value.used_percentage >= $state[.key].used_percentage))
      | {key: .key, value: {used_percentage: .value.used_percentage, resets_at: .value.resets_at}})
  | from_entries
')

metrics=$(echo "$accepted" | jq -r '
  to_entries[] |
  "claude_code_rate_limit_used_percent{window=\"\(.key)\"} \(.value.used_percentage)",
  (select(.value.resets_at != null) |
    "claude_code_rate_limit_resets_at_timestamp_seconds{window=\"\(.key)\"} \(.value.resets_at)")
')

# If every window was filtered out, leave state and stamp untouched so a
# stale session doesn't block a fresher one from pushing.
if [ -n "$metrics" ]; then
  echo "$state" | jq -c --argjson accepted "$accepted" '. + $accepted' >"$STATE.tmp.$$" && mv "$STATE.tmp.$$" "$STATE"
  touch "$STAMP"
  (if curl -fsS --max-time 1 -X POST --data-binary "$metrics" \
    http://localhost:8428/api/v1/import/prometheus >/dev/null 2>&1; then
    echo ok >"$STATUS"
  else
    echo fail >"$STATUS"
  fi) &
fi

printf '%s\n' "$input"
