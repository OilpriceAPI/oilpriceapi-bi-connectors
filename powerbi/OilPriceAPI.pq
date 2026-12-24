// OilPriceAPI Custom Connector for Microsoft Power BI (Power Query M)
// Copyright (c) 2026 Metiri Labs LLC — MIT License
// Docs: https://docs.oilpriceapi.com | JWKS: https://api.oilpriceapi.com/.well-known/jwks.json

section OilPriceAPI;

// =============================================================================
// Constants & Configuration
// =============================================================================

ApiBaseUrl = "https://api.oilpriceapi.com";
VerifyEndpointUrl = ApiBaseUrl & "/v1/verify";
JwksEndpointUrl = ApiBaseUrl & "/.well-known/jwks.json";
DefaultPricingUrl = "https://www.oilpriceapi.com/pricing";
ConnectorVersion = "1.0.0";
DefaultLatestCodes = "WTI_USD,BRENT_CRUDE_USD,NATURAL_GAS_USD,DIESEL_RETAIL_USD,VLSFO_USD";

AllPaddDieselCodes =
    "DIESEL_RETAIL_USD," &
    "DIESEL_RETAIL_EAST_COAST_USD," &
    "DIESEL_RETAIL_MIDWEST_USD," &
    "DIESEL_RETAIL_GULF_COAST_USD," &
    "DIESEL_RETAIL_ROCKY_MOUNTAIN_USD," &
    "DIESEL_RETAIL_WEST_COAST_USD," &
    "DIESEL_RETAIL_CALIFORNIA_USD";

// =============================================================================
// Data Source Kind & Publishing Metadata
// =============================================================================

OilPriceAPI = [
    TestConnection = (dataSourcePath) => { "OilPriceAPI.Contents" },
    Authentication = [
        Key = [
            KeyLabel = "OilPriceAPI Key",
            Label = "API Key (Authorization: Token <key>)"
        ]
    ],
    Label = "OilPriceAPI"
];

OilPriceAPI.Publish = [
    Beta = false,
    Category = "Online Services",
    ButtonText = { "OilPriceAPI", "Connect to OilPriceAPI energy benchmarks, diesel, bunker fuels, and futures curves" },
    LearnMoreUrl = "https://docs.oilpriceapi.com",
    SourceImage = OilPriceAPI.Icons,
    SourceTypeImage = OilPriceAPI.Icons
];

OilPriceAPI.Icons = [
    Icon16 = { Extension.Contents("OilPriceAPI16.png"), Extension.Contents("OilPriceAPI20.png"), Extension.Contents("OilPriceAPI24.png"), Extension.Contents("OilPriceAPI32.png") },
    Icon32 = { Extension.Contents("OilPriceAPI32.png"), Extension.Contents("OilPriceAPI40.png"), Extension.Contents("OilPriceAPI48.png"), Extension.Contents("OilPriceAPI64.png") }
];

// =============================================================================
// Navigation Table Entry Point
// =============================================================================

[DataSource.Kind="OilPriceAPI", Publish="OilPriceAPI.Publish"]
shared OilPriceAPI.Contents = () as table =>
    let
        objects = #table(
            {"Name", "Key", "Data", "ItemKind", "ItemName", "IsLeaf"},
            {
                {"Latest Benchmarks (Default Basket)", "latest_default", OilPriceAPI.LatestPrices(DefaultLatestCodes), "Table", "Table", true},
                {"US & PADD Diesel Prices", "diesel_all", OilPriceAPI.DieselPrices(null), "Table", "Table", true},
                {"Bunker Fuels (All Ports)", "bunker_all", OilPriceAPI.BunkerFuels(null, null), "Table", "Table", true},
                {"WTI Futures Curve", "futures_wti", OilPriceAPI.FuturesCurve("WTI", null), "Table", "Table", true},
                {"Brent Futures Curve", "futures_brent", OilPriceAPI.FuturesCurve("BRENT", null), "Table", "Table", true},
                {"LatestPrices(codes)", "fn_latest", OilPriceAPI.LatestPrices, "Function", "Function", true},
                {"HistoricalPrices(code, by_period, as_of)", "fn_historical", OilPriceAPI.HistoricalPrices, "Function", "Function", true},
                {"DieselPrices(state_or_padd)", "fn_diesel", OilPriceAPI.DieselPrices, "Function", "Function", true},
                {"CalculateFuelSurcharge(dieselPrice, basePrice, mpg, miles)", "fn_fsc", OilPriceAPI.CalculateFuelSurcharge, "Function", "Function", true},
                {"BunkerFuels(ports, grade)", "fn_bunker", OilPriceAPI.BunkerFuels, "Function", "Function", true},
                {"FuturesCurve(code, analysis_date)", "fn_futures", OilPriceAPI.FuturesCurve, "Function", "Function", true}
            }
        ),
        navTable = Table.ToNavigationTable(objects, {"Key"}, "Name", "Data", "ItemKind", "ItemName", "IsLeaf")
    in
        navTable;

// =============================================================================
// Exported Typed Table & Helper Functions
// =============================================================================

