CREATE OR REPLACE FUNCTION account_api_dbo.aip_fetch_reset_code(
    IN p_email_i VARCHAR,
    IN p_reset_cd_i TIMESTAMP,
    IN p_input_ts_i TIMESTAMP
) RETURNS TABLE (p_email_o VARCHAR,
                p_reset_cd_o VARCHAR,
                p_insert_ts_o TIMESTAMP,
                p_expiry_ts_o TIMESTAMP)
AS $$
DECLARE
  BEGIN
    RETURN QUERY SELECT EMAIL,
                        RESET_CODE,
                        INSERT_TS,
                        EXPIRY_TS
                FROM ACCOUNT_DBO.USER_RESET_CODES
                WHERE EMAIL = p_email_i
                  AND RESET_CODE = p_reset_cd_i;

  EXCEPTION
    WHEN OTHERS THEN
      RAISE EXCEPTION 'Exception encountered for function aip_fetch_reset_code (%)', SQLERRM;

END;
$$ LANGUAGE plpgsql;