# Runbook

One section per alert. Each says what the alert means, how to confirm it, the usual causes and the fix.
Alert names match `monitoring/prometheus/alert-rules.yml`.

General first steps for any incident:

1. Note the time the alert fired.
2. Confirm it from the server, not only from the dashboard.
3. Fix the problem, then confirm recovery with a command, not an assumption.
4. Write down what happened (see `INCIDENT-REPORT-TEMPLATE.md`).

## CloudForgeDown

**Meaning:** Prometheus cannot scrape the app's `/metrics` endpoint. The process is down or not listening.

```bash
systemctl status cloudforge
sudo journalctl -u cloudforge -n 50 --no-pager
ss -ltnp | grep 3000
curl -i http://127.0.0.1:3000/health
```

| What you see | Likely cause | Fix |
|---|---|---|
| `inactive (dead)` | Service was stopped | `sudo systemctl start cloudforge` |
| `failed`, exit code in the log | App crashed on start (bad config, missing dependency) | Read the journal, fix, `sudo systemctl restart cloudforge` |
| Active but nothing on port 3000 | `PORT`/`HOST` in `/etc/cloudforge/cloudforge.env` changed | Restore the value, restart |
| Failure began right after a deploy | Bad release | `./scripts/rollback.sh` |

## HealthProbeFailing

**Meaning:** The black-box probe cannot get HTTP 200 from `/health`. The process may be up but unhealthy, or the probe itself is broken.

```bash
curl -i http://127.0.0.1:3000/health
curl -s http://127.0.0.1:9115/probe?target=http://127.0.0.1:3000/health\&module=http_2xx | grep probe_
docker compose -f monitoring/docker-compose.yml ps
```

If `CloudForgeDown` is also firing, handle that first. If only this one fires, check the blackbox-exporter container and its config.

## HighCPU

**Meaning:** Average CPU above 85% for 10 minutes.

```bash
top -o %CPU
ps aux --sort=-%cpu | head
uptime
```

Find the process. If it is CloudForge, look for a runaway loop or a traffic spike in the access log: `sudo tail -n 200 /var/log/nginx/cloudforge.access.log`. Restarting the service buys time; fixing the cause is the real work.

## HighMemory

**Meaning:** Memory use above 90% for 10 minutes.

```bash
free -h
ps aux --sort=-%mem | head
sudo dmesg -T | grep -i "out of memory"
```

An OOM-killer line in `dmesg` means the kernel already killed something. A steady climb in the app's memory suggests a leak: restart to recover, then investigate.

## DiskSpaceLow

**Meaning:** Less than 15% free on a filesystem for 10 minutes.

```bash
df -h
sudo du -xh / --max-depth=2 2>/dev/null | sort -h | tail -15
sudo journalctl --disk-usage
sudo lsof +L1          # deleted files still held open by a process
```

Common causes: old releases (lower `KEEP_RELEASES`), old backups (lower `RETENTION_DAYS`), large journals (`sudo journalctl --vacuum-size=200M`), logs that are not rotated. Space from a deleted file is not freed until the process holding it open restarts.

## DiskWillFillWithin24h

**Meaning:** At the growth rate of the last 6 hours, a filesystem will be full within 24 hours. This is the early warning: fix it before it becomes `DiskSpaceLow`.

Use the same commands as `DiskSpaceLow`, and compare against yesterday to find what is growing.
