# CI/CD Pipeline Demo

[![CI/CD Status](https://img.shields.io/badge/CI%2FCD-Jenkins-blue?logo=jenkins)](https://jenkins.io)
[![Docker](https://img.shields.io/badge/Docker-Containerized-2496ED?logo=docker)](https://docker.com)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-EKS-326CE5?logo=kubernetes)](https://kubernetes.io)
[![AWS](https://img.shields.io/badge/Registry-AWS%20ECR-FF9900?logo=amazon-aws)](https://aws.amazon.com/ecr/)
[![Node.js](https://img.shields.io/badge/Node.js-18%20LTS-339933?logo=node.js)](https://nodejs.org)

> A production-ready CI/CD pipeline that automatically builds, tests, and deploys a containerized Node.js application to Kubernetes whenever code is pushed to GitHub.

---

## Architecture

```
Git Push → GitHub → Jenkins → Docker Build → Tests → AWS ECR → Kubernetes → Prometheus + Grafana
```

## Project Structure

```
.
├── app/
│   ├── app.js              # Node.js Express application (main entrypoint)
│   ├── package.json        # NPM dependencies (Express, prom-client, Jest)
│   ├── Dockerfile          # Multi-stage Docker build
│   ├── .dockerignore       # Docker build context exclusions
│   ├── .env.example        # Environment variable template
│   └── tests/
│       └── app.test.js     # Jest + Supertest integration tests
├── jenkins/
│   └── Jenkinsfile         # Declarative CI/CD pipeline (5 stages)
├── kubernetes/
│   ├── deployment.yaml     # K8s Deployment (2 replicas, rolling update)
│   ├── service.yaml        # K8s LoadBalancer Service (port 80 → 3000)
│   ├── configmap.yaml      # Application configuration
│   └── monitoring/
│       ├── prometheus-configmap.yaml    # Prometheus scrape config
│       ├── prometheus-deployment.yaml  # Prometheus + RBAC
│       ├── grafana-deployment.yaml     # Grafana + datasource config
│       └── grafana-service.yaml        # Grafana NodePort service
├── scripts/
│   ├── deploy-ec2.sh       # EC2 deployment script (Option A)
│   └── setup-jenkins.sh    # Jenkins setup reference guide
├── docs/
│   └── STEPS.md            # Detailed step-by-step documentation
└── README.md
```

## Quick Start — Local Testing

```bash
# 1. Clone the repository
git clone https://github.com/<your-username>/cicd-pipeline-demo.git
cd cicd-pipeline-demo

# 2. Build Docker image
cd app && docker build -t sample-app:local .

# 3. Run the container
docker run -d --name sample-app -p 3000:3000 sample-app:local

# 4. Test the application
curl http://localhost:3000/          # → Hello message
curl http://localhost:3000/health    # → {"status":"healthy",...}
curl http://localhost:3000/metrics   # → Prometheus metrics

# 5. Run tests
docker run --rm -e NODE_ENV=test sample-app:local npm test

# 6. Cleanup
docker stop sample-app && docker rm sample-app
```

## CI/CD Pipeline Stages

| Stage | Description | On Failure |
|-------|-------------|------------|
| **1. Checkout** | Pull code from GitHub via SCM | Pipeline aborts |
| **2. Build** | `docker build` with Git SHA tag | Pipeline aborts |
| **3. Test** | `npm test` inside Docker container | Pipeline aborts (image NOT pushed) |
| **4. Push to ECR** | `docker push` to AWS ECR (main branch only) | Pipeline fails |
| **5. Deploy** | `kubectl set image` → rolling update | Auto-rollback triggered |

## Application Endpoints

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/` | GET | Main application response with version info |
| `/health` | GET | Kubernetes liveness/readiness probe endpoint |
| `/metrics` | GET | Prometheus metrics (CPU, memory, HTTP stats) |

## Deployment Options

### Option A: Kubernetes (Recommended)
```bash
# Apply all manifests
kubectl apply -f kubernetes/configmap.yaml
kubectl apply -f kubernetes/deployment.yaml
kubectl apply -f kubernetes/service.yaml

# Get application URL
kubectl get service sample-app-service
# Copy EXTERNAL-IP → http://<EXTERNAL-IP>/
```

### Option B: EC2
```bash
export AWS_REGION=us-east-1
export ECR_REPO_URI=<your-account>.dkr.ecr.us-east-1.amazonaws.com/sample-cicd-app
export IMAGE_TAG=latest
bash scripts/deploy-ec2.sh
```

## Monitoring

### Deploy Prometheus + Grafana
```bash
kubectl apply -f kubernetes/monitoring/
```

### Access Dashboards
```bash
# Prometheus
kubectl port-forward svc/prometheus-service 9090:9090 -n monitoring
# → http://localhost:9090

# Grafana (admin / admin123)
kubectl port-forward svc/grafana-service 3001:3000 -n monitoring
# → http://localhost:3001
```

### Key Metrics Monitored
- HTTP request rate (requests/second)
- P95/P99 response latency
- Error rate (4xx, 5xx)
- Node.js heap memory usage
- CPU utilization
- Container health (via K8s pod status)

## Jenkins Setup

Run the interactive setup guide:
```bash
bash scripts/setup-jenkins.sh
```

Or see the detailed guide in [`docs/STEPS.md`](docs/STEPS.md).

### Required Jenkins Plugins
- Pipeline, Git, GitHub Integration
- Docker Pipeline, Amazon ECR
- AWS Credentials, Kubernetes CLI
- Blue Ocean (recommended)

### Required Jenkins Credentials
| ID | Type | Used For |
|----|------|----------|
| `aws-credentials` | AWS Credentials | ECR authentication |
| `aws-account-id` | Secret text | ECR URI construction |
| `kubeconfig-creds` | Secret file | kubectl EKS access |

## Technology Stack

| Component | Technology | Version |
|-----------|------------|---------|
| Application | Node.js + Express | 18 LTS |
| Containerization | Docker | Latest |
| CI/CD | Jenkins | LTS |
| Container Registry | AWS ECR | — |
| Orchestration | Kubernetes (EKS) | 1.28+ |
| Metrics | Prometheus | 2.48.0 |
| Dashboards | Grafana | 10.2.0 |
| Testing | Jest + Supertest | 29.x |

## Deliverables Checklist

- [x] GitHub repository with application code
- [x] Dockerfile (multi-stage, non-root, health check)
- [x] Jenkins pipeline script (5 stages, auto-rollback)
- [x] Running application on `/health` endpoint
- [x] Kubernetes Deployment + Service + ConfigMap
- [x] Prometheus + Grafana monitoring stack
- [x] EC2 deployment script (alternative option)
- [x] Step-by-step documentation (`docs/STEPS.md`)

## Documentation

See [`docs/STEPS.md`](docs/STEPS.md) for:
- Architecture deep-dive
- Why each technology was chosen
- Jenkins webhook setup
- ECR IAM permissions
- Kubernetes rolling update mechanics
- PromQL queries for Grafana dashboards
- Troubleshooting guide

---

*DevOps Assignment — CI/CD Pipeline Implementation (2–3 Years Experience Level)*
