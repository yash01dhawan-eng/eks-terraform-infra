# Runbook

Nothing here has been applied yet. This is the order for the first session
and every session after it.

## 0. One-time prerequisites

1. Create the scoped OIDC IAM role for this repository and set its ARN as
   the repository variable `AWS_TERRAFORM_ROLE_ARN`.
   - Trust: GitHub OIDC provider `token.actions.githubusercontent.com`,
     audience `sts.amazonaws.com`, subjects for this repo's `main` branch
     and its `production` environment.
   - Permissions: VPC, EKS, IAM (roles/policies the modules create), KMS,
     CloudWatch Logs, and S3 state access limited to the
     `eks-practice/*` prefix of the state bucket.
2. Create the GitHub environment `production` with yourself as required
   reviewer and prevent-self-review off.
3. Enable versioning on the state bucket
   `yash-terraform-state-394281571893-us-east-1` if not already on.
4. Optional: set `admin_role_arn` (admin EC2 role) so `kubectl` works from
   the admin EC2 through an EKS access entry.

## 1. Provision the cluster

1. Actions → Terraform → Run workflow → action `plan`. Read the plan.
2. Run again with action `apply`. The run pauses at the `production`
   approval; review the saved plan output, then approve in the GitHub UI.
3. Wait for apply to finish (control plane plus Fargate profiles take
   roughly 10-15 minutes).

## 2. Connect kubectl

```bash
aws eks update-kubeconfig --name eks-practice --region us-east-1
kubectl get nodes
kubectl get pods -A
```

On Fargate, `kubectl get nodes` shows virtual Fargate nodes as pods
schedule. CoreDNS runs in `kube-system` through the `fp-kube-system`
profile. If `kubectl` returns a permission error, the identity you are
using has no access entry: check `admin_role_arn` and re-apply.

## 3. Install Argo CD (once per cluster)

Argo CD itself is not managed by Terraform or by GitOps here; it is the
tool that does the syncing, so it is installed once by hand (Helm or the
upstream manifest) into the `argocd` namespace. The `fp-argocd` Fargate
profile already exists for it.

```bash
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl get pods -n argocd -w
```

## 4. Sync order: platform first, then apps

```bash
kubectl apply -f argocd/applications/platform.yaml
kubectl apply -f argocd/applications/sample-cicd-app-prod.yaml
# dev and test only when you actually want those pods billing:
kubectl apply -f argocd/applications/sample-cicd-app-dev.yaml
kubectl apply -f argocd/applications/sample-cicd-app-test.yaml
```

Platform creates the namespaces with quotas, limit ranges, default-deny
NetworkPolicies and RBAC. App Applications use `CreateNamespace=false`
because the namespaces must come from platform, with their labels.

## 5. Verify

```bash
kubectl get pods -n prod
kubectl get svc,endpoints -n prod
kubectl port-forward -n prod svc/sample-cicd-app 8080:80
curl http://localhost:8080/health
```

Self-healing check: delete one pod and watch the Deployment replace it.

```bash
kubectl delete pod -n prod -l app=sample-cicd-app --field-selector=status.phase=Running
kubectl get pods -n prod -w
```

## 6. Deploy a new version / roll back

- New version: change the image tag in
  `apps/sample-cicd-app/base/deployment.yaml`, commit, push. Argo CD syncs;
  the rolling update surges one pod at a time with `maxUnavailable: 0`.
- Rollback: `git revert` that commit and push. Argo CD syncs the previous
  image. Never roll back with `kubectl set image` as the normal path; Git
  must stay the source of truth.
- Manual cluster edits are reverted by self-heal. That is expected.

## 7. Ingress / ALB (later, deliberate step)

`apps/sample-cicd-app/base/ingress.yaml` is excluded from the base
kustomization until the AWS Load Balancer Controller is installed with its
own IRSA role. Install the controller first, then add `ingress.yaml` to
`base/kustomization.yaml` resources in the same change. The ALB bills
hourly while it exists.

## 8. Cleanup (same day, every time)

1. Delete Ingress/LoadBalancer resources first so no ALB is orphaned:

   ```bash
   kubectl delete ingress -A --all
   ```

2. Destroy through the pipeline: Actions → Terraform → Run workflow →
   action `destroy`, review the destroy plan, approve.
3. Confirm nothing is left:

   ```bash
   aws eks list-clusters --region us-east-1
   ```

4. Restore `jenkins-ec2-ecr-role` on the admin EC2 and stop the instance.
   The `eks-practice-admin` AdministratorAccess role must not stay
   attached after practice.

## Common failures

| Symptom | Likely cause | Check |
| --- | --- | --- |
| Pod `Pending` forever | No Fargate profile for its namespace | `aws eks list-fargate-profiles --cluster-name eks-practice --region us-east-1` |
| `ImagePullBackOff` | Wrong tag or ECR permission | `kubectl describe pod`, verify the exact SHA tag exists in ECR |
| `CrashLoopBackOff` | App exits or liveness probe fails | `kubectl logs`, probe path/port |
| Service has no endpoints | Selector labels do not match pod labels | `kubectl get endpoints`, compare labels |
| `kubectl` permission error | No access entry for your identity | `admin_role_arn`, access entries in EKS console |
| Ingress pending, no ALB | Load Balancer Controller not installed | Controller pods in `kube-system`, its IRSA role |
| HPA shows `<unknown>` | metrics-server missing | `kubectl top pods` |
