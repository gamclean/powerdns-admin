# PowerDNS Admin (Ruby on Rails + SQLite)

A clean, self-hosted web interface for managing **PowerDNS Authoritative Server** instances exclusively through the PowerDNS HTTP/JSON API (`/api/v1/servers/{server_id}/...`), backed by SQLite (WAL mode), Hotwire (Turbo + Stimulus), and Tailwind CSS.

## Key Features

- **API-First PowerDNS Integration**: Communicates exclusively via `X-API-Key` over the PowerDNS Authoritative HTTP API (zones, RRsets, NOTIFY, AXFR retrieve, DNSSEC rectify, runtime config, statistics, cache flush).
- **Encrypted Credentials**: `PdnsServer#api_key` is encrypted at rest via Rails Active Record Encryption and filtered from all logs.
- **Record Normalization & Validation**: Automatic trailing-dot normalization (`CNAME`, `MX`, `NS`, `PTR`, `SRV`), relative-to-FQDN (`@`, `www`), TXT double-quoting, and IPv4/IPv6/FQDN/priority/TTL validation before PATCHing PowerDNS.
- **Hotwire RRset Editor**: Inline Turbo Frame editing for creating, updating, disabling, and deleting RRsets.
- **Record Templates with Diff Preview**: Reusable DNS templates supporting `@` and `{{zone}}` placeholders with a before/after diff preview before applying.
- **Immutable Audit Logs**: Every zone, RRset, template, server, setting, and user mutation writes an immutable `AuditLog` entry with `before_state` and `after_state` JSON diffs.
- **Role-Based Access Control**:
  - `viewer`: Read-only access to dashboard, zones, templates, audit logs, and diagnostics.
  - `operator`: Manage zones, RRsets, templates, and cache flushes.
  - `admin`: Full access including PowerDNS server connections, global app settings, and user management.

## Quick Start

```bash
bundle install
bin/rails db:prepare db:seed
bin/rails tailwindcss:build
bin/rails server
```

Default seeded administrator account:
- **Email**: `admin@example.com`
- **Password**: `changeme123`

## Running Tests

```bash
bin/rails test
```
