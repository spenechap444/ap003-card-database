/*
 * PRODUCT_DBO.BREAKS  (doc §4.6)
 * One live break event. Lifecycle: draft -> scheduled -> filling -> live -> completed
 * (or cancelled / refunded). Break slots are NOT products - see BREAK_SLOTS.
 *
 * RANDOMIZER_SEED + RANDOMIZED_AT are the published proof of fair randomisation;
 * persist them BEFORE publishing team assignments.
 */
CREATE TABLE IF NOT EXISTS PRODUCT_DBO.BREAKS (
    BREAK_ID        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    SLUG            TEXT NOT NULL,
    TITLE           TEXT NOT NULL,
    SPORT           TEXT NOT NULL,
    BREAK_TYPE      TEXT NOT NULL,
    STATUS          TEXT NOT NULL DEFAULT 'draft',
    SCHEDULED_FOR   TIMESTAMPTZ,
    STARTED_AT      TIMESTAMPTZ,
    COMPLETED_AT    TIMESTAMPTZ,
    STREAM_URL      TEXT,
    RANDOMIZER_SEED TEXT,           -- publish this; it is your proof of fairness
    RANDOMIZED_AT   TIMESTAMPTZ,
    ATTRIBUTES      JSONB NOT NULL DEFAULT '{}',

    CREATE_ID       VARCHAR(30) NOT NULL DEFAULT CURRENT_USER,
    CREATE_TS       TIMESTAMPTZ NOT NULL DEFAULT now(),
    UPDATE_ID       VARCHAR(30),
    UPDATE_TS       TIMESTAMPTZ,

    CONSTRAINT UQ_BREAKS_SLUG UNIQUE (SLUG),
    CONSTRAINT CK_BREAKS_TYPE CHECK (BREAK_TYPE IN (
        'pick_your_team','random_team','division',
        'serial_number','hit_draft','personal')),
    CONSTRAINT CK_BREAKS_STATUS CHECK (STATUS IN (
        'draft','scheduled','filling','live','completed',
        'cancelled','refunded')),
    CONSTRAINT CK_BREAKS_SEED_WITH_TS CHECK ((RANDOMIZER_SEED IS NULL) = (RANDOMIZED_AT IS NULL))
);

CREATE INDEX IF NOT EXISTS IX_BREAKS_STATUS ON PRODUCT_DBO.BREAKS (STATUS, SCHEDULED_FOR);

DROP TRIGGER IF EXISTS TRG_BREAKS_UPDATE_AUDIT ON PRODUCT_DBO.BREAKS;
CREATE TRIGGER TRG_BREAKS_UPDATE_AUDIT
    BEFORE UPDATE ON PRODUCT_DBO.BREAKS
    FOR EACH ROW EXECUTE FUNCTION PRODUCT_DBO.FN_SET_UPDATE_AUDIT();

-- No DELETE: retire with STATUS = 'cancelled'.
GRANT SELECT, INSERT, UPDATE ON PRODUCT_DBO.BREAKS TO APPUSER;
