-- Records a Stripe refund and updates the order's refunded total and status.
-- Called by Flask right after it creates a refund, and by the refund.* webhooks,
-- in either order. Pass NULL event parameters when Flask calls it directly.
--
-- P_ITEMS_I (optional): what is being refunded, [{"order_item_id": 5, "quantity": 1}]
-- P_RESTOCK_FLAG_I = 'Y' also puts those items back on sale. A break slot goes back
-- on sale only if its break has not been randomized or started.
-- Items are applied once per refund, however many times this is called.
--
-- P_RESULT_CD_O:
--   RECORDED         saved
--   DUPLICATE_EVENT  this event was already handled; nothing changed
--   NOT_FOUND        no such payment; a webhook is logged as failed, so answer 5xx and let Stripe retry
CREATE OR REPLACE PROCEDURE RECORDS_API_DBO.AIP_RECORD_REFUND (
	P_STRIPE_REFUND_ID_I    IN VARCHAR(100),
	P_PAYMENT_INTENT_ID_I   IN VARCHAR(100),
	P_AMOUNT_CENTS_I        IN INTEGER,
	P_STATUS_I              IN VARCHAR(20),
	P_REASON_I              IN VARCHAR(300),
	P_ITEMS_I               IN JSONB,
	P_RESTOCK_FLAG_I        IN VARCHAR(1),
	P_REQUESTED_BY_I        IN VARCHAR(100),
	P_EVENT_ID_I            IN VARCHAR(100),
	P_EVENT_TYPE_I          IN VARCHAR(100),
	P_LIVEMODE_I            IN BOOLEAN,
	P_RESULT_CD_O           INOUT VARCHAR(30)
)
AS $$
DECLARE
	v_payment   RECORDS_DBO.PAYMENTS%ROWTYPE;
	v_refund    RECORDS_DBO.REFUNDS%ROWTYPE;
	v_item      RECORD;
	v_new_flag  VARCHAR(1);
	v_refunded  INTEGER;
	v_paid      INTEGER;
