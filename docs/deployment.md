# Deploying Pantry Path

One ordered guide to how Pantry Path is deployed on Google Cloud and how to reproduce it, from a fresh machine to a verified deployment. It describes `main`. The details live in the READMEs it links to; this page gives the order and the commands.

Contents: [What's deployed where](#1-whats-deployed-where) · [Prerequisites](#2-prerequisites) · [Setup](#3-setup-terraform) · [Deploying](#4-deploying) · [Verifying](#5-verifying) · [Monitoring](#6-monitoring) · [Teardown and costs](#7-teardown-and-costs) · [Known issues](#8-known-issues)

## 1. What's deployed where

Each environment is its own GCP project, all in Terraform (`infra/`, layout in [infra/README.md](../infra/README.md)):

| | Production | Staging |
|---|---|---|
| GCP project | `arched-catwalk-516022-d2` | `pantrypath-staging-27e5` |
| Deploys from | `main` only | any branch, e.g. a pull request's |
| App mode | `live`: the model server and live store data | `demo`: canned data, no stores, no model server |

What runs in production (staging has the same, minus the model server):

| Piece | What it is | Defined in |
|---|---|---|
| **App**: Cloud Run service `pantrypath-app`, us-east1, public | The FastAPI backend serving the built React app. One instance, always on (chats live in memory). Outgoing traffic leaves from one static IP through Cloud NAT, because Kroger refuses Cloud Run's shared addresses. https://pantrypath-app-916247359437.us-east1.run.app | `infra/modules/app-runtime`, `infra/modules/network`; [backend/README.md](../backend/README.md#deploying-cloud-run) |
| **Migrations**: Cloud Run job `pantrypath-migrate` | `alembic upgrade head`, run before each new app revision | `infra/modules/app-runtime` |
| **Model server**: Cloud Run service `pantrypath-model-server`, us-east1, private | Ollama with the champion (`qwen3:4b-q4_K_M`, `ml/registry/champion.json`) baked into the image. 4 vCPU, 8 GiB, one instance kept warm. Only the app's account (and CI) may call it, with an identity token | `infra/modules/model-runtime`; [ml/README.md](../ml/README.md#deployment-cicd-and-rollback) |
| **Database**: Cloud SQL `pantrypath-db` (Postgres 18) | Accounts, encrypted preferences, saved lists. Outlives a destroy (deletion protection) | `infra/bootstrap/<env>/` (`modules/app-database`) |
| **Airflow VM**: `pantrypath-airflow`, e2-standard-2, us-east1-b | The data pipeline (Airflow in Docker) that builds the dish catalog and the allergen snapshot, with a persistent data disk and daily snapshots. SSH through IAP only | `infra/modules/airflow-vm`; [data-pipeline/README.md](../data-pipeline/README.md) |
| **Artifact Registry** | `pantrypath-app` (app images), `pantrypath-model` (model-server images), `pantrypath-champions` (one champion record per promotion) | `app-runtime`, `model-runtime` |
| **Buckets** | DVC remote `gs://arched-catwalk-516022-d2-dvc/production/dvcstore` (private: catalog, allergen snapshot, saved LLM replies); Terraform state `arched-catwalk-516022-d2-tfstate`. Staging has `pantrypath-staging-27e5-dvc` and `pantrypath-staging-27e5-tfstate` | `infra/bootstrap/<env>/`; state in [infra/README.md](../infra/README.md#state) |
| **Secret Manager** | The store API keys (values added by hand), the database URLs and passwords and the profile key (generated), Airflow's four secrets (generated) | `modules/airflow-secrets`, `modules/app-database` |

GitHub Actions does every deploy. It logs in through workload identity federation, so no key is stored in GitHub (`.github/actions/gcp-login`). Production's login, `pp-github-ci`, is accepted only from `main` in the GitHub `production` environment. A second login, `pp-github-dvc-read`, can only read the DVC bucket, from any branch; the model pipeline and the monitor use it for the catalog.

## 2. Prerequisites

**Tools** (macOS shown; any OS works):

```bash
brew install git gh hashicorp/tap/terraform     # Terraform 1.9 or newer (CI uses 1.15)
brew install --cask gcloud-cli
gh auth login
gcloud auth login && gcloud auth application-default login
git clone https://github.com/Khushal070/Pantry-Path.git && cd Pantry-Path
```

Python 3.12 and DVC are only needed to run the model smoke test or the pipelines locally (`pip install -r ml/requirements.txt -e shared -e data-pipeline -e ml`, as in [ml/README.md](../ml/README.md#setup)).

**Access:**

| To | You need |
|---|---|
| Deploy (run the workflows) | Write access to the GitHub repository. Production runs only from `main` |
| Set the alert secrets | Admin on the GitHub repository |
| Bootstrap an environment (section 3) | Owner of its GCP project |
| See logs, metrics and services | A role such as Viewer plus Logs Viewer on the project |
| Run the model smoke test yourself | `roles/run.invoker` on `pantrypath-model-server`, and read access to the DVC bucket |
| Pull data locally (`dvc pull`) | A Google account that can read `arched-catwalk-516022-d2-dvc` |

**Secrets** (none are in the repository):

| Secret | Where | How it gets there |
|---|---|---|
| Kroger API: `kroger-client-id`, `kroger-client-secret` | Secret Manager, per project | By hand, from a free app at developer.kroger.com: `printf '%s' "$KEY" \| gcloud secrets versions add kroger-client-id --data-file=- --project <project>`. Live mode needs all three store secrets to have a value, or Cloud Run refuses the revision |
| RedCircle (Target fallback): `redcircle-api-key` | Secret Manager | The same command |
| Profile key: `pantrypath-profile-keys` | Secret Manager | Generated by the bootstrap. **Back it up outside the project** (`gcloud secrets versions access latest --secret pantrypath-profile-keys --project <project>`): without it, saved preferences and lists can't be decrypted |
| Database URLs and passwords, Airflow's secrets | Secret Manager | Generated by Terraform |
| Hosted LLM: `llm-api-key` | Secret Manager, production | Made by hand with its value, then imported by Terraform: [A hosted LLM](#a-hosted-llm-claude) |
| DVC data | The private DVC bucket | Pushed by the Airflow VM's pipeline runs; read with a Google login (no key) |
| Alerts: `ALERT_EMAIL_TO`, `ALERT_SMTP_USER`, `ALERT_SMTP_PASSWORD`, `SLACK_WEBHOOK_URL` | GitHub repository secrets | Optional; without them alerts are only logged ([ml/README.md](../ml/README.md#what-you-must-configure)) |

## 3. Setup (Terraform)

Production and staging are already set up; skip to section 4 to redeploy them. For a new environment:

1. **Create the GCP project** and make yourself owner.
2. **Bootstrap**, by hand, once: CI's logins, the state bucket (staging), the DVC bucket, the app's database and its secrets.
   ```bash
   cd infra/bootstrap/<environment>
   terraform init && terraform apply
   terraform output github_actions      # goes into .github/actions/gcp-login
   ```
   For a new project, also update the values that name the old one: `.github/actions/gcp-login`, the project id in `infra/bootstrap/<environment>/main.tf` and `infra/envs/<environment>/variables.tf`, the DVC remote in `.dvc/config`, and the read-only DVC login in `model-pipeline.yml` and `monitor.yml` (`terraform output github_dvc_reader`). Then back up the profile key (section 2).
3. **Add the store API keys** to Secret Manager (section 2).
4. **The environment itself** (`infra/envs/<environment>/`: network, Airflow VM, Cloud Run services, accounts) needs no separate step. Every deploy workflow runs `terraform apply` there first. To look before deploying:
   ```bash
   cd infra/envs/<environment> && terraform init && terraform plan
   ```

More on bootstrap, state and running Terraform locally: [infra/README.md](../infra/README.md#cis-login-bootstrap).

## 4. Deploying

By hand, from Actions → the workflow → Run workflow, or with `gh`. Each workflow applies the environment's Terraform first. Production runs only from `main`, and one production run happens at a time (deploys and teardown share a concurrency group). On a fresh environment, deploy in this order, because each step needs the data or services of the one before:

```bash
# 1. Data pipeline: brings up the Airflow VM and deploys the pipeline (6 to 10 minutes).
#    Its build_reference_data DAG runs weekly there and pushes new data versions to DVC.
gh workflow run deploy-data-pipeline.yml --ref main -f environment=production

# 2. Model server (production only): image push, champion record, new Cloud Run revision,
#    smoke test, automatic rollback if the smoke test fails (about 18 minutes)
gh workflow run model-pipeline.yml --ref main -f release=true

# 3. App: build (frontend + backend, with the DVC data), migrations, new revision, smoke
#    test, traffic back to the previous revision if it fails (about 5 minutes)
gh workflow run deploy-app.yml --ref main -f environment=production

# Follow a run
gh run list --workflow deploy-app.yml --limit 1
gh run watch <run id>
```

The app's build and the model release pull the catalog, the allergen snapshot and the saved LLM replies at the versions the committed `.dvc` pointers name. On a new project the DVC bucket starts empty. Copy those versions into it (`dvc pull` from the old remote, `dvc push` to the new one), or run `build_reference_data` once on the VM and commit the pointers it writes ([data-pipeline/README.md](../data-pipeline/README.md), section 5).

Staging: the same app and data pipeline commands with `--ref <branch> -f environment=staging` (no model release: staging has no model server).

What goes out with which deploy:
- **A catalog refresh** (new `.dvc` pointers committed): the next app deploy (step 3). The app's image includes the catalog.
- **A new champion** (a prompt, setting or model), promoted by pull request: the model release (step 2: the champion record, and the model server, which serves a different model only when the model itself changed) and the app deploy (step 3: the app runs the champion's prompts and settings).
- The model release and the app deploy each run a smoke test and roll back automatically if it fails.

To redeploy production as it stands, run step 3 only. What each workflow does step by step: [backend/README.md](../backend/README.md#deploying-cloud-run) (app), [ml/README.md](../ml/README.md#deployment-cicd-and-rollback) (model server, rollback), [data-pipeline/README.md](../data-pipeline/README.md) and [infra/README.md](../infra/README.md#deploying-stopping-destroying) (Airflow VM).

### A hosted LLM: Claude

The project's hosted LLM is Claude (Anthropic); production uses Claude Haiku 5.5 for "Ask a stronger model" only and runs A1, A2 and A3 on the model server. The model server is slow on Cloud Run's CPUs (a dish outside the catalog could take 20 s just to plan). With the key the app:
- offers **"Not right? Ask a stronger model"**, which redoes a dish's ingredients (A2) on Claude when the shopper asks. Only the dish's name is sent.
- can run **A1**, which reads the chat, on Claude (`app_a1_model = "api"`). That sends the shopper's messages: the dish, ZIP code, diet and allergens they typed.
- can run **A2**, a dish's ingredients and the guided build's dish plan, on Claude (`app_a2_model = "api"`). Only the dish's name is sent.
- can run **A3**, the shopping list writer, on Claude (`app_a3_model = "api"`). That sends A3's whole input: the store results (products, prices) and the shopper's diet, allergens and extras.

Verdicts still come from `diet_rules` either way. To set it up in production (someone with access to the project):

1. **Get an Anthropic API key** (platform.claude.com). Every chat and search calls it, so use an account with billing set up.
2. **Store it in Secret Manager**, once, before the deploy. Make the secret by hand with the key as its first version: Terraform then imports it (`infra/envs/production/imports.tf`) and manages the secret, never its versions, so the key isn't in Terraform's state and a revision never points at an empty secret:
   ```bash
   printf '%s' "$KEY" | gcloud secrets create llm-api-key --data-file=- \
     --replication-policy=automatic --project arched-catwalk-516022-d2
   ```
   To replace the key later: `printf '%s' "$KEY" | gcloud secrets versions add llm-api-key --data-file=- --project arched-catwalk-516022-d2`, then redeploy the app (step 4).
3. **These variables' `default`s** in `infra/envs/production/variables.tf` (shown as name = value) set it up; change them by pull request to `main` (production deploys only `main`). Production runs A1, A2 and A3 on the model server and "Ask a stronger model" on Claude Haiku 5.5:
   ```hcl
   app_llm_api_key_secret = "llm-api-key"      # turns on "Ask a stronger model"
   app_llm_provider       = "anthropic"        # Claude only (anything else fails validation)
   app_llm_model          = "claude-haiku-5-5" # empty: data-pipeline/config/pipeline.yaml's default (claude-opus-5-5)
   app_a1_model           = "local"            # A1 on the model server ("api": on Claude)
   app_a2_model           = "local"            # A2 and the dish plan on the model server
   app_a3_model           = "local"            # A3 on the model server
   ```
4. **Deploy the app**: `gh workflow run deploy-app.yml --ref main -f environment=production`. Its `terraform apply` lets the app's account read the secret and sets `LLM_API_KEY`, `LLM_PROVIDER`, `LLM_MODEL` and `PANTRYPATH_A1_MODEL` / `_A2_` / `_A3_` on the service.
5. **Check it**:
   ```bash
   curl -fsS $URL/api/config | jq '{a1: .engine.a1_model, a2: .engine.a2_model, a3: .engine.a3_model, stronger: .stronger_model}'
   # {"a1": "local", "a2": "local", "a3": "local",
   #  "stronger": {"available": true, "label": "Claude"}}
   ```
   `"local"` for a task set to `"api"` means the app found no usable key. Its log says why: look for `PANTRYPATH_A1_MODEL=api, but there is no hosted model` (or A2, A3).

To move a task to Claude, set its `app_aN_model = "api"` and redeploy (`"local"` moves it back); `app_llm_api_key_secret = ""` turns all of it off. Locally, the same switches are `PANTRYPATH_A1_MODEL=api` etc. in `.env`, next to `LLM_API_KEY`.

## 5. Verifying

```bash
URL=https://pantrypath-app-916247359437.us-east1.run.app   # also in the deploy run's log

curl -fsS $URL/api/health
# {"status":"ok","mode":"live"}

curl -fsS $URL/api/config | jq '{mode, model: .engine.model.ollama, prompts: .engine.prompt_versions, stores: .engine.stores, store_problem: .engine.store_problem}'
# mode "live", model "qwen3:4b-q4_K_M", prompt versions a1/a2/a3/plan, stores ["kroger","target"], store_problem null
```

`/api/health` and `/api/config` don't call the model server. To check the model end to end:

- **A sample request in the UI.** Open the URL, create an account and set preferences (an allergy, a diet, a ZIP code). Then type a dish, for example "I feel like quiche tonight", answer the questions and confirm. You should get a shopping list with each product's check, the stores, and a route link. The first message runs A1 on the model server, and the answer runs A3.
- **The model smoke test**: 3 A1 chats, 1 A2 dish and 1 A3 answer against the deployed model server. The release runs it after every deploy (step "Smoke test the new revision" in the release job's log). To run it yourself (needs `run.invoker` and the catalog, section 2), from `ml/`:
  ```bash
  (cd .. && dvc pull data-pipeline/data/processed/dish_profiles.json.dvc data-pipeline/data/processed/pantrypath.sqlite.dvc)
  export MODEL_SERVER_URL="$(gcloud run services describe pantrypath-model-server \
    --region us-east1 --project arched-catwalk-516022-d2 --format 'value(status.url)')"
  export MODEL_SERVER_TOKEN="$(gcloud auth print-identity-token)"
  python serving/latency_check.py --smoke
  ```
  Without a token the service answers 403. That still shows it exists; a 404 means there is no service.

## 6. Monitoring

- **Cloud Run metrics**: Console → Cloud Run → a service → Observability. Request count, latencies, container instances, CPU and memory, for the app and the model server (`docs/images/cloudrun-observability.png`).
- **Logs**: Logs Explorer in the project. The queries for the app, the migrations job, the model server and the Airflow VM's containers are in [infra/README.md](../infra/README.md#logs). From the command line:
  ```bash
  gcloud run services logs read pantrypath-app --region us-east1 --project arched-catwalk-516022-d2 --limit 50
  ```
- **The model monitor**: `.github/workflows/monitor.yml` runs weekly. It checks for data shift (the catalog's DVC hashes and the data pipeline's statistics against the champion's) and decay (the champion on the CI evaluation slice against `ml/configs/gates.yaml`). When a check fires, it starts the model pipeline with release off and sends an alert. It changes nothing in production: a fix reaches users only through a reviewed pull request and the deploys in section 4. Simulate a firing with `gh workflow run monitor.yml -f simulate=data_shift -f evaluate=false`. Details: [ml/README.md](../ml/README.md#monitoring-and-retraining-adapted-for-a-pre-trained-llm).
- **Pipeline alerts**: the model pipeline and the monitor alert through `pantrypath_ml.notify`, and the data pipeline through its own alerts (drift, failed tasks). All are emailed or posted only when the alert secrets are set.

## 7. Teardown and costs

```bash
# stop: Airflow VM stopped, app and model server scaled to zero, database stopped
gh workflow run infra-teardown.yml -f environment=production -f action=stop -f confirm=production
# destroy: terraform destroy of infra/envs/<environment>/ (bootstrap's buckets, database and logins stay)
gh workflow run infra-teardown.yml -f environment=staging -f action=destroy -f confirm=staging
```

The next deploy brings either back (section 4). What's billed:

| State | Billed |
|---|---|
| Up | The app's always-on instance; the model server's warm instance (4 vCPU, 8 GiB, CPU billed at the lower idle rate between requests); the Airflow VM (e2-standard-2) and its disks; Cloud SQL (`db-g1-small`); the static IP and Cloud NAT; storage in Artifact Registry and the buckets |
| Stopped | Disks (the VM's: about $6 a month), the database's storage, the static IP, Artifact Registry and bucket storage |
| Destroyed | What's in `bootstrap/`: the database's storage, the DVC and state buckets, the disk snapshots for 7 days |

Details, and what each action keeps: [infra/README.md](../infra/README.md#deploying-stopping-destroying).

## 8. Known issues

As of 2026-12-05:

- **The model server after #29.** #29 moved it to an L4 GPU in us-east4. Its release (run 47574676470) deleted the us-east1 service, then failed to create the GPU one: the project has no Cloud Run L4 quota. Live chats failed until #30 reverted to CPU in us-east1, and release run 47576499375 recreated the service at the same URL. It runs on CPU again, so A1 and A2 are slower than the `gates.yaml` latency targets ([ml/README.md](../ml/README.md#latency)). The GPU can come back once quota is granted.
- **Evaluate's DVC access.** From #22 to #33, the model pipeline's `evaluate` job failed on every run: it pulled the catalog from the private bucket without logging in (401). #34 added the read-only login, and evaluate passed on that pull request (run 47584715125). The run on `main` after the merge was cancelled, so `main` has no green model pipeline run yet. Pull requests from forks still can't pull the catalog.
- **Alerts are only logged.** The four alert secrets aren't set, so no email or Slack message is sent (`emailed: False` in the notify step).
- **The monitor needs to be on `main`.** GitHub schedules workflows, and offers Run workflow, only for workflows on the default branch.
- **The old model server.** `pantrypath-model-server` in the earlier project `pantry-path-team11` (CPU, before #26) is still up and unused. #26 says to shut it down.
