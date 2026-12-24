-- =============================================================================
-- OilPriceAPI DuckDB SQL Macros & Parquet Analytics Pack
-- Copyright (c) 2026 Metiri Labs LLC — MIT License
--
-- Query live OilPriceAPI REST endpoints and Ed25519 JWKS directly inside DuckDB
-- SQL, backtest historical series with point-in-time `as_of`, and audit freight
-- fuel surcharges by joining live DOE/EIA PADD diesel prices against local
-- Parquet or CSV shipment/invoice tables.
--
-- Usage:
--   export OILPRICEAPI_API_KEY="your_api_key_here"
--   duckdb -init duckdb/oilpriceapi.sql
-- =============================================================================

INSTALL httpfs;
LOAD httpfs;
INSTALL json;
LOAD json;

-- Attach OilPriceAPI authentication headers for all requests to api.oilpriceapi.com.
-- Reads OILPRICEAPI_API_KEY from the process environment (no secrets in SQL files).
CREATE OR REPLACE SECRET oilpriceapi_http (
    TYPE HTTP,
    SCOPE 'https://api.oilpriceapi.com',
    EXTRA_HTTP_HEADERS MAP {
        'Authorization': 'Token ' || COALESCE(getenv('OILPRICEAPI_API_KEY'), ''),
        'Accept': 'application/json',
        'X-Client-Type': 'duckdb-sql',
        'X-SDK-Name': 'oilpriceapi-bi-connectors'
    }
);

-- =============================================================================
-- 1. Ed25519 Cryptographic Verification Keys (Keyless — Public JWKS)
-- =============================================================================

CREATE OR REPLACE MACRO opa_jwks(base_url := 'https://api.oilpriceapi.com') AS TABLE
SELECT
    k.kid AS signature_key_id,
    k.kty AS key_type,
    k.crv AS curve,
    k.alg AS algorithm,
    k.use AS key_use,
    k.x AS public_key_x,
    base_url || '/.well-known/jwks.json' AS jwks_url,
    base_url || '/v1/verify' AS verify_url
FROM (
    SELECT unnest(keys) AS k
    FROM read_json_auto(base_url || '/.well-known/jwks.json')
);

-- =============================================================================
-- 2. Keyless Sample Smoke Test Endpoint (/sample)
-- =============================================================================

CREATE OR REPLACE MACRO opa_sample_prices(base_url := 'https://api.oilpriceapi.com') AS TABLE
SELECT
    p.code AS code,
    p.name AS name,
    CAST(p.price AS DOUBLE) AS price,
    p.currency AS currency,
    p.source AS source,
    CAST(p.updated_at AS TIMESTAMPTZ) AS updated_at,
    base_url || '/v1/verify' AS verify_url
FROM (
    SELECT unnest(data.prices) AS p
    FROM read_json_auto(base_url || '/sample')
);

-- =============================================================================
-- 3. Latest Commodity Prices (Multi-Code Basket & Single-Code)
-- =============================================================================

-- Multi-code basket: pass 2+ comma-separated codes, e.g.:
--   SELECT * FROM opa_latest_prices('WTI_USD,BRENT_CRUDE_USD,NATURAL_GAS_USD,DIESEL_RETAIL_USD,VLSFO_USD');
CREATE OR REPLACE MACRO opa_latest_prices(codes) AS TABLE
SELECT
    p.code AS code,
    CAST(p.price AS DOUBLE) AS price,
    p.currency AS currency,
    CAST(p.created_at AS TIMESTAMPTZ) AS created_at,
    CAST(COALESCE(p.observed_at, p.created_at) AS TIMESTAMPTZ) AS observed_at,
    p.source AS source,
    COALESCE(CAST(p.stale AS BOOLEAN), FALSE) AS stale,
    'https://api.oilpriceapi.com/.well-known/jwks.json' AS jwks_url,
    'https://api.oilpriceapi.com/v1/verify' AS verify_url
FROM (
    SELECT unnest(data.prices) AS p
    FROM read_json_auto('https://api.oilpriceapi.com/v1/prices/latest?by_code=' || codes)
);

