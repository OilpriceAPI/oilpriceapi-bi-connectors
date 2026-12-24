// Sample Power Query M test harness for OilPriceAPI.pq
// Run inside the Power Query SDK (Visual Studio Code) or Power BI Desktop Advanced Editor.
let
    // 1. Live benchmark basket with Ed25519 verification metadata columns
    LatestBenchmarks = OilPriceAPI.LatestPrices("WTI_USD,BRENT_CRUDE_USD,NATURAL_GAS_USD,DIESEL_RETAIL_USD,VLSFO_USD"),

    // 2. Lookahead-free point-in-time historical backtest using as_of
    WtiHistoricalBacktest = OilPriceAPI.HistoricalPrices("WTI_USD", "past_month", "2026-11-01T00:00:00Z"),

    // 3. DOE US & PADD diesel prices enriched with Fuel Surcharge ($/mile) at $1.25 base / 6.0 MPG
    DieselByPadd = OilPriceAPI.DieselPrices(null),
    DieselWithFSC = Table.AddColumn(
        DieselByPadd,
        "fsc_per_mile",
        each OilPriceAPI.CalculateFuelSurcharge([price], 1.25, 6.0, 1.0)[fsc_per_mile],
        type number
    ),

    // 4. Global marine bunker fuels (Singapore, Rotterdam, Fujairah — VLSFO)
    BunkerVlsfo = OilPriceAPI.BunkerFuels("SIN,RTM,FUJ", "VLSFO"),

    // 5. ICE Brent forward term structure curve
    BrentCurve = OilPriceAPI.FuturesCurve("BRENT", null),

    // Return a structured preview record when running via Power Query SDK test runner
    Result = [
        LatestBenchmarks = LatestBenchmarks,
        WtiHistoricalBacktest = WtiHistoricalBacktest,
        DieselWithFSC = DieselWithFSC,
        BunkerVlsfo = BunkerVlsfo,
        BrentCurve = BrentCurve
    ]
in
    Result
