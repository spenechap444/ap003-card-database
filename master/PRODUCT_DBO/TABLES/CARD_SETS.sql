/*
 * PRODUCT_DBO.CARD_SETS  (doc §4.1)
 * One row per product release, e.g. 2023-24 Upper Deck The Cup.
 * SPORT is plain data, never structure: adding basketball/TCG = new rows, not tables.
 */
CREATE TABLE IF NOT EXISTS PRODUCT_DBO.CARD_SETS (
    SET_ID          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    SPORT           TEXT NOT NULL,          -- 'hockey','basketball','football','tcg'
    MANUFACTURER    TEXT NOT NULL,          -- 'Upper Deck','Panini','Topps'
    BRAND           TEXT NOT NULL,          -- 'The Cup','Black Diamond','Ultimate Collection'
    SEASON          TEXT NOT NULL,          -- '2023-24'
    RELEASE_DATE    DATE,
    -- packs_per_box, cards_per_pack, autos_per_box, hits_per_box, checklist_url
    ATTRIBUTES      JSONB NOT NULL DEFAULT '{}',

    CREATE_ID       VARCHAR(30) NOT NULL DEFAULT CURRENT_USER,
    CREATE_TS       TIMESTAMPTZ NOT NULL DEFAULT now(),
    UPDATE_ID       VARCHAR(30),
    UPDATE_TS       TIMESTAMPTZ,

    CONSTRAINT UQ_CARD_SETS_RELEASE UNIQUE (SPORT, MANUFACTURER, BRAND, SEASON)
);

DROP TRIGGER IF EXISTS TRG_CARD_SETS_UPDATE_AUDIT ON PRODUCT_DBO.CARD_SETS;
CREATE TRIGGER TRG_CARD_SETS_UPDATE_AUDIT
    BEFORE UPDATE ON PRODUCT_DBO.CARD_SETS
    FOR EACH ROW EXECUTE FUNCTION PRODUCT_DBO.FN_SET_UPDATE_AUDIT();

GRANT SELECT, INSERT, UPDATE ON PRODUCT_DBO.CARD_SETS TO APPUSER;
