# PowerDNS Admin (Ruby on Rails + SQLite)

A clean, modern, self-hosted web interface for managing **PowerDNS Authoritative Server** instances exclusively through the PowerDNS HTTP/JSON API (`/api/v1/servers/{server_id}/...`).

Built with **Ruby on Rails 8**, **SQLite (WAL mode)**, **Hotwire (Turbo + Stimulus)**, **Tailwind CSS**, and **Faraday**.

---

## Architecture & Highlights

- **API-First Integration**: Communicates exclusively with PowerDNS Authoritative Server over HTTP/JSON using `X-API-Key` authentication. It never writes directly to PowerDNS's backend database, keeping SOA serial increments, DNSSEC metadata, and backend storage safely managed by PowerDNS.
- **SQLite Local Persistence**: Stores user accounts, roles, encrypted PowerDNS server credentials, record templates, global app settings, and immutable audit logs in SQLite with WAL mode enabled.
- **Zero-Bloat Stack**: No Redis or external worker daemons required.
- **Encrypted API Keys**: `PdnsServer#api_key` is encrypted at rest using Rails Active Record Encryption and filtered from all Rails logs.

---

## Screenshots

### Dashboard
![Dashboard](docs/screenshots/dashboard.png)

### Zones Management
![Zones Management](docs/screenshots/zones.png)

### Zone Detail & RRset Editor
![Zone Detail and RRset Editor](docs/screenshots/zone-records.png)

### Audit Logs (Expandable JSON Diff)
![Audit Logs](docs/screenshots/audit-logs.png)

---

## Prerequisites

- **Ruby** 3.3+ (tested with Ruby 4.0) & **Bundler**
- **PowerDNS Authoritative Server** with the HTTP API enabled

### Enabling the PowerDNS Authoritative API

Ensure the following settings are enabled in your PowerDNS `pdns.conf`:

```ini
api=yes
api-key=your-strong-secret-api-key
webserver=yes
webserver-address=0.0.0.0
webserver-port=8081
webserver-allow-from=127.0.0.1,172.16.0.0/12
```

Restart PowerDNS after updating `pdns.conf`. You can verify the API is reachable with:

```bash
curl -H "X-API-Key: your-strong-secret-api-key" http://<pdns-host>:8081/api/v1/servers/localhost
```

> **Note:** PowerDNS Authoritative Server almost always uses `localhost` as its `server_id` in the API path (`/api/v1/servers/localhost`), even when accessed over a remote IP or container network.

---

## Setup & Installation

### 1. Clone the Repository and Install Dependencies

```bash
git clone https://github.com/gamclean/powerdns-admin.git
cd powerdns-admin
bundle install
```

### 2. Initialize the Database & Seed Default Data

```bash
bin/rails db:prepare db:seed
```

This creates the SQLite database in `storage/development.sqlite3` (WAL mode) and seeds:
- **Default Admin Account**: `admin@example.com` / `changeme123`
- **Sample PowerDNS Server**: `Primary Authoritative` (configurable via env vars below or in the UI)
- **Default Record Template**: `Basic Web Hosting`
- **Default App Settings**: TTL `3600`, audit retention `90` days, standard DNS record types

### 3. Build Tailwind CSS & Start the Server

```bash
bin/rails tailwindcss:build
bin/rails server
```

Open **http://127.0.0.1:3000** in your browser and sign in with:
- **Email**: `admin@example.com`
- **Password**: `changeme123`

*(Change the default admin password immediately in **Settings → Users & Roles**.)*

### Optional Environment Variables

| Variable | Description | Default |
| :--- | :--- | :--- |
| `ADMIN_EMAIL` | Initial seeded administrator email | `admin@example.com` |
| `ADMIN_PASSWORD` | Initial seeded administrator password (min 8 chars) | `changeme123` |
| `PDNS_API_URL` | Initial seeded PowerDNS base URL | `http://127.0.0.1:8081` |
| `PDNS_SERVER_ID` | Initial seeded PowerDNS server ID | `localhost` |
| `PDNS_API_KEY` | Initial seeded PowerDNS `X-API-Key` | `changeme-pdns-api-key` |
| `SECRET_KEY_BASE` | Rails secret key (required in production) | Derived in dev/test |
| `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY` | Optional explicit AR encryption primary key | Derived from `SECRET_KEY_BASE` |
| `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY` | Optional explicit AR deterministic key | Derived from `SECRET_KEY_BASE` |
| `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | Optional explicit AR key derivation salt | Derived from `SECRET_KEY_BASE` |

---

## How to Use

### 1. Connect Your PowerDNS Server
1. Navigate to **Settings → PowerDNS Servers** (`/settings/servers`).
2. Click **Edit** on `Primary Authoritative` (or **Add Server** to connect additional instances).
3. Enter:
   - **API Base URL**: e.g. `http://172.16.2.3:8081` (no trailing `/api/v1`)
   - **PowerDNS Server ID**: `localhost` (standard for PowerDNS Authoritative)
   - **X-API-Key**: the `api-key` from your `pdns.conf`
   - **Default Nameservers** & **Default SOA-EDIT-API** (`DEFAULT`, `INCREASE`, `EPOCH`, `OFF`, etc.)
