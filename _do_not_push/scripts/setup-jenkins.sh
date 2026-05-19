#!/usr/bin/env bash
# ==============================================================================
#  scripts/setup-jenkins.sh
#  Jenkins Setup Reference Script
#
#  This script is a REFERENCE GUIDE — not meant to be run as-is on your machine.
#  It documents every step needed to configure Jenkins for this CI/CD pipeline.
#
#  Run it to print a setup checklist:
#    bash scripts/setup-jenkins.sh
# ==============================================================================

cat << 'EOF'
======================================================================
  JENKINS SETUP GUIDE — CI/CD Pipeline
======================================================================

PART 1: INSTALL JENKINS
────────────────────────────────────────────────────────────────────
Option A: Docker (quickest for local dev)
  docker run -d \
    --name jenkins \
    --restart unless-stopped \
    -p 8080:8080 -p 50000:50000 \
    -v jenkins_home:/var/jenkins_home \
    -v /var/run/docker.sock:/var/run/docker.sock \
    jenkins/jenkins:lts-jdk17

  # Get initial admin password:
  docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword

Option B: EC2 (Amazon Linux 2023)
  sudo wget -O /etc/yum.repos.d/jenkins.repo \
    https://pkg.jenkins.io/redhat-stable/jenkins.repo
  sudo rpm --import https://pkg.jenkins.io/redhat-stable/jenkins.io-2023.key
  sudo yum install -y jenkins java-17-amazon-corretto docker
  sudo systemctl enable --now jenkins docker
  sudo usermod -aG docker jenkins

  # Get initial admin password:
  sudo cat /var/lib/jenkins/secrets/initialAdminPassword

PART 2: INSTALL REQUIRED PLUGINS
────────────────────────────────────────────────────────────────────
Navigate to: Manage Jenkins → Plugins → Available Plugins

Install these plugins (search by name):

  ✅ Pipeline                   (Declarative Pipeline DSL)
  ✅ Git                        (Git SCM integration)
  ✅ GitHub Integration         (Webhook support)
  ✅ Docker Pipeline            (docker.build(), docker.push() DSL)
  ✅ Amazon ECR                 (ECR login helper)
  ✅ AWS Credentials            (AWS Access Key binding)
  ✅ Kubernetes CLI             (kubectl in pipeline steps)
  ✅ Blue Ocean                 (Modern pipeline UI — recommended)
  ✅ Timestamper               (Add timestamps to build logs)
  ✅ AnsiColor                  (Colored terminal output)
  ✅ Build Discarder            (Auto-cleanup old builds)

Restart Jenkins after installation.

PART 3: CONFIGURE CREDENTIALS
────────────────────────────────────────────────────────────────────
Navigate to: Manage Jenkins → Credentials → System → Global credentials

Add the following credentials:

  1. AWS Credentials (for ECR push)
     Kind:         AWS Credentials
     ID:           aws-credentials    ← must match Jenkinsfile exactly
     Description:  AWS credentials for ECR and EKS access
     Access Key:   <your-aws-access-key-id>
     Secret Key:   <your-aws-secret-access-key>

  2. AWS Account ID (for ECR URI construction)
     Kind:         Secret text
     ID:           aws-account-id
     Secret:       <your-12-digit-aws-account-id>

  3. kubeconfig (for kubectl access to EKS cluster)
     Kind:         Secret file
     ID:           kubeconfig-creds   ← must match Jenkinsfile exactly
     File:         Upload your ~/.kube/config file
     
     # To get kubeconfig from EKS:
     aws eks update-kubeconfig \
       --region us-east-1 \
       --name <your-cluster-name> \
       --kubeconfig /tmp/kubeconfig
     # Then upload /tmp/kubeconfig as the secret file

PART 4: CREATE ECR REPOSITORY
────────────────────────────────────────────────────────────────────
  aws ecr create-repository \
    --repository-name sample-cicd-app \
    --region us-east-1 \
    --image-scanning-configuration scanOnPush=true \
    --encryption-configuration encryptionType=AES256

  # Note the repositoryUri from the output — add it to your .env.example

PART 5: CREATE JENKINS PIPELINE JOB
────────────────────────────────────────────────────────────────────
  1. Click "New Item" on Jenkins dashboard
  2. Enter name: "cicd-pipeline-demo"
  3. Select: "Multibranch Pipeline" → OK
  
  4. Under "Branch Sources":
     - Click "Add source" → GitHub
     - Repository URL: https://github.com/<your-username>/cicd-pipeline-demo
     - Credentials: Add your GitHub PAT (Personal Access Token)
  
  5. Under "Build Configuration":
     - Mode: by Jenkinsfile
     - Script Path: jenkins/Jenkinsfile
  
  6. Click Save → "Scan Multibranch Pipeline Now"

PART 6: CONFIGURE GITHUB WEBHOOK
────────────────────────────────────────────────────────────────────
  In your GitHub repository:
  Settings → Webhooks → Add webhook

    Payload URL:  http://<your-jenkins-ip>:8080/github-webhook/
    Content type: application/json
    Secret:       (leave empty or set in Jenkins GitHub plugin settings)
    Events:       Just the push event
    Active:       ✅ checked

  Test the webhook: make a commit and push — Jenkins should trigger automatically.

PART 7: VERIFY PIPELINE RUNS
────────────────────────────────────────────────────────────────────
  Expected pipeline output per stage:

  Stage 1 — Checkout:
    ✅ Code checked out at commit <SHA>
    ✅ Git log shows last 5 commits

  Stage 2 — Build Docker Image:
    ✅ docker build completes
    ✅ Image size shown (should be ~150MB for node:18-alpine)

  Stage 3 — Test:
    ✅ All Jest tests pass (12 tests across 4 describe blocks)
    ✅ Coverage report generated

  Stage 4 — Push to ECR:
    ✅ ECR login successful
    ✅ Both :sha-tag and :latest pushed
    ✅ Image visible in AWS Console → ECR → sample-cicd-app

  Stage 5 — Deploy to K8s:
    ✅ kubectl set image succeeds
    ✅ kubectl rollout status shows complete
    ✅ New pods running with new image SHA

PART 8: USEFUL COMMANDS
────────────────────────────────────────────────────────────────────
  # Check deployment status:
  kubectl get deployment sample-app -o wide

  # Watch pod rolling update:
  kubectl rollout status deployment/sample-app -w

  # Check pod logs:
  kubectl logs -l app=sample-app --tail=100 -f

  # Get service external IP/URL:
  kubectl get service sample-app-service

  # Access Prometheus:
  kubectl port-forward svc/prometheus-service 9090:9090 -n monitoring

  # Access Grafana:
  kubectl port-forward svc/grafana-service 3001:3000 -n monitoring

  # Rollback if something breaks:
  kubectl rollout undo deployment/sample-app

======================================================================
  Jenkins is ready! 🚀
======================================================================
EOF
