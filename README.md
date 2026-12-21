# eks-terraform-infra
<<<<<<< HEAD

Production-style Amazon EKS practice: infrastructure provisioned with
Terraform, workloads delivered with GitOps (Argo CD + Kustomize).

The design goal is the same separation used in production:

- **Terraform owns the infrastructure** — VPC, subnets, NAT gateway, EKS
  cluster, IAM roles, OIDC provider, EKS add-ons and Fargate profiles.
- **Git owns the workloads** — every Kubernetes manifest lives in this repo.
  Argo CD continuously reconciles the cluster to what is in Git. Nobody runs
  `kubectl apply` by hand as the normal path.
- **GitHub Actions owns the apply** — Terraform runs only from the pipeline,
  authenticated to AWS through OIDC (no stored access keys), after a plan and
  a manual approval in the GitHub UI.

## Architecture

```text
                         GitHub repository (this repo)
                         --------------------------------
  infra/terraform/  ---> GitHub Actions (OIDC) ---> Terraform ---> AWS
                                                              VPC + EKS
                                                              + Fargate
  apps/ + platform/ ---> Argo CD (in cluster)  ---> Kubernetes workloads
  argocd/                watches Git, syncs         dev / test / prod
```

Request flow once the AWS Load Balancer Controller is installed:

```text
User -> ALB (Ingress) -> Service (ClusterIP) -> Deployment pods
                                                  |
                                                  +-> ConfigMap (config)
                                                  +-> ServiceAccount (IRSA)
```

## Repository layout

```text
.
├── infra/terraform/            VPC + EKS + Fargate, registry modules, pinned
├── apps/sample-cicd-app/
│   ├── base/                   Deployment, Service, ConfigMap, HPA, PDB, ...
│   └── overlays/
│       ├── dev/                namespace dev,  1 replica
│       ├── test/               namespace test, 2 replicas
│       └── prod/               namespace prod, 3 replicas
├── platform/                   namespaces, quotas, limit ranges, RBAC,
│                               default-deny NetworkPolicies
├── argocd/applications/        Argo CD Application per environment + platform
├── exercises/                  Job, CronJob, DaemonSet, StatefulSet practice
│                               (NOT synced by Argo CD)
├── docs/                       runbook and interview notes
└── .github/workflows/          terraform.yml (plan/approve/apply/destroy)
                                validate.yml (fmt, validate, kustomize build)
```

## How infrastructure provisioning works

1. A change to `infra/terraform/` is pushed to `main`.
2. `validate.yml` runs `terraform fmt -check`, `terraform validate`
   (init with `-backend=false`, no AWS access) and `kustomize build` for all
   three overlays.
3. To provision, run the **Terraform** workflow manually
   (Actions → Terraform → Run workflow) with action `plan`.
4. Run it again with action `apply`. The pipeline creates a saved plan,
   then pauses at the `production` environment approval. Approve in the
   GitHub UI and the pipeline applies exactly that saved plan.
5. `destroy` follows the same path: saved destroy plan, approval, apply.

State lives in S3 (`yash-terraform-state-394281571893-us-east-1`, key
`eks-practice/terraform.tfstate`) with S3 native locking (`use_lockfile`).
The pipeline assumes an IAM role through GitHub OIDC; the role ARN is read
from the repository variable `AWS_TERRAFORM_ROLE_ARN`, never hard-coded.

## GitOps flow

Argo CD is installed into the cluster once (see `docs/runbook.md`), then the
Applications in `argocd/applications/` are applied once. After that:

- Change a manifest or image tag in Git → Argo CD detects drift → syncs.
- `prune: true` deletes resources removed from Git.
- `selfHeal: true` reverts manual changes made directly in the cluster.
- Rollback = `git revert` the bad commit; Argo CD syncs the previous state.
- Sync order matters: the `platform` Application (namespaces, quotas,
  policies) first, then the app Applications.

## dev / test / prod model

For practice, the three environments are **namespaces in one cluster**
(`dev`, `test`, `prod`), each with its own Kustomize overlay, replica count,
ResourceQuota, LimitRange and Argo CD Application. One shared `base` holds
the real manifests; overlays carry only the differences.

In production each environment would normally sit in its **own AWS account
and its own cluster**, with its own Terraform state and IAM role. The repo
layout and GitOps flow stay the same; only the blast radius changes. Say
this difference out loud in interviews instead of hiding it.

Compute is **Fargate** (no worker nodes to manage) with one Fargate profile
per namespace: `fp-kube-system`, `fp-argocd`, `fp-dev`, `fp-test`, `fp-prod`.
A profile costs nothing by itself; you pay per running pod. Managed node
groups were tried first and got stuck provisioning, which is also why
node-level topics (DaemonSet, node drain) are exercises, not core practice.

## Prerequisites (not yet done)

Nothing in this repo has been applied to AWS yet. Before the first apply:

1. **Scoped OIDC IAM role** for this repository. The existing
   `githubaction-terraform` role trusts only the ECS repo's OIDC subject, so
   it cannot be assumed from here. Create a role scoped to
   `repo:yash01dhawan-eng/eks-terraform-infra` (plus the `production`
   environment subject) with permissions for VPC/EKS/IAM/KMS/CloudWatch and
   the state bucket prefix `eks-practice/*`. Set its ARN as the repository
   variable `AWS_TERRAFORM_ROLE_ARN`.
2. **GitHub environment** named `production` with yourself as required
   reviewer (and prevent-self-review off, so you can approve your own runs).
3. **State bucket** `yash-terraform-state-394281571893-us-east-1` already
   exists; versioning should be enabled on it.
4. Optional: set `admin_role_arn` in `terraform.tfvars` (see
   `infra/terraform/terraform.tfvars.example`) so the admin EC2 role gets an
   EKS access entry and `kubectl` works from there.

## Cost and cleanup warning

The EKS control plane, NAT gateway and Fargate pods bill hourly. Practice
credits expire soon, so:

- Delete Ingress/LoadBalancer resources **before** destroying the cluster,
  or AWS load balancers get orphaned and keep billing.
- Destroy the cluster the same day through the pipeline (`destroy` action).
- Single NAT gateway and a public API endpoint are practice cost/convenience
  choices. Production uses one NAT gateway per AZ and a private endpoint
  behind VPN/bastion.

## Interview explanation

> "We provision EKS with Terraform using the community VPC and EKS modules,
> pinned by version. State sits in S3 with native locking, and apply runs
> only from GitHub Actions through an OIDC role scoped to that repository,
> after a plan and a manual approval. Terraform owns the infrastructure;
> workloads go through Argo CD, so infra and application changes never mix.
> The app uses a Kustomize base with dev, test and prod overlays, one Argo CD
> Application per environment, with prune and self-heal on. For practice we
> use Fargate and a single NAT gateway to control cost; in production each
> environment sits in its own account and cluster with highly available NAT
> and a private API endpoint."

More lines and the reasoning behind each resource: `docs/interview-notes.md`.
Day-to-day operations: `docs/runbook.md`.
=======

