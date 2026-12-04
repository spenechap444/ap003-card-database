/*
 * PRODUCT_DBO.V_INVENTORY  (doc §4.7)
 * The single flat relation the admin grid, low-stock report and storefront
 * listings read from. Sealed boxes, graded slabs and hoodies all come back with
 * identical columns; the CARD_SETS -> PRODUCTS -> PRODUCT_VARIANTS -> INVENTORY_UNITS
 * structure underneath is invisible to the caller.
 *
 *  - PRICE_CENTS: variant price, else cheapest available unit (serial-priced variants)
 *  - QUANTITY_AVAILABLE: lot -> on_hand - reserved; serial -> count of available units
 *  - ALL_ATTRIBUTES: product || variant JSONB; variant keys win on collision
 *  - IS_ONE_OF_ONE computed here (a generated column cannot read PRINT_RUN across tables)
 */
CREATE OR REPLACE VIEW PRODUCT_DBO.V_INVENTORY AS
SELECT v.VARIANT_ID,
       v.SKU,
       p.PRODUCT_ID,
       p.SLUG,
       p.PRODUCT_TYPE,
       p.NAME,
       cs.SPORT,
       cs.SEASON,
       cs.BRAND                AS SET_BRAND,
       p.PLAYER_NAME,
       p.TEAM,
       p.CARD_NUMBER,
       p.IS_ROOKIE,
       v.PARALLEL,
       v.PRINT_RUN,
       (v.PRINT_RUN = 1)       AS IS_ONE_OF_ONE,
       v.SIZE,
       v.COLOR,
       v.TRACKING_MODE,
       COALESCE(v.PRICE_CENTS, u.MIN_PRICE_CENTS)  AS PRICE_CENTS,
       v.CURRENCY,
       CASE v.TRACKING_MODE
            WHEN 'lot' THEN v.QUANTITY_AVAILABLE
            ELSE COALESCE(u.AVAILABLE_UNITS, 0)
       END                     AS QUANTITY_AVAILABLE,
       CASE v.TRACKING_MODE
            WHEN 'lot' THEN v.QUANTITY_AVAILABLE <= v.REORDER_POINT
            ELSE FALSE
       END                     AS NEEDS_REORDER,
       p.ATTRIBUTES || v.ATTRIBUTES  AS ALL_ATTRIBUTES,
       (v.IS_ACTIVE AND p.IS_ACTIVE) AS SELLABLE
  FROM PRODUCT_DBO.PRODUCT_VARIANTS v
  JOIN PRODUCT_DBO.PRODUCTS p ON p.PRODUCT_ID = v.PRODUCT_ID
  LEFT JOIN PRODUCT_DBO.CARD_SETS cs ON cs.SET_ID = p.SET_ID
  LEFT JOIN LATERAL (
        SELECT COUNT(*)            AS AVAILABLE_UNITS,
               MIN(iu.PRICE_CENTS) AS MIN_PRICE_CENTS
          FROM PRODUCT_DBO.INVENTORY_UNITS iu
         WHERE iu.VARIANT_ID = v.VARIANT_ID
           AND iu.STATUS = 'available'
  ) u ON v.TRACKING_MODE = 'serial';

GRANT SELECT ON PRODUCT_DBO.V_INVENTORY TO APPUSER;
