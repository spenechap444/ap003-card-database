/*
 * Inventory management install, in dependency order. Called from master.sql,
 * or run standalone from the repo root:
 *   psql -v ON_ERROR_STOP=1 -v root=master -d <db> -f master/PRODUCT_DBO/ONETIME_SCRIPTS/INSTALL_INVENTORY_MGMT.sql
 * Requires ACCOUNT_DBO.USERS (BREAK_SLOTS.CUSTOMER_ID FK) and the APPUSER role.
 * Every script is re-runnable (IF NOT EXISTS / OR REPLACE / DROP TRIGGER IF EXISTS).
 */
\i :root/PRODUCT_DBO/ONETIME_SCRIPTS/CREATE_SCHEMA_PRODUCT_DBO.sql
-- trigger functions (plpgsql bodies resolve tables at call time, so they can precede the tables)
\i :root/PRODUCT_DBO/FUNCTIONS/FN_SET_UPDATE_AUDIT.sql
\i :root/PRODUCT_DBO/FUNCTIONS/FN_ENFORCE_TRACKING_MODE.sql
\i :root/PRODUCT_DBO/FUNCTIONS/FN_BLOCK_LEDGER_MUTATION.sql
-- catalog + inventory
\i :root/PRODUCT_DBO/TABLES/CARD_SETS.sql
\i :root/PRODUCT_DBO/TABLES/PRODUCTS.sql
\i :root/PRODUCT_DBO/TABLES/PRODUCT_VARIANTS.sql
\i :root/PRODUCT_DBO/TABLES/INVENTORY_UNITS.sql
\i :root/PRODUCT_DBO/TABLES/INVENTORY_TRANSACTIONS.sql
-- breaks
\i :root/PRODUCT_DBO/TABLES/BREAKS.sql
\i :root/PRODUCT_DBO/TABLES/BREAK_BOXES.sql
\i :root/PRODUCT_DBO/TABLES/BREAK_SLOTS.sql
\i :root/PRODUCT_DBO/TABLES/BREAK_PULLS.sql
-- read model
\i :root/PRODUCT_DBO/VIEWS/V_INVENTORY.sql
