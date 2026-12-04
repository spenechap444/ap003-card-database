\echo '== master.sql starting =='
\set ON_ERROR_STOP 1
\timing on

-- Define your absolute root directory for clarity
\set root 'ap003-card-database/master'

BEGIN;
\i :root/ACCOUNT_API_DBO/PROCS/AIP_UPDATE_USER_INFO.sql
COMMIT;

-- For any statements that must run outside a transaction:
\echo '== post-transaction scripts (non-transactional) =='
\i :root/90_verify.sql

\echo '== master.sql completed successfully =='