-- Single-code lookup:
--   SELECT * FROM opa_latest_price('WTI_USD');
CREATE OR REPLACE MACRO opa_latest_price(code) AS TABLE
SELECT
    data.code AS code,
    CAST(data.price AS DOUBLE) AS price,
    data.currency AS currency,
    CAST(data.created_at AS TIMESTAMPTZ) AS created_at,
    CAST(COALESCE(data.observed_at, data.created_at) AS TIMESTAMPTZ) AS observed_at,
    data.source AS source,
    'https://api.oilpriceapi.com/.well-known/jwks.json' AS jwks_url,
    'https://api.oilpriceapi.com/v1/verify' AS verify_url
FROM read_json_auto('https://api.oilpriceapi.com/v1/prices/latest?by_code=' || code);

-- =============================================================================
-- 4. Historical Prices with Point-in-Time `as_of` Vintage Backtesting
-- =============================================================================

-- Query named period ('past_day', 'past_week', 'past_month', 'past_year')
-- with optional ISO-8601 UTC `as_of_ts` (pass '' or NULL for current vintage):
--   SELECT * FROM opa_historical_prices('WTI_USD', 'past_month', '2026-11-01T00:00:00Z');
CREATE OR REPLACE MACRO opa_historical_prices(code, by_period, as_of_ts) AS TABLE
SELECT
    p.code AS code,
    CAST(p.price AS DOUBLE) AS price,
    p.currency AS currency,
    CAST(p.created_at AS TIMESTAMPTZ) AS created_at,
    CAST(COALESCE(p.observed_at, p.created_at) AS TIMESTAMPTZ) AS observed_at,
    as_of_ts AS as_of_requested,
    p.source AS source,
    'https://api.oilpriceapi.com/v1/verify' AS verify_url
FROM (
    SELECT unnest(data.prices) AS p
    FROM read_json_auto(
        'https://api.oilpriceapi.com/v1/prices/' || by_period ||
        '?by_code=' || code ||
        CASE
            WHEN as_of_ts IS NOT NULL AND length(trim(as_of_ts)) > 0
            THEN '&as_of=' || trim(as_of_ts)
            ELSE ''
        END
    )
);

-- =============================================================================
-- 5. DOE/EIA US National & PADD 1-5 Diesel Prices
-- =============================================================================

CREATE OR REPLACE MACRO opa_diesel_padd_prices(base_url := 'https://api.oilpriceapi.com') AS TABLE
SELECT
    CASE p.code
        WHEN 'DIESEL_RETAIL_USD' THEN 'US'
        WHEN 'DIESEL_RETAIL_EAST_COAST_USD' THEN 'PADD1'
        WHEN 'DIESEL_RETAIL_MIDWEST_USD' THEN 'PADD2'
        WHEN 'DIESEL_RETAIL_GULF_COAST_USD' THEN 'PADD3'
        WHEN 'DIESEL_RETAIL_ROCKY_MOUNTAIN_USD' THEN 'PADD4'
        WHEN 'DIESEL_RETAIL_WEST_COAST_USD' THEN 'PADD5'
        WHEN 'DIESEL_RETAIL_CALIFORNIA_USD' THEN 'CA'
        ELSE p.code
    END AS padd_region,
    p.code AS diesel_code,
    CAST(p.price AS DOUBLE) AS diesel_price_usd_gal,
    p.currency AS currency,
    CAST(COALESCE(p.observed_at, p.created_at) AS TIMESTAMPTZ) AS diesel_observed_at,
    p.source AS diesel_source,
    COALESCE(CAST(p.stale AS BOOLEAN), FALSE) AS diesel_stale,
    base_url || '/v1/verify' AS verify_url
FROM (
    SELECT unnest(data.prices) AS p
    FROM read_json_auto(
        base_url || '/v1/prices/latest?by_code=' ||
        'DIESEL_RETAIL_USD,DIESEL_RETAIL_EAST_COAST_USD,DIESEL_RETAIL_MIDWEST_USD,' ||
        'DIESEL_RETAIL_GULF_COAST_USD,DIESEL_RETAIL_ROCKY_MOUNTAIN_USD,' ||
        'DIESEL_RETAIL_WEST_COAST_USD,DIESEL_RETAIL_CALIFORNIA_USD'
    )
);

