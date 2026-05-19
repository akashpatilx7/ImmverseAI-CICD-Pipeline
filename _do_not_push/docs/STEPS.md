# CI/CD Pipeline — Detailed Step-by-Step Guide
### Experience Level: 2–3 Years DevOps Engineer

---

## Table of Contents
1. [Overview & Architecture](#1-overview--architecture)
2. [Step 1 — Source Code Management](#2-step-1--source-code-management)
3. [Step 2 — Dockerize the Application](#3-step-2--dockerize-the-application)
4. [Step 3 — CI Pipeline (Jenkins)](#4-step-3--ci-pipeline-jenkins)
5. [Step 4 — Container Registry (AWS ECR)](#5-step-4--container-registry-aws-ecr)
6. [Step 5 — Deployment (EC2 & Kubernetes)](#6-step-5--deployment-ec2--kubernetes)
7. [Step 6 — Monitoring (Prometheus & Grafana)](#7-step-6--monitoring-prometheus--grafana)
8. [Local Testing Commands](#8-local-testing-commands)
9. [Troubleshooting](#9-troubleshooting)

---

## 1. Overview & Architecture

### What is a CI/CD Pipeline?

A **CI/CD Pipeline** (Continuous Integration / Continuous Delivery) is an automated workflow that takes code from a developer's machine to production with minimal manual intervention.

- **Continuous Integration (CI)**: Every code push triggers automatic building and testing, catching bugs early when they're cheapest to fix.
- **Continuous Delivery/Deployment (CD)**: After CI succeeds, the verified artifact (Docker image) is automatically deployed to the target environment.

### End-to-End Flow

```
Developer                  CI/CD System                    Production
─────────                  ────────────                    ──────────
  │                              │                              │
  │  git push origin main        │                              │
  ├─────────────────────────►    │                              │
  │                         GitHub                             │
  │                              │                              │
  │                              │ Webhook (HTTP POST)          │
  │                         Jenkins                            │
  │                              │                              │
  │                    ┌─────────┴──────────┐                  │
  │                    │  Stage 1: Checkout  │                  │
  │                    │  Stage 2: Build     │                  │
  │                    │  Stage 3: Test      │                  │
  │                    │  Stage 4: Push ECR  │                  │
  │                    │  Stage 5: Deploy K8s│                  │
  │                    └─────────┬──────────┘                  │
  │                              │                              │
  │                         AWS ECR                       Kubernetes
  │                              │                         Cluster
  │                              │  image pull                  │
  │                              ├─────────────────────────────►│
  │                              │                          ┌───┴───┐
  │                              │                          │ Pod 1 │
  │                              │                          │ Pod 2 │
  │                              │                          └───┬───┘
  │                              │                              │
  │                              │                         Prometheus
  │                              │                         (metrics)
  │                              │                              │
  │                              │                           Grafana
  │                              │                         (dashboards)
```

### Why Each Tool?

| Tool | Role | Why |
|------|------|-----|
| **Git/GitHub** | Source of truth | Industry-standard VCS; webhooks integrate natively with Jenkins |
| **Jenkins** | CI/CD Orchestrator | Most widely used CI system; Declarative Pipeline is industry standard |
| **Docker** | Containerization | Packages app + runtime into immutable artifact; "build once, run anywhere" |
| **AWS ECR** | Image Registry | Private, AWS-native registry with IAM auth; no credential management needed when using IAM roles |
| **Kubernetes (EKS)** | Container Orchestration | Handles scaling, self-healing, rolling updates, health checks |
| **Prometheus** | Metrics Collection | Industry-standard pull-based metrics system; integrates with K8s natively |
| **Grafana** | Visualization | Powerful dashboarding; connects to any Prometheus source |

---

## 2. Step 1 — Source Code Management

### 2.1 Create the GitHub Repository

```bash
# Method 1: GitHub CLI (recommended)
gh repo create cicd-pipeline-demo \
  --public \
  --description "CI/CD Pipeline Demo — Node.js + Docker + Jenkins + K8s" \
  --clone

# Method 2: GitHub UI
# → github.com → New Repository → name: cicd-pipeline-demo → Create
```

### 2.2 Initialize with the Project Files

```bash
cd cicd-pipeline-demo

# Copy all project files from this assignment directory
# Then initialize git and push:
git init
git add .
git commit -m "feat: initial project structure with CI/CD pipeline"
git branch -M main
git remote add origin https://github.com/<your-username>/cicd-pipeline-demo.git
git push -u origin main
```

### 2.3 Branch Strategy (Why It Matters)

At 2–3 years experience, understanding branching strategy is critical:

```
main           ──────●──────────────●──────► (protected branch)
                     ↑              ↑
feature/login  ──●───┘   feature/x  ┘
```

- **`main`** — Only CI/CD-validated, tested code. Merges trigger deployments.
- **`feature/*`** — Developer branches. CI runs tests but does NOT deploy.
- **Protected branches** — GitHub branch protection rules enforce:
  - PRs required (no direct pushes)
  - CI must pass before merging
  - At least 1 reviewer approval

```bash
# Configure branch protection (GitHub CLI):
gh api repos/<username>/cicd-pipeline-demo/branches/main/protection \
  --method PUT \
  --field required_status_checks='{"strict":true,"contexts":["Jenkins CI"]}' \
  --field enforce_admins=false \
  --field required_pull_request_reviews='{"required_approving_review_count":1}'
```

### 2.4 .gitignore

```bash
# Create .gitignore in project root
cat > .gitignore << 'EOF'
node_modules/
.env
coverage/
*.log
.DS_Store
dist/
EOF
```

---

## 3. Step 2 — Dockerize the Application

### 3.1 Understanding the Dockerfile

The `app/Dockerfile` uses a **multi-stage build** pattern. Here's why each decision was made:

```dockerfile
# Stage 1: Builder
FROM node:18-alpine AS builder
```
- `node:18-alpine` — Node.js 18 LTS on Alpine Linux (5MB base vs 100MB Debian)
- LTS (Long Term Support) = security patches for 3+ years
- Alpine = minimal attack surface, smaller CVE exposure

```dockerfile
WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm ci --frozen-lockfile
```
- **Layer caching optimization**: Docker caches layers. `COPY package.json` before `COPY . .` means the expensive `npm ci` only reruns when dependencies change, not on every source code change. This can save 2–5 minutes per build.
- `npm ci` (not `npm install`): Uses exact versions from `package-lock.json`. Faster and reproducible — critical for CI.

```dockerfile
# Stage 2: Production
FROM node:18-alpine AS production
RUN adduser -S nodeapp -u 1001
```
- **Security**: Never run as root inside containers. If an attacker exploits the app, they get a low-privilege user, not root.
- The final stage starts from a fresh `node:18-alpine` — only copies what's needed from the builder. Dev dependencies (jest, nodemon) are left behind.

### 3.2 Build and Test Locally

```bash
cd app/

# Build the image with a tag
docker build -t sample-app:local .

# Verify image size (should be ~150-200MB)
docker images sample-app:local

# Run the container
docker run -d \
  --name sample-app-local \
  -p 3000:3000 \
  -e NODE_ENV=development \
  sample-app:local

# Test the endpoints
curl http://localhost:3000/
curl http://localhost:3000/health
curl http://localhost:3000/metrics

# Run tests
docker run --rm sample-app:local npm test

# View logs
docker logs sample-app-local -f

# Stop and remove
docker stop sample-app-local && docker rm sample-app-local
```

### 3.3 Expected Output

```
$ curl http://localhost:3000/health
{
  "status": "healthy",
  "uptime": 12,
  "version": "1.0.0",
  "environment": "production",
  "timestamp": "2024-01-15T10:30:00.000Z"
}

$ curl http://localhost:3000/
{
  "message": "Hello from the CI/CD Pipeline Sample App! 🚀",
  "version": "1.0.0",
  "environment": "production",
  "timestamp": "2024-01-15T10:30:00.000Z"
}
```

### 3.4 Why Docker for CI/CD?

**Problem without Docker:**
- "It works on my machine" — developer's Node.js 18, Jenkins agent has Node.js 16, production has Node.js 20. Different behavior everywhere.

**Docker solution:**
- The `Dockerfile` specifies `FROM node:18-alpine` — every environment (Jenkins CI, staging, production) runs the exact same Node.js 18.x binary. Zero environment drift.

**Immutable artifacts:**
- Once built and pushed to ECR with tag `:abc1234`, that exact image never changes. You can roll back to any previous deployment by specifying an older tag.

---

## 4. Step 3 — CI Pipeline (Jenkins)

### 4.1 How Jenkins Fits In

Jenkins is the "conductor" of the pipeline. When GitHub sends a webhook notification (triggered by a `git push`), Jenkins:
1. Receives the HTTP POST at `/github-webhook/`
2. Identifies which job to trigger (matched by repository URL)
3. Reads the `jenkins/Jenkinsfile` from the repository
4. Executes the pipeline stages sequentially on a build agent

### 4.2 Jenkins Pipeline Stages Explained

#### Stage 1: Checkout
```groovy
stage('Checkout') {
  steps {
    checkout scm
    sh 'git log --oneline -5'
  }
}
```
- `checkout scm` — Jenkins knows which Git repo and branch to use from the job configuration (Multibranch Pipeline reads the webhook payload to determine the branch).
- We log the last 5 commits for audit trail — a reviewer can trace any build to exact commits.

#### Stage 2: Build Docker Image
```groovy
sh """
  docker build \
    --build-arg APP_VERSION=${IMAGE_TAG} \
    --tag ${IMAGE_FULL} \
    --tag ${IMAGE_LATEST} \
    .
"""
```
- `--build-arg APP_VERSION` — injects the Git SHA as the app version, visible at `/` and `/health`. Crucial for debugging ("which version is in production?").
- Two tags: `:abc1234` (immutable SHA) and `:latest` (mutable pointer). Never rely on `:latest` alone.

**Why the Git SHA as image tag?**
```
# Bad:
docker push myapp:latest   # Which version is this? No idea.

# Good:
docker push myapp:abc1234  # This is exactly commit abc1234 from 2024-01-15
```

#### Stage 3: Test
```groovy
sh """
  docker run --rm \
    --env NODE_ENV=test \
    ${IMAGE_FULL} \
    npm test
"""
```
- Tests run **inside the Docker container** — same environment as production.
- `--rm` auto-removes the test container after completion.
- If tests fail: `currentBuild.result = 'FAILURE'`, pipeline stops, image is NOT pushed to ECR. This is the "fail fast" principle.

#### Stage 4: Push to ECR
```groovy
withCredentials([...]) {
  sh """
    aws ecr get-login-password --region ${AWS_REGION} | \
      docker login --username AWS --password-stdin ${ECR_REPO_URI}
    docker push ${IMAGE_FULL}
    docker push ${IMAGE_LATEST}
  """
}
```
- `withCredentials` — Jenkins decrypts the stored AWS credentials and injects them as environment variables. They are masked in all log output.
- ECR token is piped directly to `docker login` — never stored on disk.
- `when { branch 'main' }` — only pushes from the `main` branch reach production. Feature branches run CI (checkout, build, test) but skip push/deploy.

#### Stage 5: Deploy to Kubernetes
```groovy
sh """
  kubectl set image deployment/${K8S_DEPLOYMENT_NAME} \
    ${K8S_CONTAINER_NAME}=${IMAGE_FULL} \
    --namespace ${K8S_NAMESPACE}
  
  kubectl rollout status deployment/${K8S_DEPLOYMENT_NAME} \
    --timeout=5m
"""
```
**Why `kubectl set image` instead of re-applying the YAML?**

`kubectl set image` updates only the image field of the Deployment spec. Kubernetes then:
1. Creates 1 new pod with the new image (maxSurge: 1)
2. Waits for it to pass readiness probes
3. Terminates 1 old pod (maxUnavailable: 0)
4. Repeats until all pods are updated

`kubectl rollout status --timeout=5m` blocks the Jenkins stage until the rollout succeeds or times out. If it times out, the `post { failure }` block triggers an automatic `kubectl rollout undo`.

### 4.3 Pipeline Environment Variables

```groovy
environment {
  IMAGE_TAG  = "${env.GIT_COMMIT?.take(7) ?: 'latest'}"
  IMAGE_FULL = "${ECR_REPO_URI}:${IMAGE_TAG}"
}
```
- `GIT_COMMIT.take(7)` — first 7 chars of commit SHA (`abc1234`). Enough to uniquely identify a commit, short enough to read in logs.
- `?.take(7)` — safe-navigation operator. Returns `'latest'` if `GIT_COMMIT` is null (manual trigger without SCM).

### 4.4 Setting Up the Webhook

A **webhook** is an HTTP callback — GitHub sends a POST request to Jenkins whenever code is pushed.

```
GitHub (event source) → HTTP POST → Jenkins (event handler)
```

1. GitHub repo → **Settings → Webhooks → Add webhook**
2. Payload URL: `http://your-jenkins-ip:8080/github-webhook/`
3. Content type: `application/json`
4. Which events: **Just the push event**
5. Active: ✅

Jenkins receives the payload, reads the branch name, and triggers the appropriate pipeline run.

**Why webhooks instead of polling?**
- Polling: Jenkins checks GitHub every 5 minutes (`pollSCM`). Slow (5 min delay), wastes API calls.
- Webhooks: Instant. Jenkins starts the build within seconds of the push.

---

## 5. Step 4 — Container Registry (AWS ECR)

### 5.1 Create ECR Repository

```bash
# Create the repository
aws ecr create-repository \
  --repository-name sample-cicd-app \
  --region us-east-1 \
  --image-scanning-configuration scanOnPush=true \
  --encryption-configuration encryptionType=AES256

# Output includes:
# "repositoryUri": "123456789012.dkr.ecr.us-east-1.amazonaws.com/sample-cicd-app"
```

- `scanOnPush=true` — ECR automatically scans every pushed image for known CVEs using AWS Inspector. Unacceptable vulnerabilities can block deployments.
- `encryptionType=AES256` — Images are encrypted at rest in S3.

### 5.2 ECR Authentication Flow

ECR uses IAM for authentication, not username/password. The flow:

```
Jenkins Agent
    │
    │  aws sts get-caller-identity (verifies IAM identity)
    │
    │  aws ecr get-login-password --region us-east-1
    │  (returns a temporary 12-hour Bearer token)
    │
    ▼
docker login --username AWS --password-stdin <ecr-uri>
    │
    │  Stores token in ~/.docker/config.json (encrypted)
    │
    ▼
docker push 123456789012.dkr.ecr.us-east-1.amazonaws.com/sample-cicd-app:abc1234
```

**IAM Permissions needed for the Jenkins agent:**
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ecr:GetAuthorizationToken",
        "ecr:BatchCheckLayerAvailability",
        "ecr:GetDownloadUrlForLayer",
        "ecr:BatchGetImage",
        "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload",
        "ecr:PutImage"
      ],
      "Resource": "arn:aws:ecr:us-east-1:123456789012:repository/sample-cicd-app"
    },
    {
      "Effect": "Allow",
      "Action": "ecr:GetAuthorizationToken",
      "Resource": "*"
    }
  ]
}
```

### 5.3 Docker Hub Alternative

If using Docker Hub instead of ECR:
```bash
# Login
echo "$DOCKER_HUB_PASSWORD" | docker login --username "$DOCKER_HUB_USERNAME" --password-stdin

# Tag
docker tag sample-app:local $DOCKER_HUB_USERNAME/sample-cicd-app:$IMAGE_TAG

# Push
docker push $DOCKER_HUB_USERNAME/sample-cicd-app:$IMAGE_TAG
docker push $DOCKER_HUB_USERNAME/sample-cicd-app:latest
```

In Jenkins: Add a **Username with password** credential with ID `dockerhub-creds`.

---

## 6. Step 5 — Deployment (EC2 & Kubernetes)

### 6.1 Option A: EC2 Deployment

The `scripts/deploy-ec2.sh` script handles the full deployment cycle:

```bash
# On your EC2 instance:
export AWS_REGION=us-east-1
export ECR_REPO_URI=123456789012.dkr.ecr.us-east-1.amazonaws.com/sample-cicd-app
export IMAGE_TAG=abc1234
bash scripts/deploy-ec2.sh
```

**The zero-downtime trick on a single EC2 instance:**
1. Pull new image (while old container still runs, serving traffic)
2. `docker stop --time=30` — sends SIGTERM, app finishes in-flight requests
3. `docker rm` — remove the old container
4. `docker run --restart unless-stopped` — starts new container
5. Health check loop verifies `/health` returns 200

Total downtime window: ~2–5 seconds (SIGTERM handling time).

**For true zero-downtime on EC2:**
- Use 2 EC2 instances behind an AWS Application Load Balancer
- Deploy to one instance at a time (blue-green or rolling)

### 6.2 Option B: Kubernetes Deployment

#### Prerequisites
```bash
# Create EKS cluster (using eksctl — simplest tool)
eksctl create cluster \
  --name cicd-demo-cluster \
  --region us-east-1 \
  --nodegroup-name standard-workers \
  --node-type t3.medium \
  --nodes 2 \
  --nodes-min 1 \
  --nodes-max 3

# Configure kubectl
aws eks update-kubeconfig \
  --region us-east-1 \
  --name cicd-demo-cluster
```

#### Deploy Everything
```bash
# Update deployment.yaml with your ECR URI first:
# Replace: YOUR_AWS_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/sample-cicd-app:latest
# With:    123456789012.dkr.ecr.us-east-1.amazonaws.com/sample-cicd-app:latest

# Apply in order (dependencies first):
kubectl apply -f kubernetes/configmap.yaml       # Config first
kubectl apply -f kubernetes/deployment.yaml      # Then deployment
kubectl apply -f kubernetes/service.yaml         # Then service

# Watch rollout:
kubectl rollout status deployment/sample-app -w

# Get the external URL:
kubectl get service sample-app-service
# Copy the EXTERNAL-IP (AWS ELB DNS name)
```

#### How Rolling Updates Work (K8s RollingUpdate Strategy)

With our config:
```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxUnavailable: 0
    maxSurge: 1
```

With 2 replicas:

```
Before update:  [Pod v1] [Pod v1]          (2 running)
                                     
Step 1:         [Pod v1] [Pod v1] [Pod v2] (new pod starting, maxSurge=1)
Step 2:         [Pod v1] [Pod v1] [Pod v2] (Pod v2 passes readiness probe)
Step 3:         [Pod v1]          [Pod v2] (1 old pod removed, maxUnavailable=0)
Step 4:         [Pod v1] [Pod v2] [Pod v2] (2nd new pod starting)
Step 5:                  [Pod v2] [Pod v2] (old pod removed)
After update:            [Pod v2] [Pod v2] (2 running, new version)
```

Zero requests are dropped because:
- `maxUnavailable: 0` ensures at least 2 pods always serve traffic
- Readiness probe prevents traffic routing to the new pod until it's ready
- The Service only routes to pods that pass the readiness probe

#### Kubernetes Self-Healing
```bash
# Simulate pod failure:
kubectl delete pod -l app=sample-app

# K8s immediately creates replacement pods:
kubectl get pods -l app=sample-app -w
# NAME                          READY   STATUS              RESTARTS
# sample-app-7f9b4d8c9-new1    0/1     ContainerCreating   0
# sample-app-7f9b4d8c9-new1    1/1     Running             0
```

---

## 7. Step 6 — Monitoring (Prometheus & Grafana)

### 7.1 Deploy Monitoring Stack

```bash
# Create monitoring namespace and deploy Prometheus
kubectl apply -f kubernetes/monitoring/prometheus-configmap.yaml
kubectl apply -f kubernetes/monitoring/prometheus-deployment.yaml

# Deploy Grafana
kubectl apply -f kubernetes/monitoring/grafana-deployment.yaml
kubectl apply -f kubernetes/monitoring/grafana-service.yaml

# Verify all monitoring pods are running:
kubectl get all -n monitoring
```

### 7.2 Access the Monitoring UIs

```bash
# Prometheus UI (for querying metrics directly)
kubectl port-forward svc/prometheus-service 9090:9090 -n monitoring
# → Open http://localhost:9090

# Grafana Dashboard
kubectl port-forward svc/grafana-service 3001:3000 -n monitoring
# → Open http://localhost:3001
# → Login: admin / admin123
```

### 7.3 Prometheus Metrics Our App Exposes

| Metric | Type | Description |
|--------|------|-------------|
| `http_requests_total{method, route, status_code}` | Counter | Total HTTP requests per route |
| `http_request_duration_seconds{method, route}` | Histogram | Request latency in seconds |
| `http_active_requests` | Gauge | Current in-flight requests |
| `process_cpu_seconds_total` | Counter | CPU time consumed |
| `nodejs_heap_size_used_bytes` | Gauge | Node.js heap memory used |
| `nodejs_heap_size_total_bytes` | Gauge | Total heap allocated |
| `nodejs_external_memory_bytes` | Gauge | Memory outside V8 heap |
| `nodejs_gc_duration_seconds` | Histogram | Garbage collection pauses |

### 7.4 PromQL Queries for Grafana Dashboards

```promql
# ── HTTP Request Rate (req/sec over last 5 minutes) ──────────────────────────
rate(http_requests_total[5m])

# ── Error Rate (% of requests returning 5xx) ─────────────────────────────────
sum(rate(http_requests_total{status_code=~"5.."}[5m])) /
sum(rate(http_requests_total[5m])) * 100

# ── P95 Latency ───────────────────────────────────────────────────────────────
histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket[5m])) by (le))

# ── P99 Latency ───────────────────────────────────────────────────────────────
histogram_quantile(0.99, sum(rate(http_request_duration_seconds_bucket[5m])) by (le))

# ── CPU Usage ─────────────────────────────────────────────────────────────────
rate(process_cpu_seconds_total[5m]) * 100

# ── Memory Usage (MB) ─────────────────────────────────────────────────────────
nodejs_heap_size_used_bytes / 1024 / 1024
```

### 7.5 Setting Up Grafana Dashboard

After logging into Grafana (http://localhost:3001):

1. **Datasource is auto-configured** (via the grafana-datasources-config ConfigMap)
2. **Create a Dashboard:**
   - Click **+** → **Dashboard** → **Add visualization**
   - Select datasource: **Prometheus**
   - Paste PromQL queries from above
3. **Import a pre-built dashboard:**
   - Click **+** → **Import**
   - Enter Dashboard ID: **1860** (Node Exporter Full — popular community dashboard)
   - Or ID: **7587** (Express.js metrics)

### 7.6 How Prometheus Scrapes the App

```yaml
# In prometheus.yml:
- job_name: 'sample-cicd-app'
  static_configs:
    - targets: ['sample-app-service.default.svc.cluster.local:80']
```

Every 15 seconds, Prometheus makes:
```
GET http://sample-app-service.default.svc.cluster.local:80/metrics
```

The DNS name `sample-app-service.default.svc.cluster.local` resolves to the Service's ClusterIP inside the cluster. The Service then routes to a Pod.

The response is in **Prometheus text format**:
```
# HELP http_requests_total Total number of HTTP requests received
# TYPE http_requests_total counter
http_requests_total{method="GET",route="/",status_code="200"} 42
http_requests_total{method="GET",route="/health",status_code="200"} 891
```

Prometheus parses this and stores it in its TSDB (time-series database) as time-stamped samples.

---

## 8. Local Testing Commands

### Full Local Test (Without K8s)
```bash
# 1. Build
cd app/
docker build -t sample-app:local .

# 2. Run
docker run -d --name myapp -p 3000:3000 sample-app:local

# 3. Test endpoints
curl http://localhost:3000/
curl http://localhost:3000/health
curl http://localhost:3000/metrics | head -50

# 4. Run unit tests
docker run --rm -e NODE_ENV=test sample-app:local npm test

# 5. Cleanup
docker stop myapp && docker rm myapp
docker rmi sample-app:local
```

### Install and Run Without Docker (for local dev)
```bash
cd app/
npm install
npm start    # → http://localhost:3000
npm test     # → run Jest tests
```

### Validate Kubernetes YAML (without a cluster)
```bash
# Dry-run all manifests:
kubectl apply --dry-run=client -f kubernetes/
kubectl apply --dry-run=client -f kubernetes/monitoring/
```

---

## 9. Troubleshooting

### Jenkins Build Fails at "Push to ECR"
```
Error: An error occurred (AccessDeniedException) when calling the GetAuthorizationToken operation
```
**Fix**: The IAM user/role attached to Jenkins doesn't have `ecr:GetAuthorizationToken`.
Add the ECR IAM policy shown in Step 4.2 to the Jenkins IAM role/user.

### K8s Pod in CrashLoopBackOff
```bash
kubectl describe pod -l app=sample-app     # Check Events section
kubectl logs -l app=sample-app --previous  # Logs from crashed container
```
Common causes:
- Wrong image URI (check ECR URI in deployment.yaml)
- Missing environment variables
- Container exit code 1 = application crash (check app logs)
- OOMKilled = increase memory limit in deployment.yaml

### Docker Build Fails with "npm ERR! network"
```bash
# Docker build args for proxy (if behind corporate firewall):
docker build \
  --build-arg HTTP_PROXY=http://proxy:8080 \
  --build-arg HTTPS_PROXY=http://proxy:8080 \
  -t sample-app:local .
```

### Prometheus Not Scraping the App
```bash
# Check Prometheus targets:
kubectl port-forward svc/prometheus-service 9090:9090 -n monitoring
# Open http://localhost:9090/targets
# Look for sample-cicd-app — status should be "UP"

# If "DOWN": check the service DNS resolution:
kubectl run -it --rm debug --image=curlimages/curl --restart=Never -- \
  curl http://sample-app-service.default.svc.cluster.local:80/metrics
```

### Rolling Update Stuck
```bash
kubectl rollout status deployment/sample-app
# If stuck, describe to see events:
kubectl describe deployment sample-app

# Common cause: image pull error (wrong ECR URI or IAM permissions)
# To undo:
kubectl rollout undo deployment/sample-app
```

---

## Summary of Deliverables

| Deliverable | Location |
|-------------|----------|
| GitHub Repository | Create at github.com |
| Dockerfile | `app/Dockerfile` |
| Application Code | `app/app.js`, `app/package.json` |
| `.env.example` | `app/.env.example` |
| Jenkins Pipeline Script | `jenkins/Jenkinsfile` |
| Kubernetes Deployment | `kubernetes/deployment.yaml` |
| Kubernetes Service | `kubernetes/service.yaml` |
| ConfigMap | `kubernetes/configmap.yaml` |
| Prometheus Config | `kubernetes/monitoring/prometheus-*.yaml` |
| Grafana Config | `kubernetes/monitoring/grafana-*.yaml` |
| EC2 Deploy Script | `scripts/deploy-ec2.sh` |
| Jenkins Setup Guide | `scripts/setup-jenkins.sh` |
| This Documentation | `docs/STEPS.md` |

**Running Application URL**: `http://<LoadBalancer-EXTERNAL-IP>/`
(Obtain after `kubectl get service sample-app-service`)
