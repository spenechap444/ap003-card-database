/*
 * Shared BEFORE UPDATE trigger: stamps UPDATE_ID / UPDATE_TS on every row change
 * so the audit columns can never go stale, regardless of which code path wrote.
 * Attached to every mutable PRODUCT_DBO table (not the ledger, which is append-only).
 */
CREATE OR REPLACE FUNCTION PRODUCT_DBO.FN_SET_UPDATE_AUDIT()
RETURNS TRIGGER AS $$
BEGIN
    NEW.UPDATE_ID := CURRENT_USER;
    NEW.UPDATE_TS := now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
