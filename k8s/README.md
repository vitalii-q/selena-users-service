# Users Service Kubernetes Configuration

This directory is the canonical location for Kubernetes manifests and the Helm chart owned by `users-service`.

The local Kubernetes application connects to the existing Selena Docker PostgreSQL through `host.minikube.internal:9265`. Do not create another PostgreSQL server for this service. The local Kubernetes Secret `users-db-secret` must contain credentials for the isolated `users_k8s` database and role; never commit or print Secret values.

The Compose `.env` and Kubernetes Pod use different network paths to reach that PostgreSQL container. A Compose container on the Docker application network uses the service DNS name `users-db` and the container port `5432`. A Pod in Minikube cannot use that Compose-only DNS name; it connects through the Mac host alias `host.minikube.internal` and Docker's published host port `9265`, which forwards to PostgreSQL's container port `5432`. The application retains the existing variable name `USERS_POSTGRES_DB_PORT_INNER`, but its value is network-context-specific: `9265` in this Kubernetes ConfigMap. Do not copy the Compose host/port into the Kubernetes configuration.

Kubernetes intentionally uses the separate logical database `users_k8s`, not the Compose database `users_db`, so Kubernetes migration and seed operations do not touch the existing Compose application's database.

The base application resources target namespace `selena-dev` and use a ClusterIP Service. The Deployment and chart default to two application replicas for the service-balancing exercise. PostgreSQL remains the existing Docker service and is not scaled by this configuration. A one-shot migration/seed Job runs before the Deployment so application Pod restarts do not rerun migrations.

The current image exposes `/health` and `/ready`; startup and liveness probes use `/health`. Readiness runs a SQL `SELECT 1` with `psql` and environment variables sourced from the Secret. It does not print credentials.

The base application manifests and chart do not create a database, PVC, Ingress, or cloud resource. The chart's image pull policy is set for the preloaded local Minikube image; a future registry workflow can supply different image values without changing application code. The local Ingress exercise is maintained separately under `local/ingress/`.

## Local Ingress on macOS with the Docker driver

The Minikube `ingress` addon is documented as Linux-only for the Docker driver on macOS. The cluster can still run a controller installed directly with Helm. This project pins the official Traefik chart to `42.4.3`, which supports Kubernetes `1.30+`; the current cluster is Kubernetes `1.32.0`. Traefik is installed with a `ClusterIP` Service, so it is reachable from the Mac only through a local `kubectl port-forward` and is not published to the internet.

Install or update the controller from the `users-service` repository root:

```sh
helm repo add traefik https://traefik.github.io/charts
helm repo update traefik
helm --kube-context selena-local upgrade --install traefik traefik/traefik \
  --version 42.4.3 \
  --namespace traefik-system --create-namespace \
  --values k8s/local/ingress/traefik-values.yaml
```

Apply the Users Ingress:

```sh
kubectl --context=selena-local apply -f k8s/local/ingress/ingress.yaml
```

In one terminal, forward the controller's HTTP Service port:

```sh
kubectl --context=selena-local -n traefik-system port-forward service/traefik 18080:80
```

In another terminal, test the local hostname, path, and backend Service port:

```sh
curl --resolve users.selena.test:18080:127.0.0.1 -i \
  http://users.selena.test:18080/health
```

The expected response is HTTP 200 from Users. `k8s/local/ingress/ingress.yaml` routes host `users.selena.test`, path `/`, to `users-service:9065`. This exercises the Ingress Controller and its routing rule while keeping the listener local to the Mac.

If only direct app access is needed, use `kubectl --context=selena-local -n selena-dev port-forward service/users-service 19065:9065` and `curl -i http://127.0.0.1:19065/health`.