[DataSource.Kind="OilPriceAPI"]
shared OilPriceAPI.LatestPrices = Value.ReplaceType(
    LatestPricesImpl,
    type function (
        optional codes as (type nullable text meta [
            Documentation.FieldCaption = "Commodity Codes",
            Documentation.FieldDescription = "Comma-separated OilPriceAPI codes (e.g. WTI_USD,BRENT_CRUDE_USD,NATURAL_GAS_USD,DIESEL_RETAIL_USD,VLSFO_USD).",
            Documentation.SampleValues = { "WTI_USD,BRENT_CRUDE_USD,NATURAL_GAS_USD" }
        ])
    ) as table meta [
        Documentation.Name = "OilPriceAPI.LatestPrices",
        Documentation.LongDescription = "Returns latest energy commodity prices with source timestamps and Ed25519 verification metadata."
    ]
);

shared LatestPrices = OilPriceAPI.LatestPrices;

LatestPricesImpl = (optional codes as nullable text) as table =>
    let
        requestedCodes = if codes = null or Text.Trim(codes) = "" then DefaultLatestCodes else Text.Trim(codes),
        response = OilPriceAPI.Request("v1/prices/latest", [ by_code = requestedCodes ]),
        payload = response[Body],
        meta = response[Verification],
        dataNode = Record.FieldOrDefault(payload, "data", null),
        rawItems =
            if dataNode = null then
                {}
            else if Value.Is(dataNode, type record) and Record.HasFields(dataNode, "prices") and Value.Is(dataNode[prices], type list) then
                dataNode[prices]
            else if Value.Is(dataNode, type record) then
                { dataNode }
            else if Value.Is(dataNode, type list) then
                dataNode
            else
                {},
        rows = List.Transform(
            rawItems,
            (item) => [
                code = SafeText(Record.FieldOrDefault(item, "code", null)),
                price = SafeNumber(Record.FieldOrDefault(item, "price", null)),
                currency = SafeText(Record.FieldOrDefault(item, "currency", "USD")),
                unit = SafeText(ResolveUnit(item)),
                created_at = SafeDateTimeZone(Record.FieldOrDefault(item, "created_at", Record.FieldOrDefault(item, "updated_at", null))),
                observed_at = SafeDateTimeZone(Record.FieldOrDefault(item, "observed_at", Record.FieldOrDefault(item, "as_of", null))),
                source = SafeText(Record.FieldOrDefault(item, "source", "OilPriceAPI")),
                signature_key_id = meta[signature_key_id],
                content_sha256 = meta[content_sha256],
                verify_url = meta[verify_url]
            ]
        ),
        tableOut = Table.FromRecords(
            rows,
            type table [
                code = nullable text,
                price = nullable number,
                currency = nullable text,
                unit = nullable text,
                created_at = nullable datetimezone,
                observed_at = nullable datetimezone,
                source = nullable text,
                signature_key_id = nullable text,
                content_sha256 = nullable text,
                verify_url = text
            ]
        )
    in
        tableOut;

[DataSource.Kind="OilPriceAPI"]
shared OilPriceAPI.HistoricalPrices = Value.ReplaceType(
    HistoricalPricesImpl,
    type function (
        code as (type text meta [
            Documentation.FieldCaption = "Commodity Code",
            Documentation.FieldDescription = "OilPriceAPI commodity code (e.g. WTI_USD, BRENT_CRUDE_USD, DIESEL_RETAIL_USD).",
            Documentation.SampleValues = { "WTI_USD", "BRENT_CRUDE_USD", "DIESEL_RETAIL_USD" }
        ]),
        optional by_period as (type nullable text meta [
            Documentation.FieldCaption = "Period",
            Documentation.FieldDescription = "Named period (past_day, past_week, past_month, past_year) or custom range YYYY-MM-DD..YYYY-MM-DD.",
            Documentation.AllowedValues = { "past_day", "past_week", "past_month", "past_year" }
        ]),
        optional as_of as (type nullable text meta [
            Documentation.FieldCaption = "Point-in-Time as_of (ISO-8601)",
            Documentation.FieldDescription = "Optional ISO-8601 UTC timestamp for lookahead-free vintage backtesting (e.g. 2026-06-01T00:00:00Z).",
            Documentation.SampleValues = { "2026-06-01T00:00:00Z" }
        ])
    ) as table meta [
        Documentation.Name = "OilPriceAPI.HistoricalPrices",
        Documentation.LongDescription = "Returns historical price series with optional point-in-time as_of vintage filtering and Ed25519 verification metadata."
    ]
);

shared HistoricalPrices = OilPriceAPI.HistoricalPrices;

