/*
 * BEFORE UPDATE OR DELETE trigger on PRODUCT_DBO.INVENTORY_TRANSACTIONS.
 *
 * The ledger is append-only (doc §3.5 / §4.5). APPUSER is only granted
 * SELECT + INSERT, but this also stops an owner/admin session from "fixing"
 * history by hand. Mistakes are corrected with a compensating
 * 'adjustment' or 'recount' row, never by editing the original.
 */
CREATE OR REPLACE FUNCTION PRODUCT_DBO.FN_BLOCK_LEDGER_MUTATION()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION
      'PRODUCT_DBO.INVENTORY_TRANSACTIONS is append-only: % on txn_id % rejected; insert a compensating row instead',
      TG_OP, OLD.TXN_ID
      USING ERRCODE = 'insufficient_privilege';
END;
$$ LANGUAGE plpgsql;
