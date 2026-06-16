# ClaimFlow — Grafana dashboard

`claimflow-overview.json` is a self-contained Grafana 10+ dashboard that visualises
every metric exposed at `GET /metrics` (see `packages/api/src/plugins/metrics.ts`).
It pairs with the alert rules in `../prometheus/alerts.yaml` — the dashboard shows
the same series the rules fire on, so an operator can flip from an alert straight
to the visual context.

## Panels

| Section | Panel | Source |
|---|---|---|
| Header (stat row) | DB connectivity / Uptime / Outbox backlog | `claimflow_db_up`, `claimflow_process_uptime_seconds`, `claimflow_outbox_unpublished_total` |
| Header (stat row) | Metering fail-open (1h) / RLS denials (1h) — both must stay 0 | `claimflow_metering_fail_open_total`, `claimflow_rls_denials_total` |
| Traffic | Request rate by status / p95 latency by route (SLO 250ms) | `claimflow_http_requests_total`, `claimflow_http_request_duration_ms_bucket` |
| Security | Auth failures by kind / RLS denials cumulative | `claimflow_auth_failures_total{kind}`, `claimflow_rls_denials_total` |
| Domain | Claims by status / Audit sessions by decision / pg-boss jobs by state | `claimflow_claims_total`, `claimflow_audit_sessions_total`, `claimflow_queue_jobs_total` |

A template variable `$route` filters the traffic panels — pick a single route
or leave on **All** for the global view.

## Import

### Grafana UI

`Dashboards` → `New` → `Import` → upload `claimflow-overview.json` → pick your
Prometheus datasource at the prompt.

### `grafana-cli` / provisioning

Drop the file into your provisioning directory (commonly
`/etc/grafana/provisioning/dashboards/`) alongside a provider YAML:

```yaml
apiVersion: 1
providers:
  - name: claimflow
    folder: ClaimFlow
    type: file
    options:
      path: /etc/grafana/provisioning/dashboards/claimflow
```

Grafana reloads the JSON on a configurable interval.

## What's NOT on the dashboard

- Per-tenant counters — those are tenant-private and live behind `GET /v1/usage`
  on the API itself (under RLS), not at `/metrics` (which is cross-tenant
  aggregate and gated by `METRICS_AUTH_TOKEN`).
- `usage_drops` — owner-only table; visible via `/v1/usage` filtered by
  `tenant_id` for the calling tenant only.

If you need per-tenant SLOs, expose them via Loki/log mining on the structured
log lines (every line now carries `tenantId` + `principalId` via the pino
mixin) — don't add tenant labels to Prometheus series (high cardinality).