-- =============================================================================
-- 6. Marine Bunker Fuels & Futures Curves
-- =============================================================================

CREATE OR REPLACE MACRO opa_bunker_fuels(base_url := 'https://api.oilpriceapi.com') AS TABLE
SELECT
    port_entry.port.code AS port_code,
    port_entry.port.name AS port_name,
    port_entry.port.locode AS locode,
    p.grade AS grade,
    p.grade_name AS grade_name,
    CAST(p.price AS DOUBLE) AS price,
    p.currency AS currency,
    p.unit AS unit,
    CAST(p.age_hours AS DOUBLE) AS age_hours,
    CAST(p.last_updated AS TIMESTAMPTZ) AS last_updated,
    p.source AS source,
    base_url || '/v1/verify' AS verify_url
FROM (
    SELECT
        port_entry,
        unnest(port_entry.prices) AS p
    FROM (
        SELECT unnest(data.ports) AS port_entry
        FROM read_json_auto(base_url || '/v1/bunker-fuels/all')
    )
);

CREATE OR REPLACE MACRO opa_futures_curve(slug) AS TABLE
SELECT
    slug AS commodity_slug,
    analysis_date AS analysis_date,
    curve_type AS curve_type,
    c.contract_month AS contract_month,
    c.contract_code AS contract_code,
    CAST(c.settlement_price AS DOUBLE) AS settlement_price,
    c.settlement_basis AS settlement_basis,
    c.trading_date AS trading_date,
    CAST(c.months_to_expiry AS INTEGER) AS months_to_expiry,
    c.expiry_date AS expiry_date,
    'https://api.oilpriceapi.com/v1/verify' AS verify_url
FROM (
    SELECT
        analysis_date,
        curve_type,
        unnest(contracts) AS c
    FROM read_json_auto('https://api.oilpriceapi.com/v1/futures/' || slug || '/curve')
);

-- =============================================================================
-- 7. Pure SQL Auditable Freight Fuel Surcharge (FSC) Macros
-- =============================================================================

-- Standard DOE-indexed Fuel Surcharge per mile: max(0, (diesel - base) / mpg)
CREATE OR REPLACE MACRO opa_calc_fsc_per_mile(diesel_price, base_price, mpg) AS (
    CASE
        WHEN diesel_price IS NULL OR mpg IS NULL OR CAST(mpg AS DOUBLE) <= 0 THEN NULL
        ELSE ROUND(
            GREATEST(0.0, (CAST(diesel_price AS DOUBLE) - CAST(base_price AS DOUBLE)) / CAST(mpg AS DOUBLE)),
            4
        )
    END
);

-- Total shipment Fuel Surcharge in USD: round(fsc_per_mile * loaded_miles, 2)
CREATE OR REPLACE MACRO opa_calc_fsc_total(diesel_price, base_price, mpg, loaded_miles) AS (
    ROUND(
        opa_calc_fsc_per_mile(diesel_price, base_price, mpg) * GREATEST(0.0, CAST(loaded_miles AS DOUBLE)),
        2
    )
);

