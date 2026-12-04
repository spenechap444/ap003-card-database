/*
 * PRODUCT_DBO.INVENTORY_UNITS  (doc §4.4)
 * One row per physical object, for serial-tracked variants only. This is where a
 * graded slab gets its identity: grade, cert number, serial #, its own price.
 *
 * Grade lives here (not on the variant) so the variant stays stable at
 * "2023-24 The Cup, Bedard RPA, Gold Rainbow /25"; a regrade is an UPDATE on one row.
 *
 * TRACKING_MODE is pinned to 'serial' and is part of a composite FK to
 * PRODUCT_VARIANTS(VARIANT_ID, TRACKING_MODE) - the database rejects a unit
 * attached to a lot variant, and rejects flipping a variant to 'lot' while it has units.
 * Callers never supply it; the default fills it in.
 *
 * Happy-path status flow: available -> reserved -> sold -> shipped
 * Side excursions returning to available: at_grader, consigned
 */
CREATE TABLE IF NOT EXISTS PRODUCT_DBO.INVENTORY_UNITS (
    UNIT_ID             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    VARIANT_ID          BIGINT NOT NULL,
    TRACKING_MODE       TEXT   NOT NULL DEFAULT 'serial',

    SERIAL_NUMBER       TEXT,             -- '12/25' as printed on the card
    SERIAL_SEQ          INTEGER,          -- 12 -> lets you query "all #1 copies"

    GRADER              TEXT,
    GRADE               NUMERIC(3,1),     -- 10.0, 9.5
    SUBGRADES           JSONB,            -- {"centering":9.5,"corners":10,...}
    CERT_NUMBER         TEXT,
    CONDITION           TEXT,             -- raw cards: 'NM','EX','VG'

    ACQUISITION_SOURCE  TEXT,
    ACQUISITION_REF     TEXT,
    COST_CENTS          INTEGER,
    PRICE_CENTS         INTEGER,          -- overrides the variant price

    STATUS              TEXT NOT NULL DEFAULT 'available',
    RESERVED_UNTIL      TIMESTAMPTZ,
    ORDER_ID            BIGINT,           -- no FK yet: orders table not built

    STORAGE_LOCATION    TEXT,             -- 'Box A / Slot 14'
    IMAGES              JSONB NOT NULL DEFAULT '[]',
    NOTES               TEXT,

    CREATE_ID           VARCHAR(30) NOT NULL DEFAULT CURRENT_USER,
    CREATE_TS           TIMESTAMPTZ NOT NULL DEFAULT now(),
    UPDATE_ID           VARCHAR(30),
    UPDATE_TS           TIMESTAMPTZ,

    CONSTRAINT FK_UNITS_SERIAL_VARIANT FOREIGN KEY (VARIANT_ID, TRACKING_MODE)
        REFERENCES PRODUCT_DBO.PRODUCT_VARIANTS (VARIANT_ID, TRACKING_MODE),
    CONSTRAINT CK_UNITS_SERIAL_ONLY       CHECK (TRACKING_MODE = 'serial'),
    CONSTRAINT CK_UNITS_GRADER            CHECK (GRADER IN ('PSA','BGS','SGC','CGC','KSA')),
    CONSTRAINT CK_UNITS_GRADED_NEEDS_GRADE CHECK (GRADER IS NULL OR GRADE IS NOT NULL),
    CONSTRAINT CK_UNITS_ACQ_SOURCE        CHECK (ACQUISITION_SOURCE IN (
        'break_pull','purchase','consignment','trade','return')),
    CONSTRAINT CK_UNITS_PRICE_NONNEG      CHECK (PRICE_CENTS >= 0),
    CONSTRAINT CK_UNITS_STATUS            CHECK (STATUS IN (
        'available','reserved','sold','shipped',
        'at_grader','consigned','damaged','lost')),
    CONSTRAINT CK_UNITS_RESERVED_HAS_EXPIRY CHECK (STATUS <> 'reserved' OR RESERVED_UNTIL IS NOT NULL)
);

CREATE UNIQUE INDEX IF NOT EXISTS UX_UNITS_CERT
    ON PRODUCT_DBO.INVENTORY_UNITS (GRADER, CERT_NUMBER) WHERE CERT_NUMBER IS NOT NULL;
CREATE INDEX IF NOT EXISTS IX_UNITS_VARIANT
    ON PRODUCT_DBO.INVENTORY_UNITS (VARIANT_ID);
CREATE INDEX IF NOT EXISTS IX_UNITS_AVAILABLE
    ON PRODUCT_DBO.INVENTORY_UNITS (VARIANT_ID) WHERE STATUS = 'available';
CREATE INDEX IF NOT EXISTS IX_UNITS_RESERVATION
    ON PRODUCT_DBO.INVENTORY_UNITS (RESERVED_UNTIL) WHERE STATUS = 'reserved';

DROP TRIGGER IF EXISTS TRG_INVENTORY_UNITS_UPDATE_AUDIT ON PRODUCT_DBO.INVENTORY_UNITS;
CREATE TRIGGER TRG_INVENTORY_UNITS_UPDATE_AUDIT
    BEFORE UPDATE ON PRODUCT_DBO.INVENTORY_UNITS
    FOR EACH ROW EXECUTE FUNCTION PRODUCT_DBO.FN_SET_UPDATE_AUDIT();

-- No DELETE: a unit that leaves is 'sold'/'shipped'/'lost'/'damaged', never removed.
GRANT SELECT, INSERT, UPDATE ON PRODUCT_DBO.INVENTORY_UNITS TO APPUSER;