HistoricalPricesImpl = (code as text, optional by_period as nullable text, optional as_of as nullable text) as table =>
    let
        normalizedPeriod = if by_period = null or Text.Trim(by_period) = "" then "past_week" else Text.Trim(by_period),
        isNamedPeriod = List.Contains({"past_day", "past_week", "past_month", "past_year"}, Text.Lower(normalizedPeriod)),
        isRangePeriod = Text.Contains(normalizedPeriod, ".."),
        rangeParts = if isRangePeriod then Text.Split(normalizedPeriod, "..") else {},
        relativePath =
            if isNamedPeriod then
                "v1/prices/" & Text.Lower(normalizedPeriod)
            else
                "v1/prices",
        baseQuery = [ by_code = Text.Trim(code) ],
        withPeriodQuery =
            if isRangePeriod and List.Count(rangeParts) = 2 then
                Record.Combine({
                    baseQuery,
                    [
                        #"by_period[from]" = DateTextToUnixSeconds(Text.Trim(rangeParts{0})),
                        #"by_period[to]" = DateTextToUnixSeconds(Text.Trim(rangeParts{1}))
                    ]
                })
            else
                baseQuery,
        finalQuery =
            if as_of <> null and Text.Trim(as_of) <> "" then
                Record.AddField(withPeriodQuery, "as_of", Text.Trim(as_of))
            else
                withPeriodQuery,
        response = OilPriceAPI.Request(relativePath, finalQuery),
        payload = response[Body],
        meta = response[Verification],
        dataNode = Record.FieldOrDefault(payload, "data", null),
        rawItems =
            if dataNode = null then
                {}
            else if Value.Is(dataNode, type record) and Record.HasFields(dataNode, "prices") and Value.Is(dataNode[prices], type list) then
                dataNode[prices]
            else if Value.Is(dataNode, type list) then
                dataNode
            else if Value.Is(dataNode, type record) then
                { dataNode }
            else
                {},
        rows = List.Transform(
            rawItems,
            (item) => [
                code = SafeText(Record.FieldOrDefault(item, "code", Text.Trim(code))),
                price = SafeNumber(Record.FieldOrDefault(item, "price", null)),
                currency = SafeText(Record.FieldOrDefault(item, "currency", "USD")),
                unit = SafeText(ResolveUnit(item)),
                created_at = SafeDateTimeZone(Record.FieldOrDefault(item, "created_at", Record.FieldOrDefault(item, "timestamp", null))),
                observed_at = SafeDateTimeZone(Record.FieldOrDefault(item, "observed_at", Record.FieldOrDefault(item, "as_of", null))),
                as_of_requested = as_of,
                source = SafeText(Record.FieldOrDefault(item, "source", "OilPriceAPI")),
                signature_key_id = meta[signature_key_id],
                content_sha256 = meta[content_sha256],
                verify_url = meta[verify_url]
            ]
        ),
        tableOut = Table.FromRecords(
            rows,
            type table [
                code = nullable text,
                price = nullable number,
                currency = nullable text,
                unit = nullable text,
                created_at = nullable datetimezone,
                observed_at = nullable datetimezone,
                as_of_requested = nullable text,
                source = nullable text,
                signature_key_id = nullable text,
                content_sha256 = nullable text,
                verify_url = text
            ]
        )
    in
        tableOut;

[DataSource.Kind="OilPriceAPI"]
shared OilPriceAPI.DieselPrices = Value.ReplaceType(
    DieselPricesImpl,
    type function (
        optional state_or_padd as (type nullable text meta [
            Documentation.FieldCaption = "US State or PADD District",
            Documentation.FieldDescription = "Leave blank or pass US/ALL for all DOE PADD districts, a PADD code (PADD1..PADD5), or a 2-letter US state code (e.g. TX, CA, NY).",
            Documentation.SampleValues = { "US", "PADD1", "PADD2", "PADD3", "PADD4", "PADD5", "CA", "TX" }
        ])
    ) as table meta [
        Documentation.Name = "OilPriceAPI.DieselPrices",
        Documentation.LongDescription = "Returns DOE/EIA national, PADD district, or state-level US retail diesel prices with verification metadata."
    ]
);

shared DieselPrices = OilPriceAPI.DieselPrices;

DieselPricesImpl = (optional state_or_padd as nullable text) as table =>
    let
        token = if state_or_padd = null then "" else Text.Upper(Text.Trim(state_or_padd)),
        paddCodeMap = [
            US = "DIESEL_RETAIL_USD",
            NATIONAL = "DIESEL_RETAIL_USD",
            PADD1 = "DIESEL_RETAIL_EAST_COAST_USD",
            EAST_COAST = "DIESEL_RETAIL_EAST_COAST_USD",
            PADD2 = "DIESEL_RETAIL_MIDWEST_USD",
            MIDWEST = "DIESEL_RETAIL_MIDWEST_USD",
            PADD3 = "DIESEL_RETAIL_GULF_COAST_USD",
            GULF_COAST = "DIESEL_RETAIL_GULF_COAST_USD",
            PADD4 = "DIESEL_RETAIL_ROCKY_MOUNTAIN_USD",
            ROCKY_MOUNTAIN = "DIESEL_RETAIL_ROCKY_MOUNTAIN_USD",
            PADD5 = "DIESEL_RETAIL_WEST_COAST_USD",
            WEST_COAST = "DIESEL_RETAIL_WEST_COAST_USD",
            CALIFORNIA = "DIESEL_RETAIL_CALIFORNIA_USD"
        ],
        resultTable =
            if token = "" or token = "ALL" then
                FetchPaddDieselTable(AllPaddDieselCodes)
            else if Record.HasFields(paddCodeMap, token) then
                FetchPaddDieselTable(Record.Field(paddCodeMap, token))
            else
                FetchStateDieselTable(token)
    in
        resultTable;

