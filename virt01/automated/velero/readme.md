# Velero Backup Schedules

All backup schedules are now managed declaratively via **Argo CD** using the Velero installer. Schedules are defined as Kubernetes `Schedule` resources in `virt01/automated/velero/templates/` and synced to the cluster automatically.

## Schedule File Format

Files follow the naming convention: `$namespace-$app-schedule.yaml`

Each file contains two `Schedule` resources:
- **Daily local** - 7-day retention (168h), runs daily at staggered times
- **Weekly offsite** - 30-day retention (720h), runs weekly (Wednesday) with `snapshotMoveData: true` for offsite copy

## Current Schedules (24 apps, 48 schedules)

Times are US Eastern (`CRON_TZ=America/New_York`). Daily backups are kept 7 days
(`168h`); weekly offsite copies 30 days (`720h`). Generated from
`templates/` on 2026-12-08; regenerate when you add or remove a schedule.
Helm renders every subfolder of `templates/`, including `templates/deprecated/`.

| Namespace | Selector | Daily (local) | Weekly (offsite) |
|---|---|---|---|
| camera | `app.kubernetes.io/instance=frigate` | 06:35 | Wed 04:35 |
| databases | `app=influxdb` | 01:00 | Wed 01:00 |
| databases | `app=postgresql` | 01:20 | Wed 01:20 |
| databases | `app.kubernetes.io/instance=valkey` | 06:00 | Wed 06:00 |
| iot | `app=mosquitto` | 02:10 | Wed 02:10 |
| iot | `app=nodered` | 02:20 | Wed 02:20 |
| mail | `app=dovecot` | 03:00 | Wed 03:00 |
| mail | `app=postfix` | 03:15 | Wed 03:15 |
| mail | `app=rspamd` | 03:30 | Wed 03:30 |
| mail | `app=snappymail` | 03:40 | Wed 03:40 |
| media | `app=aurral` | 06:35 | Wed 06:35 |
| media | `app=bazarr` | 06:00 | Wed 06:00 |
| media | `app=emby` | 06:15 | Wed 06:15 |
| media | `app=radarr` | 06:50 | Wed 06:50 |
| media | `app.kubernetes.io/instance=seerr` | 06:30 | Wed 04:30 |
| media | `app=sonarr` | 07:00 | Wed 07:00 |
| smallstep | `app.kubernetes.io/instance=smallstep` | 05:00 | Wed 05:00 |
| tools | `app=kms` | 05:00 | Wed 05:00 |
| tools | `app=lubelog` | 05:10 | Wed 05:10 |
| tools | `app.kubernetes.io/name=openbao` | 05:30 | Wed 05:30 |
| tools | `app=webhooked` (manual app) | 05:20 | Wed 05:20 |
| torrent | `app=deluge` | 06:10 | Wed 06:10 |
| torrent | `app=prowlarr` | 06:40 | Wed 06:40 |
| media | `app=lidarr` (in `templates/deprecated/`, still rendered) | 06:35 | Wed 06:35 |

## Managing Schedules

### View all schedules
```bash
velero schedule get
```

### View schedule details
```bash
velero schedule get <schedule-name> -o yaml
```

### Trigger manual backup from schedule
```bash
velero backup create --from-schedule <schedule-name>
```

### Pause/Resume a schedule
```bash
velero schedule pause <schedule-name>
velero schedule resume <schedule-name>
```

### Delete a schedule (removes from cluster, repo is source of truth)
```bash
velero schedule delete <schedule-name>
# Then remove the file from virt01/automated/velero/templates/
```

## Adding a New Schedule

1. Create a new file in `virt01/automated/velero/templates/` named `$namespace-$app-schedule.yaml`
2. Use the template below, adjusting namespace, app label, and cron times
3. Commit and push - Argo CD will sync it

### Template
```yaml
apiVersion: velero.io/v1
kind: Schedule
metadata:
  name: $namespace-$app-daily-local
  namespace: velero
spec:
  schedule: CRON_TZ=America/New_York <MIN> <HOUR> * * *
  skipImmediately: false
  template:
    includedNamespaces:
      - $namespace
    includedResources:
      - '*'
    labelSelector:
      matchLabels:
        app.kubernetes.io/instance: $app
    ttl: 168h0m0s
    snapshotVolumes: true
    snapshotMoveData: false
---
apiVersion: velero.io/v1
kind: Schedule
metadata:
  name: $namespace-$app-weekly-offsite-cfr2
  namespace: velero
spec:
  schedule: CRON_TZ=America/New_York <MIN> <HOUR> * * 3
  skipImmediately: false
  template:
    includedNamespaces:
      - $namespace
    includedResources:
      - '*'
    labelSelector:
      matchLabels:
        app.kubernetes.io/instance: $app
    ttl: 720h0m0s
    snapshotVolumes: true
    snapshotMoveData: true
```

## Volume Exclusions

Add `backup.velero.io/backup-volumes-excludes` annotation to deployments to exclude large media directories:

```bash
# Example: exclude media directories from torrent apps
kubectl -n torrent patch deployment/deluge -p '{"spec":{"template":{"metadata":{"annotations":{"backup.velero.io/backup-volumes-excludes":"data"}}}}}'
kubectl -n media patch deployment/emby -p '{"spec":{"template":{"metadata":{"annotations{"backup.velero.io/backup-volumes-excludes":"tvshows,movies"}}}} }'
kubectl -n media patch deployment/radarr -p '{"spec":{"template":{"metadata":{"annotations{"backup.velero.io/backup-volumes-excludes":"movies,downloads"}}}} }'
```

## Restore Examples

```bash
# Restore from latest backup of a schedule
velero restore create --from-schedule media-sonarr-daily-local --restore-volumes=true

# Restore specific backup
velero restore create --from-backup media-sonarr-daily-local-20261019110000 --restore-volumes=true

# Cross-namespace restore
velero restore create --from-backup torrent-deluge-daily-local-20261019110000 --namespace-mappings torrent:temp --restore-volumes=true
```

## Storage Locations

- **local** (default) - Local MinIO/NFS, daily backups
- **cfr2** (offsite) - Cloudflare R2, weekly backups with `snapshotMoveData: true`

## References

- [Velero Schedule Documentation](https://velero.io/docs/v1.15/schedule-backup/)
- [Argo CD ApplicationSet for Velero](../appsConfigurator/templates/appsConfigurator-operators.yaml)