-- Audit local Parquet freight shipments/invoices against live DOE/EIA PADD diesel
-- prices and attach active Ed25519 JWKS verification key metadata:
--   SELECT * FROM opa_audit_shipment_fsc('shipments.parquet', 1.25, 6.0);
CREATE OR REPLACE MACRO opa_audit_shipment_fsc(shipments_parquet_path, base_price, mpg) AS TABLE
WITH live_diesel AS (
    SELECT * FROM opa_diesel_padd_prices()
),
active_key AS (
    SELECT signature_key_id, jwks_url, verify_url
    FROM opa_jwks()
    LIMIT 1
)
SELECT
    s.shipment_id,
    s.carrier_name,
    s.invoice_date,
    s.origin_state,
    s.dest_state,
    s.padd_region,
    CAST(s.loaded_miles AS DOUBLE) AS loaded_miles,
    d.diesel_code,
    d.diesel_price_usd_gal,
    d.diesel_observed_at,
    d.diesel_source,
    opa_calc_fsc_per_mile(d.diesel_price_usd_gal, base_price, mpg) AS expected_fsc_per_mile,
    opa_calc_fsc_total(d.diesel_price_usd_gal, base_price, mpg, s.loaded_miles) AS expected_fsc_usd,
    CAST(s.invoiced_fsc_usd AS DOUBLE) AS invoiced_fsc_usd,
    ROUND(
        CAST(s.invoiced_fsc_usd AS DOUBLE) - opa_calc_fsc_total(d.diesel_price_usd_gal, base_price, mpg, s.loaded_miles),
        2
    ) AS fsc_variance_usd,
    CASE
        WHEN ABS(CAST(s.invoiced_fsc_usd AS DOUBLE) - opa_calc_fsc_total(d.diesel_price_usd_gal, base_price, mpg, s.loaded_miles)) <= 2.50
            THEN 'PASS'
        WHEN CAST(s.invoiced_fsc_usd AS DOUBLE) > opa_calc_fsc_total(d.diesel_price_usd_gal, base_price, mpg, s.loaded_miles)
            THEN 'OVERBILLED'
        ELSE 'UNDERBILLED'
    END AS audit_status,
    k.signature_key_id AS jwks_signature_key_id,
    k.jwks_url,
    k.verify_url
FROM read_parquet(shipments_parquet_path) AS s
LEFT JOIN live_diesel AS d
    ON UPPER(TRIM(s.padd_region)) = d.padd_region
CROSS JOIN active_key AS k;

-- CSV variant for quick local testing against duckdb/examples/sample_shipments.csv:
--   SELECT * FROM opa_audit_shipment_fsc_csv('duckdb/examples/sample_shipments.csv', 1.25, 6.0);
CREATE OR REPLACE MACRO opa_audit_shipment_fsc_csv(shipments_csv_path, base_price, mpg) AS TABLE
WITH live_diesel AS (
    SELECT * FROM opa_diesel_padd_prices()
),
active_key AS (
    SELECT signature_key_id, jwks_url, verify_url
    FROM opa_jwks()
    LIMIT 1
)
SELECT
    s.shipment_id,
    s.carrier_name,
    s.invoice_date,
    s.origin_state,
    s.dest_state,
    s.padd_region,
    CAST(s.loaded_miles AS DOUBLE) AS loaded_miles,
    d.diesel_code,
    d.diesel_price_usd_gal,
    d.diesel_observed_at,
    d.diesel_source,
    opa_calc_fsc_per_mile(d.diesel_price_usd_gal, base_price, mpg) AS expected_fsc_per_mile,
    opa_calc_fsc_total(d.diesel_price_usd_gal, base_price, mpg, s.loaded_miles) AS expected_fsc_usd,
    CAST(s.invoiced_fsc_usd AS DOUBLE) AS invoiced_fsc_usd,
    ROUND(
        CAST(s.invoiced_fsc_usd AS DOUBLE) - opa_calc_fsc_total(d.diesel_price_usd_gal, base_price, mpg, s.loaded_miles),
        2
    ) AS fsc_variance_usd,
    CASE
        WHEN ABS(CAST(s.invoiced_fsc_usd AS DOUBLE) - opa_calc_fsc_total(d.diesel_price_usd_gal, base_price, mpg, s.loaded_miles)) <= 2.50
            THEN 'PASS'
        WHEN CAST(s.invoiced_fsc_usd AS DOUBLE) > opa_calc_fsc_total(d.diesel_price_usd_gal, base_price, mpg, s.loaded_miles)
            THEN 'OVERBILLED'
        ELSE 'UNDERBILLED'
    END AS audit_status,
    k.signature_key_id AS jwks_signature_key_id,
    k.jwks_url,
    k.verify_url
FROM read_csv_auto(shipments_csv_path) AS s
LEFT JOIN live_diesel AS d
    ON UPPER(TRIM(s.padd_region)) = d.padd_region
CROSS JOIN active_key AS k;

-- Example Parquet export workflow:
-- COPY (
--     SELECT * FROM opa_audit_shipment_fsc_csv('duckdb/examples/sample_shipments.csv', 1.25, 6.0)
-- ) TO 'audited_freight_fsc.parquet' (FORMAT PARQUET);