FetchPaddDieselTable = (codesCsv as text) as table =>
    let
        response = OilPriceAPI.Request("v1/prices/latest", [ by_code = codesCsv ]),
        payload = response[Body],
        meta = response[Verification],
        dataNode = Record.FieldOrDefault(payload, "data", null),
        rawItems =
            if dataNode = null then
                {}
            else if Value.Is(dataNode, type record) and Record.HasFields(dataNode, "prices") and Value.Is(dataNode[prices], type list) then
                dataNode[prices]
            else if Value.Is(dataNode, type record) then
                { dataNode }
            else
                {},
        regionLabels = [
            DIESEL_RETAIL_USD = "US National",
            DIESEL_RETAIL_EAST_COAST_USD = "PADD 1 (East Coast)",
            DIESEL_RETAIL_MIDWEST_USD = "PADD 2 (Midwest)",
            DIESEL_RETAIL_GULF_COAST_USD = "PADD 3 (Gulf Coast)",
            DIESEL_RETAIL_ROCKY_MOUNTAIN_USD = "PADD 4 (Rocky Mountain)",
            DIESEL_RETAIL_WEST_COAST_USD = "PADD 5 (West Coast)",
            DIESEL_RETAIL_CALIFORNIA_USD = "California"
        ],
        rows = List.Transform(
            rawItems,
            (item) =>
                let
                    c = SafeText(Record.FieldOrDefault(item, "code", "")),
                    reg = if Record.HasFields(regionLabels, c) then Record.Field(regionLabels, c) else c,
                    gran = if c = "DIESEL_RETAIL_USD" then "national" else if c = "DIESEL_RETAIL_CALIFORNIA_USD" then "state" else "pad_district"
                in
                    [
                        region = reg,
                        code = c,
                        granularity = gran,
                        price = SafeNumber(Record.FieldOrDefault(item, "price", null)),
                        currency = SafeText(Record.FieldOrDefault(item, "currency", "USD")),
                        unit = "gallon",
                        updated_at = SafeDateTimeZone(Record.FieldOrDefault(item, "created_at", Record.FieldOrDefault(item, "updated_at", null))),
                        observed_at = SafeDateTimeZone(Record.FieldOrDefault(item, "observed_at", Record.FieldOrDefault(item, "as_of", null))),
                        source = SafeText(Record.FieldOrDefault(item, "source", "EIA")),
                        stale = Record.FieldOrDefault(item, "stale", false) = true,
                        signature_key_id = meta[signature_key_id],
                        content_sha256 = meta[content_sha256],
                        verify_url = meta[verify_url]
                    ]
        )
    in
        Table.FromRecords(
            rows,
            type table [
                region = text,
                code = text,
                granularity = text,
                price = nullable number,
                currency = text,
                unit = text,
                updated_at = nullable datetimezone,
                observed_at = nullable datetimezone,
                source = text,
                stale = logical,
                signature_key_id = nullable text,
                content_sha256 = nullable text,
                verify_url = text
            ]
        );

FetchStateDieselTable = (stateCode as text) as table =>
    let
        response = OilPriceAPI.Request("v1/diesel-prices", [ state = stateCode ]),
        payload = response[Body],
        meta = response[Verification],
        dataNode = Record.FieldOrDefault(payload, "data", []),
        avg = Record.FieldOrDefault(dataNode, "regional_average", []),
        row = [
            region = SafeText(Record.FieldOrDefault(avg, "region", stateCode)),
            code = "DIESEL_RETAIL_STATE_" & stateCode & "_USD",
            granularity = SafeText(Record.FieldOrDefault(avg, "granularity", "state")),
            price = SafeNumber(Record.FieldOrDefault(avg, "price", null)),
            currency = SafeText(Record.FieldOrDefault(avg, "currency", "USD")),
            unit = SafeText(Record.FieldOrDefault(avg, "unit", "gallon")),
            updated_at = SafeDateTimeZone(Record.FieldOrDefault(avg, "updated_at", null)),
            observed_at = SafeDateTimeZone(Record.FieldOrDefault(avg, "source_date", Record.FieldOrDefault(avg, "updated_at", null))),
            source = SafeText(Record.FieldOrDefault(avg, "source", "EIA")),
            stale = Record.FieldOrDefault(avg, "stale", false) = true,
            signature_key_id = meta[signature_key_id],
            content_sha256 = meta[content_sha256],
            verify_url = meta[verify_url]
        ]
    in
        Table.FromRecords(
            { row },
            type table [
                region = text,
                code = text,
                granularity = text,
                price = nullable number,
                currency = text,
                unit = text,
                updated_at = nullable datetimezone,
                observed_at = nullable datetimezone,
                source = text,
                stale = logical,
                signature_key_id = nullable text,
                content_sha256 = nullable text,
                verify_url = text
            ]
        );

