/*
 * PRODUCT_DBO.INVENTORY_TRANSACTIONS  (doc §3.5 / §4.5)
 * Append-only stock ledger. Every movement in either tracking mode lands here,
 * written in the SAME database transaction as the QUANTITY_ON_HAND / unit STATUS change.
 * QUANTITY_ON_HAND is a cache; SUM(DELTA) per variant is the source of truth.
 *
 *   lot    rows: any non-zero DELTA, UNIT_ID NULL
 *   serial rows: DELTA = +/-1, UNIT_ID required (and must belong to VARIANT_ID)
 *
 * break_consumed (sealed wax opened in a break, negative) and break_pull
 * (single retained from a break, positive) are deliberately distinct reasons so
 * break cost-of-goods can be reconstructed.
 */
CREATE TABLE IF NOT EXISTS PRODUCT_DBO.INVENTORY_TRANSACTIONS (
    TXN_ID          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    VARIANT_ID      BIGINT NOT NULL REFERENCES PRODUCT_DBO.PRODUCT_VARIANTS (VARIANT_ID),
    UNIT_ID         BIGINT REFERENCES PRODUCT_DBO.INVENTORY_UNITS (UNIT_ID),  -- serial mode
    DELTA           INTEGER NOT NULL,
    REASON          TEXT NOT NULL,
    REFERENCE_TYPE  TEXT,          -- 'order', 'purchase_order', 'break', 'manual'
    REFERENCE_ID    TEXT,
    UNIT_COST_CENTS INTEGER,       -- unused at launch; basis for weighted-avg COGS later
    NOTE            TEXT,
    CREATED_BY      TEXT,          -- application-level actor (admin username / 'system:sweeper')

    CREATE_ID       VARCHAR(30) NOT NULL DEFAULT CURRENT_USER,   -- DB role that wrote the row
    CREATE_TS       TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT CK_INV_TXN_DELTA_NONZERO CHECK (DELTA <> 0),
    CONSTRAINT CK_INV_TXN_REASON CHECK (REASON IN (
        'receipt','sale','return','adjustment','shrinkage',
        'damage','recount','break_consumed','break_pull',
        'sent_to_grader','returned_from_grader'))
);

CREATE INDEX IF NOT EXISTS IX_INV_TXN_VARIANT ON PRODUCT_DBO.INVENTORY_TRANSACTIONS (VARIANT_ID, CREATE_TS DESC);
CREATE INDEX IF NOT EXISTS IX_INV_TXN_UNIT    ON PRODUCT_DBO.INVENTORY_TRANSACTIONS (UNIT_ID) WHERE UNIT_ID IS NOT NULL;
CREATE INDEX IF NOT EXISTS IX_INV_TXN_REF     ON PRODUCT_DBO.INVENTORY_TRANSACTIONS (REFERENCE_TYPE, REFERENCE_ID);

DROP TRIGGER IF EXISTS TRG_ENFORCE_TRACKING_MODE ON PRODUCT_DBO.INVENTORY_TRANSACTIONS;
CREATE TRIGGER TRG_ENFORCE_TRACKING_MODE
    BEFORE INSERT ON PRODUCT_DBO.INVENTORY_TRANSACTIONS
    FOR EACH ROW EXECUTE FUNCTION PRODUCT_DBO.FN_ENFORCE_TRACKING_MODE();

DROP TRIGGER IF EXISTS TRG_INV_TXN_APPEND_ONLY ON PRODUCT_DBO.INVENTORY_TRANSACTIONS;
CREATE TRIGGER TRG_INV_TXN_APPEND_ONLY
    BEFORE UPDATE OR DELETE ON PRODUCT_DBO.INVENTORY_TRANSACTIONS
    FOR EACH ROW EXECUTE FUNCTION PRODUCT_DBO.FN_BLOCK_LEDGER_MUTATION();

-- Append-only: no UPDATE / DELETE for the app.
GRANT SELECT, INSERT ON PRODUCT_DBO.INVENTORY_TRANSACTIONS TO APPUSER;