4. Save and click **Test Connection** to verify connectivity.
5. Use the **Active Server** dropdown in the sidebar at any time to switch between multiple managed PowerDNS servers.

### 2. Dashboard (`/`)
- Displays the active server's live status, PowerDNS version, daemon type, uptime, UDP/TCP query counts, and packet cache hits.
- Shows zone counts broken down by **Native**, **Master**, and **Slave**, a quick zone search bar, and the 10 most recent audit log events.

### 3. Managing Zones (`/zones`)
- **Search & Filter**: Filter zones by domain name or kind (`Native`, `Master`, `Slave`).
- **Create Zone**: Enter a domain name (trailing `.` is added automatically), pick a kind, review pre-filled nameservers (or masters for `Slave` zones), and optionally apply a **Record Template** immediately upon creation.
- **Zone Operations**: Trigger **Notify**, **AXFR Retrieve** (for Slave zones), **Rectify** (DNSSEC), or **Delete Zone** (requires typing the exact domain name to confirm).

### 4. Editing DNS Records (`/zones/:id`)
- **Records Tab**:
  - View RRsets grouped by Name + Type with color-coded type badges, relative names (with FQDN tooltips), TTL, Active/Disabled status, and comments.
  - Filter records by type or search string.
  - Click **Add RRset** or **Edit** to open the inline Hotwire Turbo Frame editor.
  - Type `@` for zone apex or relative names like `www` — PowerDNS Admin automatically normalizes FQDNs, appends trailing dots to `CNAME`/`MX`/`NS`/`PTR`/`SRV` targets, wraps `TXT` values in double quotes, and validates IPv4/IPv6/priority/TTL syntax before calling the API.
  - **Automatic PTR Sync**: When adding or updating `A` or `AAAA` records with **Auto-create/update PTR record(s)** checked, PowerDNS Admin automatically adds/updates the matching `PTR` record if the reverse zone exists, or displays a prompt on the zone page asking if you want to create the missing reverse zone and add the PTR record(s).
- **Zone Settings Tab**:
  - Update Zone Kind, Masters/Primaries, `soa_edit_api`, Account tag, and DNSSEC signing toggle, or delete the zone.
- **Apply Template Tab**:
  - Choose a **Record Template** and click **Preview Diff** to inspect every record that will be added or updated before clicking **Apply Template Changes**.

### 5. Record Templates (`/templates`)
- Create reusable sets of DNS records with dynamic nested rows.
- Supports `@` for the zone apex and `{{zone}}` in record content (e.g. `mail.{{zone}}.`), plus optional priority for `MX` and `SRV` records.

### 6. Diagnostics & Cache Flush (`/settings/diagnostics`)
- View live PowerDNS runtime configuration (`/config`) and server statistics (`/statistics`).
- Flush PowerDNS cache for a specific hostname or zone directly from the UI.

### 7. Audit Logs (`/audit_logs`)
- Every zone, RRset, template, server, setting, user, and cache-flush mutation is recorded immutably with timestamp, user, IP address, server, and target.
- Filter by user, action, target domain, or date range, and click **Toggle Diff** on any row to inspect the `before_state` vs `after_state` JSON.

### 8. Users & Roles (`/settings/users`)
Role-based access control is enforced across all controllers:
- **Viewer**: Read-only access to Dashboard, Zones, Record Templates, Audit Logs, and Diagnostics.
- **Operator**: Everything Viewer can do, plus creating/updating/deleting zones, editing RRsets, managing templates, and flushing DNS cache.
- **Admin**: Full access, including managing PowerDNS servers, global App Settings, and Users & Roles.

---

## Container & Kubernetes Deployment (Docker / Podman / OpenShift / Tanzu)

