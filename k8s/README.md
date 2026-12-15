# Users Service Kubernetes Configuration

This directory is the canonical location for Kubernetes manifests and the Helm chart owned by `users-service`.

The local Kubernetes application connects to the existing Selena Docker PostgreSQL through `host.minikube.internal:9265`. Do not create another PostgreSQL server for this service. The local Kubernetes Secret `users-db-secret` must contain credentials for the isolated `users_k8s` database and role; never commit or print Secret values.

The Compose `.env` and Kubernetes Pod use different network paths to reach that PostgreSQL container. A Compose container on the Docker application network uses the service DNS name `users-db` and the container port `5432`. A Pod in Minikube cannot use that Compose-only DNS name; it connects through the Mac host alias `host.minikube.internal` and Docker's published host port `9265`, which forwards to PostgreSQL's container port `5432`. The application retains the existing variable name `USERS_POSTGRES_DB_PORT_INNER`, but its value is network-context-specific: `9265` in this Kubernetes ConfigMap. Do not copy the Compose host/port into the Kubernetes configuration.

Kubernetes intentionally uses the separate logical database `users_k8s`, not the Compose database `users_db`, so Kubernetes migration and seed operations do not touch the existing Compose application's database.

The base application resources target namespace `selena-dev` and use a ClusterIP Service. The Deployment and chart default to two application replicas for the service-balancing exercise. PostgreSQL remains the existing Docker service and is not scaled by this configuration. A one-shot migration/seed Job runs before the Deployment so application Pod restarts do not rerun migrations.

The current image exposes `/health` and `/ready`; startup and liveness probes use `/health`. Readiness runs a SQL `SELECT 1` with `psql` and environment variables sourced from the Secret. It does not print credentials.

The base application manifests do not create a database, PVC, Ingress, or cloud resource. The Helm chart can create an optional Ingress when enabled. The local overlay is maintained in `helm/values-local.yaml`; it uses the preloaded local Minikube image and the existing Docker PostgreSQL service. The chart does not create or contain database credentials.

## Helm chart

The chart templates the same Deployment, ClusterIP Service, ConfigMap, probes, resource requests/limits, replica count, Secret references, and optional Ingress as the verified local setup. `helm/values.yaml` contains portable defaults. Local-only image, database network, replica, and Ingress settings are in `helm/values-local.yaml`.

Validate and render the chart from the `users-service` repository root:

```sh
helm lint k8s/helm --values k8s/helm/values-local.yaml
helm template users-service k8s/helm \
  --namespace selena-dev \
  --values k8s/helm/values-local.yaml
```

The namespace and `users-db-secret` must already exist. Install the chart into the existing local setup:

```sh
helm --kube-context selena-local upgrade --install users-service k8s/helm \
  --namespace selena-dev \
  --values k8s/helm/values-local.yaml \
  --take-ownership --wait --timeout 180s
```

`--take-ownership` is needed for the initial adoption of resources previously applied with `kubectl`. Do not use it to adopt unrelated resources. Subsequent upgrades can omit the flag:

```sh
helm --kube-context selena-local upgrade users-service k8s/helm \
  --namespace selena-dev \
  --values k8s/helm/values-local.yaml \
  --wait --timeout 180s
```

Check the release and app rollout:

```sh
helm --kube-context selena-local -n selena-dev status users-service
kubectl --context=selena-local -n selena-dev rollout status deployment/users-service
kubectl --context=selena-local -n selena-dev get pods,service,endpoints,ingress
```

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

With `ingress.enabled: true` in `helm/values-local.yaml`, the Helm release creates `users-service-local` from `helm/templates/ingress.yaml`. `local/ingress/ingress.yaml` is the equivalent standalone manifest for setups managed directly with `kubectl`; do not apply it separately while Helm manages the release.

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
