# OilPriceAPI BI & Data Warehouse Connector Suite

Official **OilPriceAPI** connectors, provisioning templates, dashboards, and SQL macros for **Power BI**, **Grafana**, and **DuckDB** — engineered for enterprise energy analysts, freight/logistics finance teams, and quantitative desks.

Every connector preserves **source timestamps**, supports **point-in-time `as_of` vintage backtesting**, surfaces actionable **HTTP 402 upgrade & credit-pack checkout links**, and attaches **Ed25519 cryptographic attestation metadata** (`signature_key_id`, `content_sha256`, `verify_url`, and `/.well-known/jwks.json`).

---

## Connector Inventory

| Tool | Directory | What's Included | Primary Use Case |
| :--- | :--- | :--- | :--- |
| **Power BI** | [`powerbi/`](powerbi/) | Custom Power Query M Connector (`OilPriceAPI.pq`), sample queries (`OilPriceAPI.query.pq`), Desktop & On-Premises Gateway setup guide | Typed tables (`LatestPrices`, `HistoricalPrices` with `as_of`, `DieselPrices` + FSC helper, `BunkerFuels`, `FuturesCurve`) with `Authorization: Token` auth and 402 error surfacing |
| **Grafana** | [`grafana/`](grafana/) | Infinity datasource provisioning YAML + 2 ready-to-import dashboards (`energy-benchmarks-live.json`, `fleet-fuel-surcharge-monitor.json`) | 1-click live benchmark monitoring (WTI, Brent, Henry Hub, US Diesel, VLSFO, Brent–WTI spread, freshness age) and PADD diesel / Fleet Fuel Surcharge alerting |
| **DuckDB SQL** | [`duckdb/`](duckdb/) | Pure SQL macro pack (`oilpriceapi.sql`) using `httpfs` + `json` + sample freight dataset (`examples/sample_shipments.csv`) | Query OilPriceAPI REST endpoints and `/.well-known/jwks.json` inside SQL, join live DOE diesel prices against Parquet/CSV invoices, and export auditable FSC reports |

---

## Cryptographic Auditability & Freshness Guarantees

OilPriceAPI signs authenticated price responses with Ed25519 keys published at:

- **Public JWKS:** `https://api.oilpriceapi.com/.well-known/jwks.json`
- **Stateless Verification API (no API key required):** `POST https://api.oilpriceapi.com/v1/verify`

Every connector in this suite surfaces or links the attestation primitives (`X-OilPriceAPI-Key-Id`, `X-OilPriceAPI-Content-SHA256`, `X-OilPriceAPI-Signature`, `X-OilPriceAPI-Signature-Timestamp`, and `verify_url`) alongside upstream `observed_at` / `created_at` timestamps so downstream finance, trading, and freight audit tables are independently verifiable.

---

## Quick Start

1. **Get an API key:** Create a free key at [oilpriceapi.com/signup](https://www.oilpriceapi.com/signup).
2. **Choose your BI / analytics stack:**
   - **Power BI:** See [`powerbi/README.md`](powerbi/README.md)
   - **Grafana:** See [`grafana/README.md`](grafana/README.md)
   - **DuckDB SQL:** See [`duckdb/README.md`](duckdb/README.md)
3. **Run local validation:**
   ```bash
   python3 tests/validate_connectors.py
   ```

---

## Validation & CI

Every push and pull request runs [`tests/validate_connectors.py`](tests/validate_connectors.py) via GitHub Actions (`.github/workflows/ci.yml`), validating:

- Grafana dashboard JSON schemas, grid bounds, Infinity datasource bindings, and provisioning YAML
- Power Query M delimiter balance, exported functions, typed verification columns, `Authorization: Token` header, and HTTP 402 surfacing
- DuckDB SQL macro syntax, `httpfs`/`json` extension loading, `/.well-known/jwks.json` verification, and live DuckDB execution against `sample_shipments.csv`
- Repository hygiene (zero hardcoded secrets or API tokens)

---

## License

MIT License — Copyright (c) 2026 Metiri Labs LLC. See [`LICENSE`](LICENSE).