The included [Dockerfile](Dockerfile) is hardened for **Docker**, **rootless Podman**, **Kubernetes**, **Red Hat OpenShift (`restricted-v2` SCC)**, and **VMware Tanzu (TKG / TKGs)**:
- Runs as a **non-root user** (`UID 1000`, `GID 0`) on unprivileged port **3000**.
- Writable directories (`/rails/storage`, `/rails/tmp`, `/rails/log`, `/rails/db`) use `GID 0` group-write permissions (`g=u`) so OpenShift's arbitrary UID assignment works out of the box.
- On container boot, [bin/docker-entrypoint](bin/docker-entrypoint) automatically runs `bin/rails db:prepare` and idempotent `bin/rails db:seed` against the persistent SQLite database mounted at `/rails/storage`.

### Docker / Podman (Quick Run from Docker Hub)

Pull and run the pre-built image directly from Docker Hub with a persistent volume for SQLite:

```bash
# Works with `docker` or `podman`
docker run -d \
  --name powerdns-admin \
  -p 3000:3000 \
  -e SECRET_KEY_BASE="$(openssl rand -hex 64)" \
  -e ADMIN_EMAIL="admin@example.com" \
  -e ADMIN_PASSWORD="your-strong-admin-password" \
  -e PDNS_API_URL="http://172.16.2.3:8081" \
  -e PDNS_SERVER_ID="localhost" \
  -e PDNS_API_KEY="your-pdns-api-key" \
  -v powerdns_admin_storage:/rails/storage \
  docker.io/gavinmclean/powerdns-admin:latest
```

To build the image yourself from source:

```bash
git clone https://github.com/gamclean/powerdns-admin.git
cd powerdns-admin
docker build -t docker.io/gavinmclean/powerdns-admin:latest .
```

### Docker Compose / Podman Compose

```bash
git clone https://github.com/gamclean/powerdns-admin.git
cd powerdns-admin

export SECRET_KEY_BASE=$(openssl rand -hex 64)
export ADMIN_PASSWORD="your-strong-admin-password"
export PDNS_API_URL="http://172.16.2.3:8081"
export PDNS_API_KEY="your-pdns-api-key"

docker compose up -d --build
# or: podman compose up -d --build
```

### Kubernetes / OpenShift / VMware Tanzu (with SQLite PVC)

Production-ready manifests are provided in `deploy/k8s/`:
- `deploy/k8s/pvc.yaml` — `1Gi` `ReadWriteOnce` PersistentVolumeClaim mounted at `/rails/storage`
- `deploy/k8s/secret.yaml` — `SECRET_KEY_BASE` and optional initial PowerDNS API credentials
- `deploy/k8s/deployment.yaml` — `replicas: 1`, `strategy: type: Recreate` (prevents RWO PVC lock contention during rollouts), restricted `securityContext`, and `/up` readiness/liveness probes
- `deploy/k8s/service.yaml` — `ClusterIP` service (`80 -> 3000`)
- `deploy/k8s/ingress.yaml` — Standard Ingress (Kubernetes / Tanzu Contour)
- `deploy/k8s/openshift-route.yaml` — Edge-TLS `Route` for Red Hat OpenShift

1. Update `deploy/k8s/secret.yaml` with a generated `SECRET_KEY_BASE` (`openssl rand -hex 64`) and your `ADMIN_PASSWORD` / `PDNS_API_KEY`.
2. *(Optional)* Set `storageClassName` in `deploy/k8s/pvc.yaml` (e.g. `vsphere-csi` on Tanzu or `gp3-csi` on OpenShift) if your cluster does not have a default StorageClass.
3. Apply the manifests (configured to pull `docker.io/gavinmclean/powerdns-admin:latest`):

```bash
# Kubernetes / VMware Tanzu (TKG / TKGs)
kubectl apply -k deploy/k8s/

# Red Hat OpenShift (uses Route instead of Ingress)
oc apply -f deploy/k8s/pvc.yaml \
         -f deploy/k8s/secret.yaml \
         -f deploy/k8s/deployment.yaml \
         -f deploy/k8s/service.yaml \
         -f deploy/k8s/openshift-route.yaml
```

#### Manifest Examples

**`deploy/k8s/pvc.yaml`**
```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: powerdns-admin-sqlite
  labels:
    app.kubernetes.io/name: powerdns-admin
spec:
  accessModes:
    - ReadWriteOnce
  # storageClassName: vsphere-csi # Tanzu (TKG/TKGs) or gp3-csi (OpenShift)
  resources:
    requests:
      storage: 1Gi
```

