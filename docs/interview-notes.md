# Interview notes

Explain the design, not the YAML. Every resource below earns its place.

## The one-paragraph architecture

"We provision EKS with Terraform using the community VPC and EKS modules,
pinned by version. State sits in S3 with native locking, and apply runs
only from GitHub Actions through an OIDC role scoped to that repository,
after a plan and a manual approval. Terraform owns the infrastructure;
workloads go through Argo CD, so infra and application changes never mix.
The app uses a Kustomize base with dev, test and prod overlays, one Argo CD
Application per environment, with prune and self-heal on. For practice we
use Fargate and a single NAT gateway to control cost; in production each
environment sits in its own account and cluster with highly available NAT
and a private API endpoint."

## Terraform vs GitOps boundary

- Terraform creates things AWS bills and IAM governs: VPC, subnets, NAT,
  cluster, IAM roles, OIDC provider, add-ons, Fargate profiles.
- Argo CD creates things Kubernetes governs: Deployment, Service, ConfigMap,
  HPA, PDB, NetworkPolicy, RBAC.
- Mixing them (Terraform applying manifests, or kubectl creating IAM roles)
  makes state and drift impossible to reason about. The boundary is the
  point.

## Why registry modules

Raw resources for VPC + EKS mean hand-writing IAM roles, security groups,
OIDC, add-on wiring and subnet tagging. Production teams use the community
`terraform-aws-modules` VPC and EKS modules, pinned (`~> 6.0`, `~> 21.0`),
and spend review time on inputs: CIDRs, AZs, endpoint access, add-ons,
Fargate profiles. One module's output is the next module's input:
`module.vpc.private_subnets` feeds the EKS module.

## Why Fargate here

Managed node groups got stuck provisioning twice in this account (no ASG,
no worker EC2, no health issues). Fargate removes node management entirely:
AWS provides capacity per pod, selected by namespace through Fargate
profiles. Trade-offs to state honestly: no DaemonSets, no node-level
agents, no GPU/custom AMI, per-pod billing, and profile-per-namespace
planning. Production clusters often run managed node groups or Karpenter
for cost and flexibility at scale.

## dev / test / prod

- Practice: namespaces in one cluster, Kustomize overlays (1/2/3 replicas),
  per-namespace ResourceQuota, LimitRange, default-deny NetworkPolicy and
  a separate Argo CD Application each.
- Production: separate AWS accounts and clusters per environment, separate
  Terraform state and IAM roles. Same repo layout, smaller blast radius.
- Base has no namespace; the overlay sets it. One manifest set, three
  environments, differences only in the overlay.

## Request flow

User → ALB (Ingress, AWS Load Balancer Controller, target type `ip`) →
Service (ClusterIP, stable DNS, label selector) → ready pods only
(readiness probe gates traffic). Pod IPs change; the Service name does not.
Selector mismatch means no endpoints, which is the first thing to check
when a Service "does not work".

## Availability and scaling

- Rolling update `maxSurge: 1`, `maxUnavailable: 0`: capacity never drops
  during a deploy.
- HPA scales pods on CPU (needs metrics-server and resource requests).
- PDB `minAvailable: 1` protects voluntary disruption (drain, upgrade),
  not sudden failure.
- Topology spread across zones with `ScheduleAnyway` so Fargate scheduling
  never hard-blocks.
- Node scaling (Cluster Autoscaler/Karpenter) is a different layer from
  HPA; on Fargate, AWS absorbs it.

## Config, secrets, identity

- ConfigMap: non-secret config, injected with `envFrom`.
- Secrets: never in Git. Production pattern is AWS Secrets Manager plus
  External Secrets Operator (or CSI Secrets Store). A Kubernetes Secret in
  YAML is only base64, not encryption.
- IRSA: the pod's ServiceAccount assumes an IAM role through the cluster
  OIDC provider; short-lived credentials, scoped to one ServiceAccount, no
  access keys, no node-wide permissions.
- RBAC is separate from IAM: IAM governs AWS APIs, RBAC governs the
  Kubernetes API, NetworkPolicy governs pod traffic.

## GitOps mechanics

- Git is the desired state. Argo CD compares Git with the cluster and
  reconciles drift continuously.
- `prune` removes what Git removed; `selfHeal` reverts manual edits.
- Image changes are commits with immutable SHA tags, never `latest`.
- Rollback is `git revert`, so the audit trail and the cluster agree.
- Platform (namespaces, quotas, policies) syncs before apps; app
  Applications use `CreateNamespace=false` so namespaces always come with
  their guardrails.

## Cost honesty

Single NAT gateway, public API endpoint, Fargate per-pod billing and
same-day destroy are practice choices driven by expiring credits.
Production: NAT per AZ, private endpoint, separate accounts, and cleanup
is replaced by always-on observability (Container Insights or
Prometheus/Grafana, centralised logs, alerts on restarts, pending pods,
HPA saturation and ALB 5xx).
