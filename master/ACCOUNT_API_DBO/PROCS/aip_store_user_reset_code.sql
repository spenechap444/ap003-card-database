CREATE OR REPLACE PROCEDURE ACCOUNT_API_DBO.aip_store_user_reset_code(
    IN p_email_i VARCHAR,
    IN p_reset_cd_i VARCHAR,
    IN p_insert_ts_i TIMESTAMP,
    IN p_expiry_ts_i TIMESTAMP
)
AS $$
DECLARE
  BEGIN
    INSERT INTO ACCOUNT_DBO.USER_RESET_CODES(EMAIL,
                                RESET_CODE,
                                INSERT_TS,
                                EXPIRY_TS)
                          VALUES(p_email_i,
                                p_reset_cd_i,
                                p_insert_ts_i,
                                p_expiry_ts_i);
    
    EXCEPTION
      WHEN OTHERS THEN
        RAISE EXCEPTION 'Error in procedure account_api_dbo.aip_store_user_reset_code (%)', SQLERRM;
END;
$$ LANGUAGE plpgsql;