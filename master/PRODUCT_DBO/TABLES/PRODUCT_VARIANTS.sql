/*
 * PRODUCT_DBO.PRODUCT_VARIANTS  (doc §4.3)
 * The sellable unit and the join point for the whole app: cart lines, order lines
 * and Stripe line items all reference VARIANT_ID (plus an optional UNIT_ID).
 *
 * TRACKING_MODE is chosen per variant:
 *   'lot'    -> stock is QUANTITY_ON_HAND (boxes, apparel, supplies, bulk raw commons)
 *   'serial' -> stock is COUNT of INVENTORY_UNITS rows with STATUS = 'available'
 *               (graded slabs, numbered parallels, 1/1s); QUANTITY_ON_HAND stays 0.
 *
 * Products with no options (penny sleeves, a sealed case) get exactly one variant
 * with ATTRIBUTES = '{}'.
 *
 * Money is INTEGER cents (matches Stripe minor units) with an explicit CURRENCY.
 */
CREATE TABLE IF NOT EXISTS PRODUCT_DBO.PRODUCT_VARIANTS (
    VARIANT_ID          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    PRODUCT_ID          BIGINT NOT NULL REFERENCES PRODUCT_DBO.PRODUCTS (PRODUCT_ID),
    SKU                 TEXT NOT NULL,
    BARCODE             TEXT,

    TRACKING_MODE       TEXT NOT NULL DEFAULT 'lot',

    -- apparel: {"size":"L","color":"black"}
    -- card:    {"parallel":"Gold Rainbow","print_run":25,"is_auto":true,"is_patch":true}
    -- box:     {"format":"hobby"}
    ATTRIBUTES          JSONB NOT NULL DEFAULT '{}',

    SIZE                TEXT    GENERATED ALWAYS AS (ATTRIBUTES->>'size')     STORED,
    COLOR               TEXT    GENERATED ALWAYS AS (ATTRIBUTES->>'color')    STORED,
    PARALLEL            TEXT    GENERATED ALWAYS AS (ATTRIBUTES->>'parallel') STORED,
    PRINT_RUN           INTEGER GENERATED ALWAYS AS ((ATTRIBUTES->>'print_run')::INTEGER) STORED,

    PRICE_CENTS         INTEGER,            -- NULL ok when serial-priced (price on unit)
    COMPARE_AT_CENTS    INTEGER,
    COST_CENTS          INTEGER,
    CURRENCY            CHAR(3) NOT NULL DEFAULT 'USD',
    WEIGHT_GRAMS        INTEGER,

    -- lot mode only; serial mode derives availability from INVENTORY_UNITS
    QUANTITY_ON_HAND    INTEGER NOT NULL DEFAULT 0,
    QUANTITY_RESERVED   INTEGER NOT NULL DEFAULT 0,
    QUANTITY_AVAILABLE  INTEGER GENERATED ALWAYS AS (QUANTITY_ON_HAND - QUANTITY_RESERVED) STORED,
    REORDER_POINT       INTEGER NOT NULL DEFAULT 0,

    IS_ACTIVE           BOOLEAN NOT NULL DEFAULT TRUE,

    CREATE_ID           VARCHAR(30) NOT NULL DEFAULT CURRENT_USER,
    CREATE_TS           TIMESTAMPTZ NOT NULL DEFAULT now(),
    UPDATE_ID           VARCHAR(30),
    UPDATE_TS           TIMESTAMPTZ,

    CONSTRAINT UQ_VARIANTS_SKU             UNIQUE (SKU),
    CONSTRAINT UQ_VARIANTS_PRODUCT_ATTRS   UNIQUE (PRODUCT_ID, ATTRIBUTES),
    -- target for INVENTORY_UNITS' composite FK (guarantees units only hang off serial variants)
    CONSTRAINT UQ_VARIANTS_ID_MODE         UNIQUE (VARIANT_ID, TRACKING_MODE),
    CONSTRAINT CK_VARIANTS_TRACKING_MODE   CHECK (TRACKING_MODE IN ('lot','serial')),
    CONSTRAINT CK_VARIANTS_PRICE_NONNEG    CHECK (PRICE_CENTS >= 0),
    -- oversell guard: concurrent checkouts fail with SQLSTATE 23514 instead of going negative
    CONSTRAINT CK_VARIANTS_QOH_NONNEG      CHECK (QUANTITY_ON_HAND >= 0),
    CONSTRAINT CK_VARIANTS_QRES_NONNEG     CHECK (QUANTITY_RESERVED >= 0),
    CONSTRAINT CK_VARIANTS_RES_LE_QOH      CHECK (QUANTITY_RESERVED <= QUANTITY_ON_HAND),
    CONSTRAINT CK_VARIANTS_LOT_NEEDS_PRICE CHECK (TRACKING_MODE = 'serial' OR PRICE_CENTS IS NOT NULL),
    CONSTRAINT CK_VARIANTS_SERIAL_NO_QTY   CHECK (TRACKING_MODE = 'lot' OR (QUANTITY_ON_HAND = 0 AND QUANTITY_RESERVED = 0))
);

CREATE INDEX IF NOT EXISTS IX_VARIANTS_PRODUCT ON PRODUCT_DBO.PRODUCT_VARIANTS (PRODUCT_ID);
CREATE INDEX IF NOT EXISTS IX_VARIANTS_ATTRS   ON PRODUCT_DBO.PRODUCT_VARIANTS USING GIN (ATTRIBUTES);

DROP TRIGGER IF EXISTS TRG_PRODUCT_VARIANTS_UPDATE_AUDIT ON PRODUCT_DBO.PRODUCT_VARIANTS;
CREATE TRIGGER TRG_PRODUCT_VARIANTS_UPDATE_AUDIT
    BEFORE UPDATE ON PRODUCT_DBO.PRODUCT_VARIANTS
    FOR EACH ROW EXECUTE FUNCTION PRODUCT_DBO.FN_SET_UPDATE_AUDIT();

-- No DELETE: retire variants with IS_ACTIVE = FALSE (ledger/units reference them).
GRANT SELECT, INSERT, UPDATE ON PRODUCT_DBO.PRODUCT_VARIANTS TO APPUSER;
