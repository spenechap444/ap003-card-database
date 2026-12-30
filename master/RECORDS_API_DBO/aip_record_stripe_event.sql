-- Records a Stripe event. P_NEW_FLAG_O comes back 'Y' if it should be processed,
-- 'N' if it was already handled (a Stripe redelivery - skip it).
-- An event stored as 'failed' counts as not handled, so Stripe's retry runs.
--
-- The order and refund procedures call this themselves, in the same transaction as
-- their own changes. Flask calls it directly only for:
--   - events that change no order, e.g. disputes (P_STATUS_I = 'processed' or 'ignored')
--   - logging why a webhook failed, after rolling back (P_STATUS_I = 'failed')
CREATE OR REPLACE PROCEDURE RECORDS_API_DBO.AIP_RECORD_STRIPE_EVENT (
	P_EVENT_ID_I        IN VARCHAR(100),
	P_EVENT_TYPE_I      IN VARCHAR(100),
	P_OBJECT_ID_I       IN VARCHAR(300),
	P_LIVEMODE_I        IN BOOLEAN,
	P_STATUS_I          IN VARCHAR(20),
	P_ERROR_I           IN TEXT,
	P_NEW_FLAG_O        INOUT VARCHAR(1)
)
AS $$
BEGIN
	IF P_EVENT_ID_I IS NULL OR P_EVENT_TYPE_I IS NULL OR P_LIVEMODE_I IS NULL OR P_STATUS_I IS NULL THEN
		RAISE EXCEPTION 'Input parameters cannot be null';
	END IF;

	INSERT INTO RECORDS_DBO.STRIPE_WEBHOOK_EVENT AS e (
		EVENT_ID,
		EVENT_TYPE,
		OBJECT_ID,
		STATUS,
		LAST_ERROR,
		LIVEMODE,
		PROCESSED_TS
	) VALUES (
		P_EVENT_ID_I,
		P_EVENT_TYPE_I,
		P_OBJECT_ID_I,
		P_STATUS_I,
		P_ERROR_I,
		P_LIVEMODE_I,
		CASE WHEN P_STATUS_I <> 'failed' THEN CURRENT_TIMESTAMP END
	)
	ON CONFLICT (EVENT_ID) DO UPDATE
		SET STATUS = EXCLUDED.STATUS,
			ATTEMPTS = e.ATTEMPTS + 1,
			LAST_ERROR = COALESCE(EXCLUDED.LAST_ERROR, e.LAST_ERROR),
			PROCESSED_TS = EXCLUDED.PROCESSED_TS
		WHERE e.STATUS = 'failed';

	-- FOUND is TRUE only if a row was written.
	P_NEW_FLAG_O := CASE WHEN FOUND THEN 'Y' ELSE 'N' END;

	EXCEPTION WHEN OTHERS THEN
		RAISE EXCEPTION 'Error in AIP_RECORD_STRIPE_EVENT: %', SQLERRM USING ERRCODE = SQLSTATE;
END;
$$ LANGUAGE plpgsql;
