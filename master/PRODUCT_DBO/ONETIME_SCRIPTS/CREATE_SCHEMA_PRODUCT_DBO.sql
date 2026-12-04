/*
 * PRODUCT_DBO / PRODUCT_API_DBO schema creation + application grants.
 *
 * PRODUCT_DBO      : owns the catalog, inventory, ledger and breaks tables.
 * PRODUCT_API_DBO  : owns the procedures/functions the Flask app calls.
 *
 * Idempotent: safe to re-run against a database where the schemas already exist.
 * Table-level grants live at the bottom of each table script, following the
 * repo convention; this script only grants schema access.
 */
CREATE SCHEMA IF NOT EXISTS PRODUCT_DBO;
CREATE SCHEMA IF NOT EXISTS PRODUCT_API_DBO;

GRANT USAGE ON SCHEMA PRODUCT_DBO     TO APPUSER;
GRANT USAGE ON SCHEMA PRODUCT_API_DBO TO APPUSER;