// Pure Power Query Freight Fuel Surcharge (FSC) Helper
shared OilPriceAPI.CalculateFuelSurcharge = Value.ReplaceType(
    CalculateFuelSurchargeImpl,
    type function (
        dieselPrice as (type number meta [
            Documentation.FieldCaption = "DOE Diesel Price ($/gal)",
            Documentation.SampleValues = { 4.15 }
        ]),
        optional basePrice as (type nullable number meta [
            Documentation.FieldCaption = "Base Peg Price ($/gal)",
            Documentation.FieldDescription = "Contract baseline diesel price per gallon (default 1.25).",
            Documentation.SampleValues = { 1.25 }
        ]),
        optional mpg as (type nullable number meta [
            Documentation.FieldCaption = "Fleet MPG",
            Documentation.FieldDescription = "Contract assumed tractor miles per gallon (default 6.0).",
            Documentation.SampleValues = { 6.0 }
        ]),
        optional miles as (type nullable number meta [
            Documentation.FieldCaption = "Loaded Miles",
            Documentation.FieldDescription = "Shipment miles for total surcharge calculation (default 1.0).",
            Documentation.SampleValues = { 500 }
        ])
    ) as record meta [
        Documentation.Name = "OilPriceAPI.CalculateFuelSurcharge",
        Documentation.LongDescription = "Computes DOE-indexed freight fuel surcharge per mile and total surcharge: max(0, (dieselPrice - basePrice) / mpg)."
    ]
);

shared CalculateFuelSurcharge = OilPriceAPI.CalculateFuelSurcharge;

CalculateFuelSurchargeImpl = (
    dieselPrice as number,
    optional basePrice as nullable number,
    optional mpg as nullable number,
    optional miles as nullable number
) as record =>
    let
        effectiveBase = if basePrice = null then 1.25 else basePrice,
        effectiveMpg = if mpg = null or mpg <= 0 then 6.0 else mpg,
        effectiveMiles = if miles = null or miles < 0 then 1.0 else miles,
        deltaPerGallon = Number.Round(List.Max({ 0, dieselPrice - effectiveBase }), 4),
        fscPerMile = Number.Round(deltaPerGallon / effectiveMpg, 4),
        totalSurcharge = Number.Round(fscPerMile * effectiveMiles, 2)
    in
        [
            diesel_price = dieselPrice,
            base_price = effectiveBase,
            mpg = effectiveMpg,
            miles = effectiveMiles,
            delta_per_gallon = deltaPerGallon,
            fsc_per_mile = fscPerMile,
            total_surcharge = totalSurcharge
        ];

[DataSource.Kind="OilPriceAPI"]
shared OilPriceAPI.BunkerFuels = Value.ReplaceType(
    BunkerFuelsImpl,
    type function (
        optional ports as (type nullable text meta [
            Documentation.FieldCaption = "Port Codes",
            Documentation.FieldDescription = "Optional comma-separated 3-letter port codes or 5-letter UN/LOCODEs (e.g. SIN,RTM,FUJ or SGSIN,NLRTM).",
            Documentation.SampleValues = { "SIN,RTM,FUJ" }
        ]),
        optional grade as (type nullable text meta [
            Documentation.FieldCaption = "Fuel Grade",
            Documentation.FieldDescription = "Optional grade filter (VLSFO, MGO, HFO_380, LSMGO).",
            Documentation.SampleValues = { "VLSFO", "MGO" }
        ])
    ) as table meta [
        Documentation.Name = "OilPriceAPI.BunkerFuels",
        Documentation.LongDescription = "Returns global marine bunker fuel prices across ports with age_hours freshness and Ed25519 verification metadata."
    ]
);

shared BunkerFuels = OilPriceAPI.BunkerFuels;

