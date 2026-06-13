# cc-o11y-stack

A local observability stack for Claude Code.

## Architecture

![Architecture](architecture.svg)

### Subscription usage limit collection (via statusline)

Subscription (Pro/Max) usage limits are not included in OTel telemetry, so they are collected through the [statusline](https://code.claude.com/docs/en/statusline).  
The JSON that Claude Code passes to the statusline script's stdin officially contains `rate_limits` (`used_percentage` and `resets_at` for the `five_hour` / `seven_day` windows). 
`scripts/statusline.sh` extracts these values and pushes them to the VictoriaMetrics push API (`/api/v1/import/prometheus`) as:

- `claude_code_rate_limit_used_percent{window=...}`
- `claude_code_rate_limit_resets_at_timestamp_seconds{window=...}`

## Required tools

- Docker (Compose v2)
- `jq` — used by `make setting` and `scripts/statusline.sh`
- [aqua](https://aquaproj.github.io/) — manages `yq` / `shellcheck` / `shfmt` / `actionlint`
  used by `make check` (install with `aqua i -l`; only needed for that target)

## Setup

### 1. Configure Claude Code telemetry

```bash
make setting
```

This merges the following into the `env` of `~/.claude/settings.json`
(the existing file is backed up to `.bak` first):

```json
{
  "env": {
    "CLAUDE_CODE_ENABLE_TELEMETRY": "1",
    "OTEL_METRICS_EXPORTER": "otlp",
    "OTEL_LOGS_EXPORTER": "otlp",
    "OTEL_EXPORTER_OTLP_PROTOCOL": "grpc",
    "OTEL_EXPORTER_OTLP_ENDPOINT": "http://localhost:4317"
  }
}
```

### 2. (Optional) Register the statusline for usage limit collection

Add to `~/.claude/settings.json`, piping into your own display script:

```json
{
  "statusLine": {
    "type": "command",
    "command": "/path/to/cc-o11y-stack/scripts/statusline.sh | ~/.claude/my-statusline.sh",
    "refreshInterval": 60
  }
}
```

Do not register `statusline.sh` alone — it passes the raw JSON through to stdout, so without a display script the JSON itself would show up in the statusline.

## Running the stack

```bash
# Start all services
make up

# Open the dashboards ("Claude Code" and "Docker Compose Services" are auto-provisioned)
open http://localhost:3000
```

Use Claude Code as usual — metrics are exported every 60 seconds and logs every 5 seconds by default.

```bash
# Follow logs (narrow with SERVICE=<name>)
make logs

# Stop (data is kept in named volumes)
make down

# Stop and delete all data
make clean
```

## Validating configuration

```bash
make check
```

Validates every config file and fails if any formatter would produce a diff:

- `compose.yaml` — `docker compose config`
- All YAML / JSON files — syntax check with `yq` / `jq`
- `alloy/config.alloy` — `alloy fmt --test` and `alloy validate`
- `otel-collector/config.yaml` — `otelcol validate`
- `loki/config.yaml` — `loki -verify-config`
- `scripts/*.sh` — `shellcheck` and `shfmt -d`
