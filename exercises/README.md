# Exercises (not synced by Argo CD)

These files teach the remaining Kubernetes workload patterns A-to-Z. They
are deliberately **outside** every Argo CD Application path, so nothing
here runs until it is applied by hand during a practice session:

```bash
kubectl apply -f exercises/job.yaml -n dev
kubectl delete -f exercises/job.yaml -n dev
```

| File | Pattern | Why it is separate |
| --- | --- | --- |
| `job.yaml` | One-off task (migration, report) | Runs to completion, then stops |
| `cronjob.yaml` | Scheduled task | Cron schedule, concurrency policy |
| `daemonset.yaml` | One pod per node (log/monitoring agent) | Needs real nodes; Fargate has none, so it stays Pending here by design |
| `statefulset.yaml` | Stable identity + per-pod storage | Storage exercise; do not run a production database in EKS for practice |