BunkerFuelsImpl = (optional ports as nullable text, optional grade as nullable text) as table =>
    let
        q1 = if ports <> null and Text.Trim(ports) <> "" then [ ports = Text.Trim(ports) ] else [],
        q2 = if grade <> null and Text.Trim(grade) <> "" then Record.AddField(q1, "grade", Text.Upper(Text.Trim(grade))) else q1,
        response = OilPriceAPI.Request("v1/bunker-fuels/all", q2),
        payload = response[Body],
        meta = response[Verification],
        dataNode = Record.FieldOrDefault(payload, "data", []),
        portsNode = Record.FieldOrDefault(dataNode, "ports", []),
        portEntries =
            if Value.Is(portsNode, type list) then
                portsNode
            else if Value.Is(portsNode, type record) then
                List.Transform(Record.FieldNames(portsNode), (k) => Record.Combine({ [ code = k ], Record.Field(portsNode, k) }))
            else
                {},
        nestedRows = List.Transform(
            portEntries,
            (portEntry) =>
                let
                    pInfo = Record.FieldOrDefault(portEntry, "port", portEntry),
                    pCode = SafeText(Record.FieldOrDefault(pInfo, "code", Record.FieldOrDefault(portEntry, "code", null))),
                    pName = SafeText(Record.FieldOrDefault(pInfo, "name", pCode)),
                    pLocode = SafeText(Record.FieldOrDefault(pInfo, "locode", null)),
                    pPrices = Record.FieldOrDefault(portEntry, "prices", {})
                in
                    List.Transform(
                        if Value.Is(pPrices, type list) then pPrices else {},
                        (p) => [
                            port_code = pCode,
                            port_name = pName,
                            locode = pLocode,
                            grade = SafeText(Record.FieldOrDefault(p, "grade", null)),
                            grade_name = SafeText(Record.FieldOrDefault(p, "grade_name", null)),
                            price = SafeNumber(Record.FieldOrDefault(p, "price", null)),
                            currency = SafeText(Record.FieldOrDefault(p, "currency", "USD")),
                            unit = SafeText(Record.FieldOrDefault(p, "unit", "MT")),
                            change_24h = SafeNumber(Record.FieldOrDefault(p, "change_24h", null)),
                            change_pct_24h = SafeNumber(Record.FieldOrDefault(p, "change_pct_24h", null)),
                            age_hours = SafeNumber(Record.FieldOrDefault(p, "age_hours", null)),
                            last_updated = SafeDateTimeZone(Record.FieldOrDefault(p, "last_updated", null)),
                            source = SafeText(Record.FieldOrDefault(p, "source", "OilPriceAPI")),
                            signature_key_id = meta[signature_key_id],
                            content_sha256 = meta[content_sha256],
                            verify_url = meta[verify_url]
                        ]
                    )
        ),
        flatRows = List.Combine(nestedRows)
    in
        Table.FromRecords(
            flatRows,
            type table [
                port_code = nullable text,
                port_name = nullable text,
                locode = nullable text,
                grade = nullable text,
                grade_name = nullable text,
                price = nullable number,
                currency = nullable text,
                unit = nullable text,
                change_24h = nullable number,
                change_pct_24h = nullable number,
                age_hours = nullable number,
                last_updated = nullable datetimezone,
                source = nullable text,
                signature_key_id = nullable text,
                content_sha256 = nullable text,
                verify_url = text
            ]
        );

[DataSource.Kind="OilPriceAPI"]
shared OilPriceAPI.FuturesCurve = Value.ReplaceType(
    FuturesCurveImpl,
    type function (
        code as (type text meta [
            Documentation.FieldCaption = "Futures Commodity Code or Slug",
            Documentation.FieldDescription = "Commodity code or slug: WTI (ice-wti), BRENT (ice-brent), GASOIL (ice-gasoil), NATURAL_GAS (natural-gas), TTF (ttf-gas), JKM (lng-jkm), EUA (eua-carbon), UKA (uk-carbon).",
            Documentation.SampleValues = { "WTI", "BRENT", "NATURAL_GAS", "TTF", "JKM" }
        ]),
        optional analysis_date as (type nullable text meta [
            Documentation.FieldCaption = "Analysis Date (YYYY-MM-DD)",
            Documentation.FieldDescription = "Optional historical curve snapshot date (YYYY-MM-DD).",
            Documentation.SampleValues = { "2026-11-18" }
        ])
    ) as table meta [
        Documentation.Name = "OilPriceAPI.FuturesCurve",
        Documentation.LongDescription = "Returns forward term-structure settlement contracts and contango/backwardation metadata."
    ]
);

shared FuturesCurve = OilPriceAPI.FuturesCurve;

FuturesCurveImpl = (code as text, optional analysis_date as nullable text) as table =>
    let
        slug = ResolveFuturesSlug(code),
        queryRec = if analysis_date <> null and Text.Trim(analysis_date) <> "" then [ date = Text.Trim(analysis_date) ] else [],
        response = OilPriceAPI.Request("v1/futures/" & slug & "/curve", queryRec),
        payload = response[Body],
        meta = response[Verification],
        root = if Record.HasFields(payload, "data") and Value.Is(payload[data], type record) then payload[data] else payload,
        analysisDateVal = SafeText(Record.FieldOrDefault(root, "analysis_date", analysis_date)),
        curveTypeVal = SafeText(Record.FieldOrDefault(root, "curve_type", null)),
        contracts = Record.FieldOrDefault(root, "contracts", {}),
        rows = List.Transform(
            if Value.Is(contracts, type list) then contracts else {},
            (c) => [
                commodity = slug,
                analysis_date = analysisDateVal,
                curve_type = curveTypeVal,
                contract_month = SafeText(Record.FieldOrDefault(c, "contract_month", null)),
                contract_code = SafeText(Record.FieldOrDefault(c, "contract_code", null)),
                settlement_price = SafeNumber(Record.FieldOrDefault(c, "settlement_price", Record.FieldOrDefault(c, "price", null))),
                settlement_basis = SafeText(Record.FieldOrDefault(c, "settlement_basis", null)),
                trading_date = SafeText(Record.FieldOrDefault(c, "trading_date", null)),
                months_to_expiry = SafeNumber(Record.FieldOrDefault(c, "months_to_expiry", null)),
                expiry_date = SafeText(Record.FieldOrDefault(c, "expiry_date", null)),
                signature_key_id = meta[signature_key_id],
                content_sha256 = meta[content_sha256],
                verify_url = meta[verify_url]
            ]
        )
    in
        Table.FromRecords(
            rows,
            type table [
                commodity = text,
                analysis_date = nullable text,
                curve_type = nullable text,
                contract_month = nullable text,
                contract_code = nullable text,
                settlement_price = nullable number,
                settlement_basis = nullable text,
                trading_date = nullable text,
                months_to_expiry = nullable number,
                expiry_date = nullable text,
                signature_key_id = nullable text,
                content_sha256 = nullable text,
                verify_url = text
            ]
        );

