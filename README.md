# CloudForge Linux Ops: Deployment, Monitoring and Recovery

A production-style Linux setup for a Node.js service, built to show the full operations loop: **deploy it safely, watch it, get alerted when it breaks, and recover quickly.**

The service runs under systemd behind Nginx on Ubuntu. Releases switch atomically and roll back automatically if the health check fails. A Prometheus, Alertmanager and Grafana stack watches the app and the host, and a failure drill measures how fast an outage is detected and fixed.

![CI](https://github.com/Gowtham07070/cloudforge-linux-ops/actions/workflows/ci.yml/badge.svg)

## Architecture

```mermaid
flowchart TD
    subgraph Host [Ubuntu server]
      Client[Client] -->|:80| N[Nginx reverse proxy]
      N --> A[CloudForge under systemd, 127.0.0.1:3000]
      REL[/opt/cloudforge/releases/ and current symlink/] -.served by.-> A

      subgraph Mon [Monitoring stack in Docker, localhost only]
        P[Prometheus :9090]
        B[Blackbox exporter :9115]
        NE[Node exporter :9100]
        AM[Alertmanager :9093]
        G[Grafana :3001]
      end
      P -->|scrape /metrics| A
      P --> NE
      P --> B
      B -->|probe /health| A
      P -->|rules| AM
      G --> P
    end
    AM -->|webhook| L[Alert logger or email/Slack]
    D[deploy.sh] -->|new release, switch symlink, health check| REL
    D -.on failure.-> R[Automatic rollback]
```

## What this demonstrates

| Area | Implementation |
|---|---|
| Release management | Timestamped release directories, atomic symlink switch, retention of the newest N releases |
| Automatic rollback | `deploy.sh` restores the previous release if `/health` fails after a deploy; `rollback.sh` for manual rollback |
| Least privilege | Dedicated `nologin` service account, sudo allowed only for restarting this one service |
| systemd hardening | `NoNewPrivileges`, `ProtectSystem=strict`, `ProtectHome`, `PrivateTmp`, `MemoryMax`, `Restart=on-failure` |
| Reverse proxy and firewall | Nginx upstream with forwarded headers and timeouts; UFW allows only SSH and HTTP |
| Backups | Archive of config and current release with SHA-256 checksum, verification, retention |
| Metrics | App `/metrics`, Node exporter for CPU, memory and disk, Blackbox exporter probing `/health` like a user would |
| Alerting | Six alert rules including a disk-fill **prediction** (`predict_linear`), routed through Alertmanager |
| Dashboards | Provisioned Grafana dashboard: app and probe status, uptime, request rate, probe latency, CPU, memory, disk |
| Secure by default | Every monitoring service listens on `127.0.0.1` only; Grafana refuses to start without an admin password |
| Incident practice | `failure-drill.sh` measures time to detect and time to recover; runbook and report template included |
| Testing and CI | Deploy, rollback, backup, drill and alert-logger tests; ShellCheck; `promtool` and `amtool` validate the monitoring config |

## Repository layout

```
app/                         Express service (/, /health, /metrics)
scripts/
  setup-server.sh            One-time server provisioning (idempotent)
  deploy.sh  rollback.sh     Releases and rollback
  backup.sh  healthcheck.sh  Backups and cron health check
  failure-drill.sh           Outage simulation with timing
config/                      systemd unit, Nginx site, logrotate, crontab example
monitoring/
  docker-compose.yml         Prometheus, Alertmanager, Grafana, exporters
  prometheus/                prometheus.yml and alert-rules.yml
  alertmanager/  blackbox/   Routing and probe configuration
  grafana/                   Provisioned datasource and dashboard
  alert-logger.py            Prints alerts to the terminal for drills
docs/
  RUNBOOK.md                 One section per alert: meaning, checks, fixes
  INCIDENT-REPORT-TEMPLATE.md
tests/                       Shell tests (stubbed, no root or Docker needed)
```

## Quick start

Needs an Ubuntu machine you can safely experiment on, with sudo and Docker.

**1. Provision the server (once)**

```bash
sudo ./scripts/setup-server.sh
```

**2. Package and deploy a release**

```bash
tar -czf release.tar.gz app package.json package-lock.json
./scripts/deploy.sh release.tar.gz
curl http://127.0.0.1/health          # through Nginx
```

**3. Start monitoring**

```bash
export GRAFANA_ADMIN_PASSWORD='choose-a-password'
docker compose -f monitoring/docker-compose.yml up -d
```

Open Prometheus at `http://127.0.0.1:9090/targets` (all targets should be UP) and Grafana at `http://127.0.0.1:3001`, dashboard **CloudForge overview**.

**4. Watch alerts in a second terminal**

```bash
python3 monitoring/alert-logger.py
```

**5. Run the failure drill**

```bash
./scripts/failure-drill.sh
```

The drill stops the service, waits for `CloudForgeDown` to fire, restores the service and prints:

```
Time to detect (outage -> alert firing): ... s
Time to recover (outage -> healthy):     ... s
```

Copy `docs/INCIDENT-REPORT-TEMPLATE.md`, fill it in with your real numbers, and keep it with the repo.

## Alerts

| Alert | Fires when | Severity |
|---|---|---|
| `CloudForgeDown` | App cannot be scraped for 1 minute | critical |
| `HealthProbeFailing` | `/health` does not return 200 for 1 minute | critical |
| `HighCPU` | CPU above 85% for 10 minutes | warning |
| `HighMemory` | Memory above 90% for 10 minutes | warning |
| `DiskSpaceLow` | Under 15% free on a filesystem for 10 minutes | warning |
| `DiskWillFillWithin24h` | Linear trend of the last 6 hours reaches zero within 24 hours | warning |

Each one has a section in [docs/RUNBOOK.md](docs/RUNBOOK.md).

## Design decisions

- **Two kinds of "is it up" signal.** The scrape (`up`) says the process answers metrics. The black-box probe says a user-style request to `/health` succeeds. They fail for different reasons, so having both shortens diagnosis.
- **Predictive disk alert.** A fixed threshold only warns when you are already in trouble. `predict_linear` warns a day early, while there is time to act.
- **Host networking for the monitoring stack.** The app listens on `127.0.0.1` only, so the containers share the host network to reach it. To keep that safe, every monitoring service binds to `127.0.0.1` as well.
- **Symlink switching for releases.** The switch is one atomic rename, so there is never a half-updated application directory and rollback is just pointing the link back.
- **Drill as code.** Writing the outage down as a script makes detection time a number you can improve, rather than an opinion.

## Known limitations

- Single server, with a brief restart on every deploy. There is no high availability here; the companion AWS project covers that.
- Alerts go to a local logger. For real notifications, replace the receiver in `monitoring/alertmanager/alertmanager.yml` with email, Slack or Telegram.
- No log aggregation (for example Loki). Logs stay in journald and Nginx files.
- The monitoring stack uses Docker; the application itself deliberately runs directly under systemd.

## Troubleshooting

| Symptom | Likely cause and fix |
|---|---|
| Grafana will not start | `GRAFANA_ADMIN_PASSWORD` is not exported in the shell running `docker compose` |
| Prometheus target `cloudforge` is DOWN | App not running or not on `127.0.0.1:3000`: `systemctl status cloudforge` |
| Port 3000 or 3001 already in use | The app uses 3000 and Grafana 3001; stop whatever else holds them (`ss -ltnp`) |
| `DiskSpaceLow` fires straight away | The machine really is above 85% used; clean up or raise the threshold for your environment |
| Drill reports `NOT DETECTED` | Prometheus is not scraping the app, or `for: 1m` plus the scrape interval exceeds `DETECT_TIMEOUT` |

## Run the tests

```bash
./tests/test_deploy.sh          # deploy, rollback, retention, backup, health check
./tests/test_failure_drill.sh   # drill logic with a stubbed Prometheus and app
./tests/test_alert_logger.sh
```

## License

MIT