**`deploy/k8s/secret.yaml`**
```yaml
apiVersion: v1
kind: Secret
metadata:
  name: powerdns-admin-secrets
  labels:
    app.kubernetes.io/name: powerdns-admin
type: Opaque
stringData:
  SECRET_KEY_BASE: "REPLACE_WITH_64_BYTE_HEX_SECRET"
  ADMIN_EMAIL: "admin@example.com"
  ADMIN_PASSWORD: "REPLACE_WITH_STRONG_ADMIN_PASSWORD"
  PDNS_API_URL: "http://powerdns.default.svc.cluster.local:8081"
  PDNS_SERVER_ID: "localhost"
  PDNS_API_KEY: "REPLACE_WITH_PDNS_API_KEY"
```

**`deploy/k8s/deployment.yaml`**
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: powerdns-admin
  labels:
    app.kubernetes.io/name: powerdns-admin
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app.kubernetes.io/name: powerdns-admin
  template:
    metadata:
      labels:
        app.kubernetes.io/name: powerdns-admin
    spec:
      securityContext:
        runAsNonRoot: true
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: powerdns-admin
          image: docker.io/gavinmclean/powerdns-admin:latest
          ports:
            - name: http
              containerPort: 3000
          envFrom:
            - secretRef:
                name: powerdns-admin-secrets
          env:
            - name: RAILS_ENV
              value: "production"
            - name: PORT
              value: "3000"
            - name: DB_PATH
              value: "/rails/storage/production.sqlite3"
            - name: SEED_ON_BOOT
              value: "true"
            - name: ASSUME_SSL
              value: "true"
            - name: FORCE_SSL
              value: "true"
          volumeMounts:
            - name: sqlite-storage
              mountPath: /rails/storage
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
          readinessProbe:
            httpGet:
              path: /up
              port: http
            initialDelaySeconds: 10
            periodSeconds: 10
          livenessProbe:
            httpGet:
              path: /up
              port: http
            initialDelaySeconds: 20
            periodSeconds: 20
          resources:
            requests:
              cpu: 100m
              memory: 256Mi
            limits:
              cpu: 500m
              memory: 512Mi
      volumes:
        - name: sqlite-storage
          persistentVolumeClaim:
            claimName: powerdns-admin-sqlite
```

**`deploy/k8s/service.yaml`**
```yaml
apiVersion: v1
kind: Service
metadata:
  name: powerdns-admin
  labels:
    app.kubernetes.io/name: powerdns-admin
spec:
  type: ClusterIP
  selector:
    app.kubernetes.io/name: powerdns-admin
  ports:
    - name: http
      port: 80
      targetPort: http
```

**`deploy/k8s/ingress.yaml`** (Kubernetes / Tanzu Contour)
```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: powerdns-admin
  labels:
    app.kubernetes.io/name: powerdns-admin
spec:
  # ingressClassName: contour
  rules:
    - host: pdns-admin.example.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: powerdns-admin
                port:
                  name: http
```

**`deploy/k8s/openshift-route.yaml`** (Red Hat OpenShift)
```yaml
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: powerdns-admin
  labels:
    app.kubernetes.io/name: powerdns-admin
spec:
  to:
    kind: Service
    name: powerdns-admin
  port:
    targetPort: http
  tls:
    termination: edge
    insecureEdgeTerminationPolicy: Redirect
```

> **SQLite + PVC Notes:**
> - Keep `replicas: 1` and `strategy.type: Recreate` because SQLite with WAL mode requires single-writer local block storage (`ReadWriteOnce`).
> - On standard Kubernetes / Tanzu with non-OpenShift storage providers where root-owned PVCs need group permissions, you may optionally add `fsGroup: 0` under `spec.template.spec.securityContext` (leave it unset on OpenShift so the `restricted-v2` SCC assigns the namespace's `fsGroup` automatically).
> - Always keep `SECRET_KEY_BASE` persistent in your Secret — it is used to derive the encryption key for stored `PdnsServer` API keys (unless you provide explicit `ACTIVE_RECORD_ENCRYPTION_*` env vars).

---

## Development & Testing

Run the full Minitest + WebMock test suite:

```bash
bin/rails test
```

Run Tailwind CSS in watch mode alongside the Rails server during development:

```bash
bin/rails tailwindcss:watch
```
