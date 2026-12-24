# OilPriceAPI DuckDB SQL Macros & Parquet Analytics Pack

Query live **OilPriceAPI** energy prices, point-in-time `as_of` historical vintages, futures curves, and Ed25519 JWKS verification keys directly inside **DuckDB SQL** using `httpfs` and `json` — zero ETL pipeline required.

## Quick Start

### 1. Keyless Smoke Test (No API Key Needed)

Inspect OilPriceAPI's live Ed25519 public signing keys (`/.well-known/jwks.json`) and sample quotes directly in DuckDB:

```bash
duckdb -init duckdb/oilpriceapi.sql -c "SELECT * FROM opa_jwks(); SELECT * FROM opa_sample_prices();"
```

### 2. Authenticated Queries & Parquet Freight FSC Audit

Export your OilPriceAPI key and launch DuckDB:

```bash
export OILPRICEAPI_API_KEY="your_api_key_here"
duckdb -init duckdb/oilpriceapi.sql
```

Run any macro directly in SQL:

```sql
-- 1. Live benchmark basket
SELECT * FROM opa_latest_prices('WTI_USD,BRENT_CRUDE_USD,NATURAL_GAS_USD,DIESEL_RETAIL_USD,VLSFO_USD');

-- 2. Lookahead-free point-in-time vintage backtest
SELECT * FROM opa_historical_prices('WTI_USD', 'past_month', '2026-11-01T00:00:00Z');

-- 3. Forward futures term structure (ICE Brent)
SELECT * FROM opa_futures_curve('ice-brent');

-- 4. Join live DOE/EIA PADD diesel prices against local shipment invoices & audit FSC variance
SELECT
    shipment_id,
    carrier_name,
    padd_region,
    loaded_miles,
    diesel_price_usd_gal,
    expected_fsc_usd,
    invoiced_fsc_usd,
    fsc_variance_usd,
    audit_status,
    jwks_signature_key_id
FROM opa_audit_shipment_fsc_csv('duckdb/examples/sample_shipments.csv', 1.25, 6.0)
ORDER BY ABS(fsc_variance_usd) DESC;

-- 5. Audit a local Parquet file and export an auditable Parquet report
COPY (
    SELECT * FROM opa_audit_shipment_fsc('shipments_2026.parquet', 1.25, 6.0)
) TO 'audited_freight_fsc.parquet' (FORMAT PARQUET);
```

---

## Macro Reference

| Macro | Type | Description |
| :--- | :--- | :--- |
| `opa_jwks()` | Table | Queries `https://api.oilpriceapi.com/.well-known/jwks.json` for active Ed25519 signing keys |
| `opa_sample_prices()` | Table | Queries keyless `https://api.oilpriceapi.com/sample` smoke-test quotes |
| `opa_latest_prices(codes)` | Table | Multi-code live basket query (`by_code=...`) with `observed_at` & verification URLs |
| `opa_latest_price(code)` | Table | Single-code live quote query |
| `opa_historical_prices(code, by_period, as_of_ts)` | Table | Named historical period (`past_day`, `past_week`, `past_month`, `past_year`) with `as_of` vintage backtesting |
| `opa_diesel_padd_prices()` | Table | Live US National + PADD 1–5 + California EIA diesel prices mapped to joinable `padd_region` keys |
| `opa_bunker_fuels()` | Table | Global marine bunker fuel prices across ports with `age_hours` freshness metadata |
| `opa_futures_curve(slug)` | Table | Forward settlement curve (`ice-wti`, `ice-brent`, `ice-gasoil`, `natural-gas`, `ttf-gas`, `lng-jkm`, `eua-carbon`, `uk-carbon`) |
| `opa_calc_fsc_per_mile(diesel_price, base_price, mpg)` | Scalar | Pure SQL DOE fuel surcharge per mile: `ROUND(GREATEST(0.0, (diesel - base) / mpg), 4)` |
| `opa_calc_fsc_total(diesel_price, base_price, mpg, loaded_miles)` | Scalar | Pure SQL total shipment fuel surcharge in USD |
| `opa_audit_shipment_fsc(parquet_path, base_price, mpg)` | Table | Joins live PADD diesel prices + active Ed25519 `signature_key_id` against local Parquet shipments to detect FSC overbilling |
| `opa_audit_shipment_fsc_csv(csv_path, base_price, mpg)` | Table | CSV equivalent of `opa_audit_shipment_fsc` |
