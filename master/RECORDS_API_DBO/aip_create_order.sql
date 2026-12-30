-- Prices the cart, holds the stock and writes the order, all or nothing.
-- Prices always come from the database, never from the caller.
--
-- P_ITEMS_I: JSON array, each entry naming exactly one of variant_id, unit_id or slot_id:
--   [{"variant_id": 12, "quantity": 2}, {"unit_id": 90}, {"slot_id": 7}]
--
-- P_RESULT_CD_O:
--   CREATED               order written, stock held until P_RESERVED_UNTIL_O
--   DUPLICATE_REQUEST     same P_CLIENT_REQUEST_ID_I as before; returns that order
--   PENDING_ORDER_EXISTS  the account has another open checkout; returns that order
--   UNAVAILABLE           something is sold out or not for sale; nothing was held
--   INVALID_ITEMS         the item list is malformed; nothing was held
CREATE OR REPLACE PROCEDURE RECORDS_API_DBO.AIP_CREATE_ORDER (
	P_ACCOUNT_ID_I          IN VARCHAR(300),
	P_EMAIL_I               IN VARCHAR(100),
	P_CLIENT_REQUEST_ID_I   IN VARCHAR(100),
	P_ITEMS_I               IN JSONB,
	P_HOLD_MINUTES_I        IN INTEGER,
	P_LIVEMODE_I            IN BOOLEAN,
	P_RESULT_CD_O           INOUT VARCHAR(30),
	P_RESULT_MSG_O          INOUT TEXT,
	P_ORDER_NUMBER_O        INOUT VARCHAR(20),
	P_SUBTOTAL_CENTS_O      INOUT INTEGER,
	P_CURRENCY_O            INOUT VARCHAR(3),
	P_RESERVED_UNTIL_O      INOUT TIMESTAMPTZ,
	P_STRIPE_CUSTOMER_ID_O  INOUT VARCHAR(100)
)
AS $$
DECLARE
	v_order_id  BIGINT;
	v_item      RECORD;
	v_line      RECORD;
	v_subtotal  BIGINT := 0;
	v_currency  VARCHAR(3);
