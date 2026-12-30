-- Everything a customer can buy right now: one row per lot variant in stock and
-- one row per available serial unit. Break slots are not included.
-- Reads the tables rather than V_INVENTORY, because the view shows one price per
-- variant and each graded card has its own (unit price first, then variant price).
CREATE OR REPLACE FUNCTION PRODUCT_API_DBO.AIP_FETCH_SHOP_ITEMS (
	P_PRODUCT_TYPE_I    IN VARCHAR,
	P_SPORT_I           IN VARCHAR,
	P_SEARCH_I          IN VARCHAR,
	P_LIMIT_I           IN INTEGER,
	P_OFFSET_I          IN INTEGER
)
RETURNS TABLE ( P_VARIANT_ID_O          BIGINT,
				P_UNIT_ID_O             BIGINT, --NULL for lot items
				P_PRODUCT_ID_O          BIGINT,
				P_SLUG_O                TEXT,
				P_SKU_O                 TEXT,
				P_NAME_O                TEXT,
				P_DESCRIPTION_O         TEXT,
				P_PRODUCT_TYPE_O        TEXT,
				P_SPORT_O               TEXT,
				P_SEASON_O              TEXT,
				P_SET_BRAND_O           TEXT,
				P_ATTRIBUTES_O          JSONB,
				P_SERIAL_NUMBER_O       TEXT,
				P_GRADER_O              TEXT,
				P_GRADE_O               NUMERIC,
				P_CERT_NUMBER_O         TEXT,
				P_CONDITION_O           TEXT,
				P_PRICE_CENTS_O         INTEGER,
				P_COMPARE_AT_CENTS_O    INTEGER,
				P_CURRENCY_O            TEXT,
				P_QUANTITY_AVAILABLE_O  INTEGER )
AS $$
BEGIN
	RETURN QUERY
	SELECT
		v.VARIANT_ID,
		u.UNIT_ID,
		p.PRODUCT_ID,
		p.SLUG,
		v.SKU,
		p.NAME,
		p.DESCRIPTION,
		p.PRODUCT_TYPE,
		cs.SPORT,
		cs.SEASON,
		cs.BRAND,
		p.ATTRIBUTES || v.ATTRIBUTES,
		u.SERIAL_NUMBER,
		u.GRADER,
		u.GRADE,
		u.CERT_NUMBER,
		u.CONDITION,
		COALESCE(u.PRICE_CENTS, v.PRICE_CENTS),
		v.COMPARE_AT_CENTS,
		v.CURRENCY::TEXT,
		CASE WHEN v.TRACKING_MODE = 'lot' THEN v.QUANTITY_AVAILABLE ELSE 1 END
	FROM PRODUCT_DBO.PRODUCT_VARIANTS v
	JOIN PRODUCT_DBO.PRODUCTS p ON p.PRODUCT_ID = v.PRODUCT_ID
	LEFT JOIN PRODUCT_DBO.CARD_SETS cs ON cs.SET_ID = p.SET_ID
	LEFT JOIN PRODUCT_DBO.INVENTORY_UNITS u ON u.VARIANT_ID = v.VARIANT_ID
										   AND u.STATUS = 'available'
	WHERE v.IS_ACTIVE
	  AND p.IS_ACTIVE
	  AND ((v.TRACKING_MODE = 'lot' AND v.QUANTITY_AVAILABLE > 0)
		   OR (v.TRACKING_MODE = 'serial' AND u.UNIT_ID IS NOT NULL))
	  AND COALESCE(u.PRICE_CENTS, v.PRICE_CENTS) > 0
	  AND p.PRODUCT_TYPE = COALESCE(P_PRODUCT_TYPE_I, p.PRODUCT_TYPE)
	  AND (P_SPORT_I IS NULL OR cs.SPORT = P_SPORT_I)
	  AND (P_SEARCH_I IS NULL
		   OR p.NAME ILIKE '%' || P_SEARCH_I || '%'
		   OR p.PLAYER_NAME ILIKE '%' || P_SEARCH_I || '%')
	ORDER BY p.CREATE_TS DESC, v.VARIANT_ID, u.UNIT_ID
	LIMIT COALESCE(P_LIMIT_I, 50)
	OFFSET COALESCE(P_OFFSET_I, 0);

	EXCEPTION WHEN OTHERS THEN
		RAISE EXCEPTION 'Error in function AIP_FETCH_SHOP_ITEMS: %', SQLERRM USING ERRCODE = SQLSTATE;
END;
$$ LANGUAGE plpgsql;