// =============================================================================
// HTTP Transport, Authentication, 402 Surfacing & Verification Metadata
// =============================================================================

OilPriceAPI.Request = (relativePath as text, optional queryRecord as nullable record) as record =>
    let
        apiKey = Extension.CurrentCredential()[Key],
        cleanQuery = if queryRecord = null then [] else queryRecord,
        requestHeaders = [
            Authorization = "Token " & apiKey,
            Accept = "application/json",
            #"X-Client-Type" = "powerbi-connector",
            #"X-SDK-Name" = "oilpriceapi-bi-connectors",
            #"X-SDK-Version" = ConnectorVersion
        ],
        rawResponse = Web.Contents(
            ApiBaseUrl,
            [
                RelativePath = relativePath,
                Query = cleanQuery,
                Headers = requestHeaders,
                ManualStatusHandling = {400, 401, 402, 403, 404, 429}
            ]
        ),
        responseMeta = Value.Metadata(rawResponse),
        statusCode = Record.FieldOrDefault(responseMeta, "Response.Status", 200),
        responseHeaders = Record.FieldOrDefault(responseMeta, "Headers", []),
        parsedBody = try Json.Document(rawResponse) otherwise [],

        // Extract Ed25519 response attestation headers
        headerKeyId = GetHeaderIgnoreCase(responseHeaders, "X-OilPriceAPI-Key-Id"),
        headerSigKeyId = GetHeaderIgnoreCase(responseHeaders, "X-OilPriceAPI-Signature-Key-Id"),
        headerSignature = GetHeaderIgnoreCase(responseHeaders, "X-OilPriceAPI-Signature"),
        headerSha256 = GetHeaderIgnoreCase(responseHeaders, "X-OilPriceAPI-Content-SHA256"),
        headerSigTs = GetHeaderIgnoreCase(responseHeaders, "X-OilPriceAPI-Signature-Timestamp"),
        resolvedKeyId =
            if headerKeyId <> null then
                headerKeyId
            else if headerSigKeyId <> null then
                headerSigKeyId
            else if headerSignature <> null then
                "opa-ed25519-2026-v1"
            else
                null,

        verification = [
            signature_key_id = resolvedKeyId,
            content_sha256 = headerSha256,
            signature = headerSignature,
            signature_timestamp = headerSigTs,
            verify_url = VerifyEndpointUrl,
            jwks_url = JwksEndpointUrl
        ],

        result =
            if statusCode = 402 then
                RaisePaymentRequiredError(parsedBody)
            else if statusCode = 401 then
                error Error.Record(
                    "OilPriceAPI.Unauthorized",
                    SafeText(Record.FieldOrDefault(parsedBody, "message", "Invalid or missing OilPriceAPI key. Verify your API key in Power BI Data Source Settings.")),
                    [ Status = 401 ]
                )
            else if statusCode = 429 then
                error Error.Record(
                    "OilPriceAPI.RateLimited",
                    SafeText(Record.FieldOrDefault(parsedBody, "message", "Rate limit exceeded. Retry after the window resets or upgrade your plan.")),
                    [
                        Status = 429,
                        RetryAfter = GetHeaderIgnoreCase(responseHeaders, "Retry-After"),
                        CheckoutUrl = DefaultPricingUrl
                    ]
                )
            else if statusCode >= 400 then
                error Error.Record(
                    "OilPriceAPI.HttpError",
                    SafeText(Record.FieldOrDefault(parsedBody, "message", "OilPriceAPI request failed with HTTP " & Number.ToText(statusCode))),
                    [
                        Status = statusCode,
                        Path = relativePath,
                        ErrorCode = Record.FieldOrDefault(parsedBody, "error_code", null)
                    ]
                )
            else
                [
                    Status = statusCode,
                    Body = parsedBody,
                    Headers = responseHeaders,
                    Verification = verification
                ]
    in
        result;

