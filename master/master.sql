\echo '== master.sql starting =='
\set ON_ERROR_STOP 1
\timing on

-- Define your absolute root directory for clarity
\set root 'ap003-card-database/master'

BEGIN;
\i :root/ACCOUNT_DBO/TABLES/USERS.sql
\i :root/ACCOUNT_API_DBO/PROCS/AIP_UPDATE_USER_INFO.sql
\i :root/ACCOUNT_DBO/TABLES/USER_RESET_CODES.sql
\i :root/ACCOUNT_API_DBO/PROCS/AIP_STORE_USER_RESET_CODE.sql
\i :root/ACCOUNT_API_DBO/PROCS/AIP_FETCH_RESET_CODE.sql
COMMIT;

-- For any statements that must run outside a transaction:
\echo '== post-transaction scripts (non-transactional) =='
\i :root/90_verify.sql

\echo '== master.sql completed successfully =='