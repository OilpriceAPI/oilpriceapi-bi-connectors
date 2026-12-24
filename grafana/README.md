# OilPriceAPI Grafana Dashboards & Provisioning

Ready-to-import **Grafana** dashboards and datasource provisioning templates powered by the official **Grafana Infinity** datasource plugin (`yesoreyeram-infinity-datasource`).

## Included Dashboards

1. **[`dashboards/energy-benchmarks-live.json`](dashboards/energy-benchmarks-live.json)** (`uid: oilpriceapi-energy-benchmarks-live`)
   - Live stat panels for **WTI Crude** (`WTI_USD`), **Brent Crude** (`BRENT_CRUDE_USD`), **Henry Hub Natural Gas** (`NATURAL_GAS_USD`), **US Retail Diesel** (`DIESEL_RETAIL_USD`), and **Singapore VLSFO Bunker** (`VLSFO_USD`)
   - Live **Brent–WTI Spread** computed in Infinity UQL from a single multi-code API call
   - **7-Day Hourly Benchmark Trend** (WTI vs Brent)
   - **Data Freshness Age (Minutes)** gauge calculated from upstream `observed_at` timestamps
   - **Ed25519 Active Signing Keys** table queried directly from `https://api.oilpriceapi.com/.well-known/jwks.json`

2. **[`dashboards/fleet-fuel-surcharge-monitor.json`](dashboards/fleet-fuel-surcharge-monitor.json)** (`uid: oilpriceapi-fleet-fsc-monitor`)
   - **US National DOE Diesel** + **Active Fleet FSC (`$/mile`)** with configurable `$base_price`, `$fleet_mpg`, and `$fsc_alert_threshold` template variables
   - **1-Year Weekly US & PADD Diesel Trends** (EIA) with escalation threshold overlay
   - **PADD 1–5 + California Comparison** bar gauge & **California vs Gulf Coast Spread**
   - Full **PADD Fuel Surcharge Schedule Table** (`$/mile` and 500-mile load surcharge) + Grafana Unified Alerting runbook

---

## Setup in 3 Steps

### Step 1: Install the Grafana Infinity Plugin

```bash
grafana cli plugins install yesoreyeram-infinity-datasource
```

Or in Docker:

```bash
docker run -d -p 3000:3000 \
  -e GF_INSTALL_PLUGINS=yesoreyeram-infinity-datasource \
  -e OILPRICEAPI_API_KEY=your_api_key_here \
  -v $(pwd)/grafana/provisioning/datasources:/etc/grafana/provisioning/datasources \
  grafana/grafana:latest
```

### Step 2: Provision the OilPriceAPI Datasource

Mount or copy [`provisioning/datasources/oilpriceapi.yaml`](provisioning/datasources/oilpriceapi.yaml) into `/etc/grafana/provisioning/datasources/` and set the `OILPRICEAPI_API_KEY` environment variable.

The template automatically configures:
- `Authorization: Token ${OILPRICEAPI_API_KEY}` in `secureJsonData`
- `allowedHosts: ["https://api.oilpriceapi.com"]`
- Built-in health check against `https://api.oilpriceapi.com/v1/status`

### Step 3: 1-Click Import Dashboards

1. In Grafana, open **Dashboards** → **New** → **Import**.
2. Upload `dashboards/energy-benchmarks-live.json` or `dashboards/fleet-fuel-surcharge-monitor.json`.
3. Select the **OilPriceAPI** Infinity datasource when prompted and click **Import**.
