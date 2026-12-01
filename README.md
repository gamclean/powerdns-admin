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

### 1. Clone and Install Dependencies

```bash
git clone <your-repo-url> powerdns-admin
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

## Development & Testing

Run the full Minitest + WebMock test suite:

```bash
bin/rails test
```

Run Tailwind CSS in watch mode alongside the Rails server during development:

```bash
bin/rails tailwindcss:watch
```
