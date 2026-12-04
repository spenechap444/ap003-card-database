/*
 * BEFORE INSERT trigger on PRODUCT_DBO.INVENTORY_TRANSACTIONS (doc §4.5).
 *
 * A CHECK constraint cannot read another table, so the lot/serial pairing rule
 * is enforced here:
 *   - serial variant  -> UNIT_ID required, DELTA must be +1 or -1
 *   - lot variant     -> UNIT_ID must be NULL
 *   - any UNIT_ID     -> must belong to the same VARIANT_ID as the ledger row
 *
 * Messages interpolate the offending values so a failure during a live break
 * says exactly which variant/unit/delta was rejected.
 */
CREATE OR REPLACE FUNCTION PRODUCT_DBO.FN_ENFORCE_TRACKING_MODE()
RETURNS TRIGGER AS $$
DECLARE
    v_mode          TEXT;
    v_unit_variant  BIGINT;
BEGIN
    SELECT TRACKING_MODE
      INTO v_mode
      FROM PRODUCT_DBO.PRODUCT_VARIANTS
     WHERE VARIANT_ID = NEW.VARIANT_ID;

    IF v_mode = 'serial' AND (NEW.UNIT_ID IS NULL OR abs(NEW.DELTA) <> 1) THEN
        RAISE EXCEPTION
          'serial variant % requires unit_id and delta of +/-1 (got unit_id=%, delta=%)',
          NEW.VARIANT_ID, NEW.UNIT_ID, NEW.DELTA
          USING ERRCODE = 'check_violation';
    ELSIF v_mode = 'lot' AND NEW.UNIT_ID IS NOT NULL THEN
        RAISE EXCEPTION 'lot variant % cannot reference unit_id %',
          NEW.VARIANT_ID, NEW.UNIT_ID
          USING ERRCODE = 'check_violation';
    END IF;

    IF NEW.UNIT_ID IS NOT NULL THEN
        SELECT VARIANT_ID
          INTO v_unit_variant
          FROM PRODUCT_DBO.INVENTORY_UNITS
         WHERE UNIT_ID = NEW.UNIT_ID;

        IF v_unit_variant IS DISTINCT FROM NEW.VARIANT_ID THEN
            RAISE EXCEPTION 'unit % belongs to variant %, not variant %',
              NEW.UNIT_ID, v_unit_variant, NEW.VARIANT_ID
              USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
