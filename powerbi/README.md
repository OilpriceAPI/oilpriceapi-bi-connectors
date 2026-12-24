# OilPriceAPI Power BI Custom Connector

Official Power Query M custom connector (`OilPriceAPI.pq`) for **Microsoft Power BI Desktop** and **Power BI On-Premises Data Gateway**.

## Exported Functions & Typed Tables

| Function | Parameters | Output Columns |
| :--- | :--- | :--- |
| `OilPriceAPI.LatestPrices` | `codes` (optional CSV, default `WTI_USD,BRENT_CRUDE_USD,NATURAL_GAS_USD,DIESEL_RETAIL_USD,VLSFO_USD`) | `code`, `price`, `currency`, `unit`, `created_at`, `observed_at`, `source`, `signature_key_id`, `content_sha256`, `verify_url` |
| `OilPriceAPI.HistoricalPrices` | `code`, `by_period` (`past_day`, `past_week`, `past_month`, `past_year`, or `YYYY-MM-DD..YYYY-MM-DD`), `as_of` (optional ISO-8601 UTC vintage) | `code`, `price`, `currency`, `unit`, `created_at`, `observed_at`, `as_of_requested`, `source`, `signature_key_id`, `content_sha256`, `verify_url` |
| `OilPriceAPI.DieselPrices` | `state_or_padd` (`null`/`US`/`ALL`, `PADD1`–`PADD5`, or 2-letter US state code like `TX`, `CA`) | `region`, `code`, `granularity`, `price`, `currency`, `unit`, `updated_at`, `observed_at`, `source`, `stale`, `signature_key_id`, `content_sha256`, `verify_url` |
| `OilPriceAPI.CalculateFuelSurcharge` | `dieselPrice`, `basePrice` (default `1.25`), `mpg` (default `6.0`), `miles` (default `1.0`) | Record: `diesel_price`, `base_price`, `mpg`, `miles`, `delta_per_gallon`, `fsc_per_mile`, `total_surcharge` |
| `OilPriceAPI.BunkerFuels` | `ports` (optional CSV, e.g. `SIN,RTM,FUJ`), `grade` (optional, e.g. `VLSFO`) | `port_code`, `port_name`, `locode`, `grade`, `grade_name`, `price`, `currency`, `unit`, `change_24h`, `change_pct_24h`, `age_hours`, `last_updated`, `source`, `signature_key_id`, `content_sha256`, `verify_url` |
| `OilPriceAPI.FuturesCurve` | `code` (`WTI`, `BRENT`, `GASOIL`, `NATURAL_GAS`, `TTF`, `JKM`, `EUA`, `UKA`), `analysis_date` (optional `YYYY-MM-DD`) | `commodity`, `analysis_date`, `curve_type`, `contract_month`, `contract_code`, `settlement_price`, `settlement_basis`, `trading_date`, `months_to_expiry`, `expiry_date`, `signature_key_id`, `content_sha256`, `verify_url` |

---

## Authentication & HTTP 402 Upgrade Handling

- Authentication uses Power BI's native **API Key** credential store and sends `Authorization: Token <your_api_key>` over HTTPS.
- When an account reaches its plan quota or requests a gated endpoint (`HTTP 402 Payment Required`), the connector raises a structured `OilPriceAPI.PaymentRequired` error surfacing `checkout_url` and `credit_pack_checkout_url` directly inside the Power BI error banner so analysts can upgrade or top up credits without leaving their workflow.

---

## Step-by-Step Setup: Power BI Desktop

### 1. Package the `.mez` Extension (or use the Power Query SDK)

A Power BI custom connector `.mez` file is a standard ZIP archive containing `OilPriceAPI.pq` (and optional icon PNGs):

```bash
cd powerbi
zip -j OilPriceAPI.mez OilPriceAPI.pq
```

Or open `powerbi/` in **Visual Studio Code** with the official **Power Query SDK** extension and run **Build**.

### 2. Install into Power BI Desktop

1. Copy `OilPriceAPI.mez` to:
   ```text
   %USERPROFILE%\Documents\Power BI Desktop\Custom Connectors\OilPriceAPI.mez
   ```
2. Open **Power BI Desktop** → **File** → **Options and settings** → **Options** → **Security**.
3. Under **Data Extensions**, select **(Not Recommended) Allow any extension to load without validation or warning** (required for unsigned local `.mez` connectors) and restart Power BI Desktop.
4. Click **Get Data** → search **OilPriceAPI** → click **Connect**.
5. Paste your OilPriceAPI key when prompted for **OilPriceAPI Key** and click **Connect**.

---

## Step-by-Step Setup: On-Premises Data Gateway (Scheduled Refresh)

To schedule automatic dataset refreshes in the Power BI Service:

1. Install the **Standard** (not Personal) **On-Premises Data Gateway** on your Windows server/VM.
2. Place `OilPriceAPI.mez` into your gateway custom connector folder, e.g.:
   ```text
   C:\Program Files\On-premises data gateway\CustomConnectors\OilPriceAPI.mez
   ```
3. Open the **On-Premises Data Gateway** app → **Connectors** tab → set the **Load custom data connectors from folder** path to the directory above.
4. Confirm `OilPriceAPI` appears in the discovered custom connectors list and restart the gateway service.
5. In **Power BI Service** → **Manage connections and gateways** → **Connections** → **New**, select **OilPriceAPI**, enter your API key (`Authorization: Token <key>`), and map your semantic model to the gateway connection.

---

## Example: Freight Fuel Surcharge Calculation in Power Query

```powerquery
let
    Diesel = OilPriceAPI.DieselPrices("PADD3"),
    GulfDiesel = Diesel{0}[price],
    ShipmentsWithFSC = Table.AddColumn(
        ShipmentsTable,
        "FuelSurcharge",
        each OilPriceAPI.CalculateFuelSurcharge(GulfDiesel, 1.25, 6.0, [LoadedMiles])[total_surcharge],
        Currency.Type
    )
in
    ShipmentsWithFSC
```

---

## Ed25519 Cryptographic Verification

Every price table includes `signature_key_id`, `content_sha256`, and `verify_url` (`https://api.oilpriceapi.com/v1/verify`). Public Ed25519 keys are published at `https://api.oilpriceapi.com/.well-known/jwks.json`.