BEGIN
	IF P_STRIPE_REFUND_ID_I IS NULL OR P_PAYMENT_INTENT_ID_I IS NULL
	   OR P_AMOUNT_CENTS_I IS NULL OR P_STATUS_I IS NULL THEN
		RAISE EXCEPTION 'Input parameters cannot be null';
	END IF;

	SELECT * INTO v_payment
	  FROM RECORDS_DBO.PAYMENTS
	 WHERE PAYMENT_INTENT_ID = P_PAYMENT_INTENT_ID_I;

	IF NOT FOUND THEN
		IF P_EVENT_ID_I IS NOT NULL THEN
			CALL RECORDS_API_DBO.AIP_RECORD_STRIPE_EVENT(P_EVENT_ID_I, P_EVENT_TYPE_I, P_STRIPE_REFUND_ID_I,
				P_LIVEMODE_I, 'failed', 'Payment ' || P_PAYMENT_INTENT_ID_I || ' not found', v_new_flag);
		END IF;
		P_RESULT_CD_O := 'NOT_FOUND';
		RETURN;
	END IF;

	-- Lock the order first, like every other order procedure.
	PERFORM 1 FROM RECORDS_DBO.ORDERS WHERE ORDER_ID = v_payment.ORDER_ID FOR UPDATE;

	IF P_EVENT_ID_I IS NOT NULL THEN
		CALL RECORDS_API_DBO.AIP_RECORD_STRIPE_EVENT(P_EVENT_ID_I, P_EVENT_TYPE_I, P_STRIPE_REFUND_ID_I,
			P_LIVEMODE_I, 'processed', NULL, v_new_flag);
		IF v_new_flag = 'N' THEN
			P_RESULT_CD_O := 'DUPLICATE_EVENT';
			RETURN;
		END IF;
	END IF;

	-- Stripe events can arrive out of order, so a finished refund never goes back to pending.
	INSERT INTO RECORDS_DBO.REFUNDS AS r (
		STRIPE_REFUND_ID,
		PAYMENT_ID,
		AMOUNT_CENTS,
		REASON,
		STATUS,
		REQUESTED_BY,
		CREATE_ID,
		CREATE_TS
	) VALUES (
		P_STRIPE_REFUND_ID_I,
		v_payment.PAYMENT_ID,
		P_AMOUNT_CENTS_I,
		P_REASON_I,
		P_STATUS_I,
		P_REQUESTED_BY_I,
		CURRENT_USER,
		CURRENT_TIMESTAMP
	)
	ON CONFLICT (STRIPE_REFUND_ID) DO UPDATE
		SET STATUS = CASE WHEN r.STATUS IN ('failed', 'canceled') THEN r.STATUS
						  WHEN r.STATUS = 'succeeded' AND EXCLUDED.STATUS IN ('pending', 'requires_action') THEN r.STATUS
						  ELSE EXCLUDED.STATUS END,
			REASON = COALESCE(r.REASON, EXCLUDED.REASON),
			REQUESTED_BY = COALESCE(r.REQUESTED_BY, EXCLUDED.REQUESTED_BY),
			UPDATE_ID = CURRENT_USER,
			UPDATE_TS = CURRENT_TIMESTAMP
	RETURNING * INTO v_refund;

	IF P_ITEMS_I IS NOT NULL AND v_refund.ITEMS_APPLIED_TS IS NULL
	   AND v_refund.STATUS NOT IN ('failed', 'canceled') THEN
		-- Same lock order as AIP_CREATE_ORDER.
		FOR v_item IN
			SELECT i.ORDER_ITEM_ID AS REQUESTED_ID, i.QUANTITY,
				   oi.ORDER_ITEM_ID, oi.VARIANT_ID, oi.UNIT_ID, oi.SLOT_ID,
				   oi.QUANTITY - oi.REFUNDED_QUANTITY AS REFUNDABLE,
				   EXISTS (SELECT 1 FROM PRODUCT_DBO.INVENTORY_TRANSACTIONS t
							WHERE t.REFERENCE_TYPE = 'order_item'
							  AND t.REFERENCE_ID = oi.ORDER_ITEM_ID::TEXT
							  AND t.REASON = 'sale') AS WAS_SOLD
			  FROM (SELECT x.ORDER_ITEM_ID, SUM(x.QUANTITY)::INTEGER AS QUANTITY
					  FROM jsonb_to_recordset(P_ITEMS_I) AS x(ORDER_ITEM_ID BIGINT, QUANTITY INTEGER)
					 GROUP BY x.ORDER_ITEM_ID) i
			  LEFT JOIN RECORDS_DBO.ORDER_ITEMS oi ON oi.ORDER_ITEM_ID = i.ORDER_ITEM_ID
												  AND oi.ORDER_ID = v_payment.ORDER_ID
			 ORDER BY oi.SLOT_ID NULLS FIRST, oi.UNIT_ID NULLS FIRST, oi.VARIANT_ID
		LOOP
			IF v_item.ORDER_ITEM_ID IS NULL OR v_item.QUANTITY IS NULL
			   OR v_item.QUANTITY < 1 OR v_item.QUANTITY > v_item.REFUNDABLE THEN
				RAISE EXCEPTION 'Cannot refund quantity % of order item % (refundable: %)',
					v_item.QUANTITY, v_item.REQUESTED_ID, COALESCE(v_item.REFUNDABLE, 0);
			END IF;

			UPDATE RECORDS_DBO.ORDER_ITEMS
			SET REFUNDED_QUANTITY = REFUNDED_QUANTITY + v_item.QUANTITY,
				UPDATE_ID = CURRENT_USER,
				UPDATE_TS = CURRENT_TIMESTAMP
			WHERE ORDER_ITEM_ID = v_item.ORDER_ITEM_ID;

			IF v_item.SLOT_ID IS NOT NULL THEN
				UPDATE PRODUCT_DBO.BREAK_SLOTS s
				SET STATUS = 'refunded'
				WHERE s.SLOT_ID = v_item.SLOT_ID
				  AND s.ORDER_ID = v_payment.ORDER_ID
				  AND s.STATUS = 'sold';

				IF FOUND AND P_RESTOCK_FLAG_I = 'Y' THEN
					UPDATE PRODUCT_DBO.BREAK_SLOTS s
					SET STATUS = 'available',
						ORDER_ID = NULL,
						CUSTOMER_ID = NULL,
						SOLD_AT = NULL
					FROM PRODUCT_DBO.BREAKS b
					WHERE s.SLOT_ID = v_item.SLOT_ID
					  AND b.BREAK_ID = s.BREAK_ID
					  AND b.RANDOMIZED_AT IS NULL
					  AND b.STATUS IN ('draft', 'scheduled', 'filling');
				END IF;
			ELSIF P_RESTOCK_FLAG_I = 'Y' AND v_item.WAS_SOLD THEN
				IF v_item.UNIT_ID IS NOT NULL THEN
					UPDATE PRODUCT_DBO.INVENTORY_UNITS
					SET STATUS = 'available',
						ORDER_ID = NULL
					WHERE UNIT_ID = v_item.UNIT_ID
					  AND ORDER_ID = v_payment.ORDER_ID
					  AND STATUS IN ('sold', 'shipped');
				ELSE
					UPDATE PRODUCT_DBO.PRODUCT_VARIANTS
					SET QUANTITY_ON_HAND = QUANTITY_ON_HAND + v_item.QUANTITY
					WHERE VARIANT_ID = v_item.VARIANT_ID;
				END IF;

				IF NOT FOUND THEN
					RAISE EXCEPTION 'Order item % cannot be restocked', v_item.ORDER_ITEM_ID;
				END IF;

				INSERT INTO PRODUCT_DBO.INVENTORY_TRANSACTIONS (
					VARIANT_ID,
					UNIT_ID,
					DELTA,
					REASON,
					REFERENCE_TYPE,
					REFERENCE_ID,
					NOTE,
					CREATED_BY
				) VALUES (
					v_item.VARIANT_ID,
					v_item.UNIT_ID,
					v_item.QUANTITY,
					'return',
					'order_item',
					v_item.ORDER_ITEM_ID::TEXT,
					'Refund ' || P_STRIPE_REFUND_ID_I,
					COALESCE(P_REQUESTED_BY_I, 'system:stripe_webhook')
				);
			END IF;
		END LOOP;

		UPDATE RECORDS_DBO.REFUNDS
		SET RESTOCK_FLAG = COALESCE(P_RESTOCK_FLAG_I, 'N'),
			ITEMS_APPLIED_TS = CURRENT_TIMESTAMP
		WHERE REFUND_ID = v_refund.REFUND_ID;
	END IF;

	-- Recalculated from every refund, so failed refunds and repeat calls stay correct.
	SELECT COALESCE(SUM(r.AMOUNT_CENTS), 0)
	  INTO v_refunded
	  FROM RECORDS_DBO.REFUNDS r
	  JOIN RECORDS_DBO.PAYMENTS p ON p.PAYMENT_ID = r.PAYMENT_ID
	 WHERE p.ORDER_ID = v_payment.ORDER_ID
	   AND r.STATUS NOT IN ('failed', 'canceled');

	SELECT COALESCE(SUM(AMOUNT_CENTS), 0)
	  INTO v_paid
	  FROM RECORDS_DBO.PAYMENTS
	 WHERE ORDER_ID = v_payment.ORDER_ID
	   AND STATUS = 'paid';

	-- An order under review stays there until it is refunded in full.
	UPDATE RECORDS_DBO.ORDERS
	SET REFUNDED_CENTS = v_refunded,
		STATUS = CASE WHEN v_refunded >= v_paid THEN 'refunded'
					  WHEN STATUS = 'needs_review' THEN STATUS
					  WHEN v_refunded > 0 THEN 'partially_refunded'
					  ELSE 'paid' END,
		UPDATE_ID = CURRENT_USER,
		UPDATE_TS = CURRENT_TIMESTAMP
	WHERE ORDER_ID = v_payment.ORDER_ID;

	P_RESULT_CD_O := 'RECORDED';

	EXCEPTION WHEN OTHERS THEN
		RAISE EXCEPTION 'Error in AIP_RECORD_REFUND: %', SQLERRM USING ERRCODE = SQLSTATE;
END;
$$ LANGUAGE plpgsql;