BEGIN
	IF P_ACCOUNT_ID_I IS NULL OR P_EMAIL_I IS NULL OR P_CLIENT_REQUEST_ID_I IS NULL
	   OR P_ITEMS_I IS NULL OR P_HOLD_MINUTES_I IS NULL OR P_LIVEMODE_I IS NULL THEN
		RAISE EXCEPTION 'Input parameters cannot be null';
	END IF;

	P_RESULT_CD_O := NULL;
	P_RESULT_MSG_O := NULL;
	P_ORDER_NUMBER_O := NULL;
	P_SUBTOTAL_CENTS_O := NULL;
	P_CURRENCY_O := NULL;
	P_RESERVED_UNTIL_O := NULL;
	P_STRIPE_CUSTOMER_ID_O := NULL;

	-- Lock the account so two checkouts from the same customer run one at a time.
	PERFORM 1 FROM ACCOUNT_DBO.USERS WHERE ACCOUNT_ID = P_ACCOUNT_ID_I FOR NO KEY UPDATE;
	IF NOT FOUND THEN
		RAISE EXCEPTION 'Account not found';
	END IF;

	SELECT STRIPE_CUSTOMER_ID
	  INTO P_STRIPE_CUSTOMER_ID_O
	  FROM ACCOUNT_DBO.STRIPE_CUSTOMERS
	 WHERE ACCOUNT_ID = P_ACCOUNT_ID_I
	   AND LIVEMODE = P_LIVEMODE_I;

	-- A repeat of the same request wins over any other open checkout.
	SELECT CASE WHEN CLIENT_REQUEST_ID = P_CLIENT_REQUEST_ID_I
				THEN 'DUPLICATE_REQUEST' ELSE 'PENDING_ORDER_EXISTS' END,
		   'Existing order is ' || STATUS,
		   ORDER_NUMBER,
		   SUBTOTAL_CENTS,
		   CURRENCY,
		   RESERVED_UNTIL
	  INTO P_RESULT_CD_O, P_RESULT_MSG_O, P_ORDER_NUMBER_O,
		   P_SUBTOTAL_CENTS_O, P_CURRENCY_O, P_RESERVED_UNTIL_O
	  FROM RECORDS_DBO.ORDERS
	 WHERE ACCOUNT_ID = P_ACCOUNT_ID_I
	   AND (CLIENT_REQUEST_ID = P_CLIENT_REQUEST_ID_I OR STATUS = 'pending_payment')
	 ORDER BY (CLIENT_REQUEST_ID = P_CLIENT_REQUEST_ID_I) DESC
	 LIMIT 1;
	IF FOUND THEN
		RETURN;
	END IF;

	IF P_HOLD_MINUTES_I <= 0 THEN
		RAISE EXCEPTION 'Hold minutes must be positive (got %)', P_HOLD_MINUTES_I;
	END IF;

	IF jsonb_typeof(P_ITEMS_I) <> 'array' OR P_ITEMS_I = '[]'::JSONB THEN
		P_RESULT_CD_O := 'INVALID_ITEMS';
		P_RESULT_MSG_O := 'The item list is empty or not a list';
		RETURN;
	END IF;

	-- Inner block: leaving it through BB001 or BB002 undoes every hold made inside it.
	BEGIN
		INSERT INTO RECORDS_DBO.ORDERS (
			ACCOUNT_ID,
			EMAIL,
			CLIENT_REQUEST_ID,
			RESERVED_UNTIL,
			CREATE_ID,
			CREATE_TS
		) VALUES (
			P_ACCOUNT_ID_I,
			P_EMAIL_I,
			P_CLIENT_REQUEST_ID_I,
			CURRENT_TIMESTAMP + make_interval(mins => P_HOLD_MINUTES_I),
			CURRENT_USER,
			CURRENT_TIMESTAMP
		)
		RETURNING ORDER_ID, ORDER_NUMBER, RESERVED_UNTIL
			 INTO v_order_id, P_ORDER_NUMBER_O, P_RESERVED_UNTIL_O;

		-- Fixed order (lots, units, slots, each by ID) so two checkouts can't deadlock.
		FOR v_item IN
			SELECT i.VARIANT_ID,
				   i.UNIT_ID,
				   i.SLOT_ID,
				   SUM(COALESCE(i.QUANTITY, 1)) AS QUANTITY,
				   MIN(COALESCE(i.QUANTITY, 1)) AS MIN_QUANTITY
			  FROM jsonb_to_recordset(P_ITEMS_I)
				   AS i(VARIANT_ID BIGINT, UNIT_ID BIGINT, SLOT_ID BIGINT, QUANTITY INTEGER)
			 GROUP BY i.VARIANT_ID, i.UNIT_ID, i.SLOT_ID
			 ORDER BY i.SLOT_ID NULLS FIRST, i.UNIT_ID NULLS FIRST, i.VARIANT_ID
		LOOP
			IF num_nonnulls(v_item.VARIANT_ID, v_item.UNIT_ID, v_item.SLOT_ID) <> 1
			   OR v_item.MIN_QUANTITY < 1
			   OR (v_item.VARIANT_ID IS NULL AND v_item.QUANTITY <> 1) THEN
				RAISE EXCEPTION 'Each item needs one of variant_id, unit_id or slot_id and a valid quantity'
					USING ERRCODE = 'BB002';
			END IF;

			IF v_item.VARIANT_ID IS NOT NULL THEN
				UPDATE PRODUCT_DBO.PRODUCT_VARIANTS v
				SET QUANTITY_RESERVED = v.QUANTITY_RESERVED + v_item.QUANTITY
				FROM PRODUCT_DBO.PRODUCTS p
				WHERE v.VARIANT_ID = v_item.VARIANT_ID
				  AND p.PRODUCT_ID = v.PRODUCT_ID
				  AND v.TRACKING_MODE = 'lot'
				  AND v.IS_ACTIVE
				  AND p.IS_ACTIVE
				  AND v.QUANTITY_ON_HAND - v.QUANTITY_RESERVED >= v_item.QUANTITY
				RETURNING v.VARIANT_ID, v.SKU, v.PRICE_CENTS, v.CURRENCY,
						  CONCAT_WS(' - ', p.NAME, v.PARALLEL, v.SIZE, v.COLOR) AS DESCRIPTION
					 INTO v_line;
			ELSIF v_item.UNIT_ID IS NOT NULL THEN
				UPDATE PRODUCT_DBO.INVENTORY_UNITS u
				SET STATUS = 'reserved',
					RESERVED_UNTIL = P_RESERVED_UNTIL_O,
					ORDER_ID = v_order_id
				FROM PRODUCT_DBO.PRODUCT_VARIANTS v
				JOIN PRODUCT_DBO.PRODUCTS p ON p.PRODUCT_ID = v.PRODUCT_ID
				WHERE u.UNIT_ID = v_item.UNIT_ID
				  AND v.VARIANT_ID = u.VARIANT_ID
				  AND u.STATUS = 'available'
				  AND v.IS_ACTIVE
				  AND p.IS_ACTIVE
				  AND COALESCE(u.PRICE_CENTS, v.PRICE_CENTS) > 0
				RETURNING v.VARIANT_ID, v.SKU, COALESCE(u.PRICE_CENTS, v.PRICE_CENTS) AS PRICE_CENTS, v.CURRENCY,
						  CONCAT_WS(' - ', p.NAME, v.PARALLEL, u.SERIAL_NUMBER, u.GRADER || ' ' || u.GRADE) AS DESCRIPTION
					 INTO v_line;
			ELSE
				UPDATE PRODUCT_DBO.BREAK_SLOTS s
				SET STATUS = 'reserved',
					RESERVED_UNTIL = P_RESERVED_UNTIL_O,
					ORDER_ID = v_order_id,
					CUSTOMER_ID = P_ACCOUNT_ID_I
				FROM PRODUCT_DBO.BREAKS b
				WHERE s.SLOT_ID = v_item.SLOT_ID
				  AND b.BREAK_ID = s.BREAK_ID
				  AND s.STATUS = 'available'
				  AND b.STATUS = 'filling'
				RETURNING NULL::BIGINT AS VARIANT_ID, NULL::TEXT AS SKU, s.PRICE_CENTS, s.CURRENCY,
						  b.TITLE || ' - ' || s.LABEL AS DESCRIPTION
					 INTO v_line;
			END IF;

			IF NOT FOUND THEN
				RAISE EXCEPTION 'No longer available: % %',
					CASE WHEN v_item.VARIANT_ID IS NOT NULL THEN 'variant_id'
						 WHEN v_item.UNIT_ID IS NOT NULL THEN 'unit_id'
						 ELSE 'slot_id' END,
					COALESCE(v_item.VARIANT_ID, v_item.UNIT_ID, v_item.SLOT_ID)
					USING ERRCODE = 'BB001';
			END IF;

			v_currency := COALESCE(v_currency, v_line.CURRENCY);
			IF v_line.CURRENCY <> v_currency THEN
				RAISE EXCEPTION 'All items must use the same currency' USING ERRCODE = 'BB002';
			END IF;

			INSERT INTO RECORDS_DBO.ORDER_ITEMS (
				ORDER_ID,
				VARIANT_ID,
				UNIT_ID,
				SLOT_ID,
				SKU,
				DESCRIPTION,
				QUANTITY,
				UNIT_PRICE_CENTS,
				CREATE_ID,
				CREATE_TS
			) VALUES (
				v_order_id,
				v_line.VARIANT_ID,
				v_item.UNIT_ID,
				v_item.SLOT_ID,
				v_line.SKU,
				v_line.DESCRIPTION,
				v_item.QUANTITY,
				v_line.PRICE_CENTS,
				CURRENT_USER,
				CURRENT_TIMESTAMP
			);

			v_subtotal := v_subtotal + v_line.PRICE_CENTS::BIGINT * v_item.QUANTITY;
		END LOOP;

		IF v_subtotal <= 0 THEN
			RAISE EXCEPTION 'The order total must be more than zero' USING ERRCODE = 'BB002';
		END IF;

		UPDATE RECORDS_DBO.ORDERS
		SET SUBTOTAL_CENTS = v_subtotal,
			TOTAL_CENTS = v_subtotal,
			CURRENCY = v_currency
		WHERE ORDER_ID = v_order_id;

		P_RESULT_CD_O := 'CREATED';
		P_SUBTOTAL_CENTS_O := v_subtotal;
		P_CURRENCY_O := v_currency;

		EXCEPTION
			WHEN SQLSTATE 'BB001' OR SQLSTATE 'BB002' THEN
				P_RESULT_CD_O := CASE SQLSTATE WHEN 'BB001' THEN 'UNAVAILABLE' ELSE 'INVALID_ITEMS' END;
				P_RESULT_MSG_O := SQLERRM;
				P_ORDER_NUMBER_O := NULL;
				P_RESERVED_UNTIL_O := NULL;
	END;

	EXCEPTION WHEN OTHERS THEN
		RAISE EXCEPTION 'Error in AIP_CREATE_ORDER: %', SQLERRM USING ERRCODE = SQLSTATE;
END;
$$ LANGUAGE plpgsql;