RaisePaymentRequiredError = (body as any) as any =>
    let
        rec = if Value.Is(body, type record) then body else [],
        msg = SafeText(Record.FieldOrDefault(rec, "message", "OilPriceAPI plan allowance exhausted or endpoint requires a paid tier.")),
        errCode = SafeText(Record.FieldOrDefault(rec, "error_code", "PAYMENT_REQUIRED")),
        upgradeOptions = Record.FieldOrDefault(rec, "upgrade_options", {}),
        firstOptionUrl =
            if Value.Is(upgradeOptions, type list) and List.Count(upgradeOptions) > 0 then
                SafeText(Record.FieldOrDefault(upgradeOptions{0}, "checkout_url", null))
            else
                null,
        checkoutUrl =
            if Record.HasFields(rec, "checkout_url") and rec[checkout_url] <> null then
                SafeText(rec[checkout_url])
            else if firstOptionUrl <> null then
                firstOptionUrl
            else
                DefaultPricingUrl,
        creditPackUrl =
            if Record.HasFields(rec, "credit_pack_checkout_url") and rec[credit_pack_checkout_url] <> null then
                SafeText(rec[credit_pack_checkout_url])
            else
                null,
        creditSuffix =
            if creditPackUrl <> null then
                " | Credit pack checkout: " & creditPackUrl
            else
                "",
        fullMessage =
            "HTTP 402 Payment Required (" & errCode & "): " & msg &
            " | Upgrade checkout: " & checkoutUrl & creditSuffix
    in
        error Error.Record(
            "OilPriceAPI.PaymentRequired",
            fullMessage,
            [
                Status = 402,
                ErrorCode = errCode,
                checkout_url = checkoutUrl,
                credit_pack_checkout_url = creditPackUrl,
                docs = Record.FieldOrDefault(rec, "docs", "https://docs.oilpriceapi.com/billing")
            ]
        );

// =============================================================================
// Internal Helpers
// =============================================================================

GetHeaderIgnoreCase = (headers as record, targetName as text) as nullable text =>
    let
        lowerTarget = Text.Lower(targetName),
        matchedNames = List.Select(Record.FieldNames(headers), (n) => Text.Lower(n) = lowerTarget),
        val = if List.Count(matchedNames) > 0 then Record.Field(headers, matchedNames{0}) else null
    in
        if val = null then null else Text.From(val);

ResolveUnit = (item as record) as nullable text =>
    let
        directUnit = Record.FieldOrDefault(item, "unit", null),
        bench = Record.FieldOrDefault(item, "benchmark", null),
        benchUnit = if Value.Is(bench, type record) then Record.FieldOrDefault(bench, "unit", null) else null
    in
        if directUnit <> null then directUnit else benchUnit;

ResolveFuturesSlug = (code as text) as text =>
    let
        u = Text.Upper(Text.Trim(code)),
        slugMap = [
            WTI = "ice-wti",
            WTI_USD = "ice-wti",
            #"ICE-WTI" = "ice-wti",
            BRENT = "ice-brent",
            BRENT_CRUDE_USD = "ice-brent",
            #"ICE-BRENT" = "ice-brent",
            GASOIL = "ice-gasoil",
            #"ICE-GASOIL" = "ice-gasoil",
            NG = "natural-gas",
            NATURAL_GAS = "natural-gas",
            NATURAL_GAS_USD = "natural-gas",
            #"NATURAL-GAS" = "natural-gas",
            TTF = "ttf-gas",
            #"TTF-GAS" = "ttf-gas",
            JKM = "lng-jkm",
            #"LNG-JKM" = "lng-jkm",
            EUA = "eua-carbon",
            #"EUA-CARBON" = "eua-carbon",
            UKA = "uk-carbon",
            #"UK-CARBON" = "uk-carbon"
        ]
    in
        if Record.HasFields(slugMap, u) then Record.Field(slugMap, u) else Text.Lower(Text.Trim(code));

DateTextToUnixSeconds = (dateText as text) as text =>
    let
        epoch = #datetimezone(1970, 1, 1, 0, 0, 0, 0, 0),
        parsed = try DateTimeZone.FromText(dateText) otherwise DateTimeZone.From(Date.FromText(dateText)),
        secs = Number.RoundDown(Duration.TotalSeconds(parsed - epoch))
    in
        Number.ToText(secs);

SafeText = (v as any) as nullable text =>
    if v = null then null else try Text.From(v) otherwise null;

SafeNumber = (v as any) as nullable number =>
    if v = null then null else try Number.From(v) otherwise null;

SafeDateTimeZone = (v as any) as nullable datetimezone =>
    if v = null then null else try DateTimeZone.From(v) otherwise null;

Table.ToNavigationTable = (
    table as table,
    keyColumns as list,
    nameColumn as text,
    dataColumn as text,
    itemKindColumn as text,
    itemNameColumn as text,
    isLeafColumn as text
) as table =>
    let
        tableType = Value.Type(table),
        newTableType = Type.AddTableKey(tableType, keyColumns, true) meta [
            NavigationTable.NameColumn = nameColumn,
            NavigationTable.DataColumn = dataColumn,
            NavigationTable.ItemKindColumn = itemKindColumn,
            Preview.DelayColumn = itemNameColumn,
            NavigationTable.IsLeafColumn = isLeafColumn
        ],
        navigationTable = Value.ReplaceType(table, newTableType)
    in
        navigationTable;
