COMPOSE := docker compose
CLAUDE_SETTINGS := $(HOME)/.claude/settings.json
TELEMETRY_ENV := {"CLAUDE_CODE_ENABLE_TELEMETRY":"1","OTEL_METRICS_EXPORTER":"otlp","OTEL_LOGS_EXPORTER":"otlp","OTEL_EXPORTER_OTLP_PROTOCOL":"grpc","OTEL_EXPORTER_OTLP_ENDPOINT":"http://localhost:4317"}
SERVICE ?=

ALLOY_IMAGE = $(shell yq '.services.alloy.image' compose.yaml)
OTELCOL_IMAGE = $(shell yq '.services.otel-collector.image' compose.yaml)
LOKI_IMAGE = $(shell yq '.services.loki.image' compose.yaml)

.PHONY: up
up:
	$(COMPOSE) up -d

.PHONY: down
down:
	$(COMPOSE) down

.PHONY: clean
clean:
	$(COMPOSE) down -v

.PHONY: logs
logs:
	$(COMPOSE) logs -f $(SERVICE)

.PHONY: setting
setting:
	@mkdir -p $(dir $(CLAUDE_SETTINGS))
	@if [ -f $(CLAUDE_SETTINGS) ]; then cp $(CLAUDE_SETTINGS) $(CLAUDE_SETTINGS).bak; else echo '{}' > $(CLAUDE_SETTINGS); fi
	@jq --argjson env '$(TELEMETRY_ENV)' '.env = (.env // {}) + $$env' $(CLAUDE_SETTINGS) > $(CLAUDE_SETTINGS).tmp && mv $(CLAUDE_SETTINGS).tmp $(CLAUDE_SETTINGS)
	@echo "updated: $(CLAUDE_SETTINGS) (backup: $(CLAUDE_SETTINGS).bak)"

# Auto-collect all check-* targets defined in this Makefile.
CHECK_TARGETS := $(shell grep -oE '^check-[a-z-]+' $(firstword $(MAKEFILE_LIST)))

.PHONY: check
check: $(CHECK_TARGETS)

.PHONY: check-compose
check-compose:
	$(COMPOSE) config -q

.PHONY: check-yaml
check-yaml:
	@set -e; for f in $$(find . -name '*.yaml' -not -path './.git/*'); do yq -e '.' "$$f" > /dev/null || { echo "invalid yaml: $$f"; exit 1; }; done

.PHONY: check-json
check-json:
	@set -e; for f in $$(find . -name '*.json' -not -path './.git/*'); do jq empty "$$f" || { echo "invalid json: $$f"; exit 1; }; done

.PHONY: check-alloy
check-alloy:
	docker run --rm -v $(CURDIR)/alloy/config.alloy:/etc/alloy/config.alloy:ro $(ALLOY_IMAGE) fmt --test /etc/alloy/config.alloy
	docker run --rm -v $(CURDIR)/alloy/config.alloy:/etc/alloy/config.alloy:ro $(ALLOY_IMAGE) validate /etc/alloy/config.alloy

.PHONY: check-otelcol
check-otelcol:
	docker run --rm -v $(CURDIR)/otel-collector/config.yaml:/etc/otelcol-contrib/config.yaml:ro $(OTELCOL_IMAGE) validate --config=/etc/otelcol-contrib/config.yaml

.PHONY: check-loki
check-loki:
	docker run --rm -v $(CURDIR)/loki/config.yaml:/etc/loki/config.yaml:ro $(LOKI_IMAGE) -config.file=/etc/loki/config.yaml -verify-config

.PHONY: check-shell
check-shell:
	shellcheck scripts/*.sh
	shfmt -i 2 -d scripts/

.PHONY: check-actions
check-actions:
	actionlint
