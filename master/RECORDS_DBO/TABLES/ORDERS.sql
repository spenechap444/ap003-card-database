-- One row per checkout. A pending_payment order IS the stock hold: its items say
-- what is held and RESERVED_UNTIL says until when.
-- Requires PostgreSQL 13+ (gen_random_uuid) and ACCOUNT_DBO.USERS.
CREATE TABLE IF NOT EXISTS RECORDS_DBO.ORDERS (
    ORDER_ID            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ORDER_NUMBER        VARCHAR(20) NOT NULL DEFAULT 'BB-' || UPPER(SUBSTR(REPLACE(gen_random_uuid()::TEXT, '-', ''), 1, 10)), --public, sent to Stripe
    ACCOUNT_ID          VARCHAR(300) REFERENCES ACCOUNT_DBO.USERS (ACCOUNT_ID), --nullable so guest checkout can be added later
    EMAIL               VARCHAR(100) NOT NULL,
    CLIENT_REQUEST_ID   VARCHAR(100) NOT NULL, --requestId from the checkout request, so a double click makes one order
    STATUS              VARCHAR(20) NOT NULL DEFAULT 'pending_payment',
    FULFILLMENT_STATUS  VARCHAR(20) NOT NULL DEFAULT 'unfulfilled',
    REVIEW_REASON       VARCHAR(300), --why STATUS is needs_review
    CURRENCY            CHAR(3) NOT NULL DEFAULT 'USD',
    SUBTOTAL_CENTS      INTEGER NOT NULL DEFAULT 0,
    SHIPPING_CENTS      INTEGER NOT NULL DEFAULT 0,
    TAX_CENTS           INTEGER NOT NULL DEFAULT 0,
    TOTAL_CENTS         INTEGER NOT NULL DEFAULT 0,
    REFUNDED_CENTS      INTEGER NOT NULL DEFAULT 0,
    RESERVED_UNTIL      TIMESTAMPTZ,
    PAID_AT             TIMESTAMPTZ,
    SHIP_NAME           VARCHAR(100),
    SHIP_ADDRESS_LINE1  VARCHAR(300),
    SHIP_ADDRESS_LINE2  VARCHAR(300),
    SHIP_CITY           VARCHAR(100),
    SHIP_STATE_CD       VARCHAR(50),
    SHIP_POSTAL_CD      VARCHAR(20), --text: Connecticut and Rhode Island ZIPs start with 0
    SHIP_COUNTRY_CD     VARCHAR(2),
    CREATE_ID           VARCHAR(30) NOT NULL,
    CREATE_TS           TIMESTAMPTZ NOT NULL,
    UPDATE_ID           VARCHAR(30),
    UPDATE_TS           TIMESTAMPTZ,

    CONSTRAINT UQ_ORDERS_NUMBER UNIQUE (ORDER_NUMBER),
    CONSTRAINT UQ_ORDERS_REQUEST UNIQUE (ACCOUNT_ID, CLIENT_REQUEST_ID),
    CONSTRAINT CK_ORDERS_STATUS CHECK (STATUS IN (
        'pending_payment','paid','expired','cancelled',
        'partially_refunded','refunded','needs_review')),
    CONSTRAINT CK_ORDERS_FULFILLMENT CHECK (FULFILLMENT_STATUS IN ('unfulfilled','shipped','delivered')),
    CONSTRAINT CK_ORDERS_AMOUNTS CHECK (SUBTOTAL_CENTS >= 0 AND SHIPPING_CENTS >= 0 AND TAX_CENTS >= 0
                                        AND TOTAL_CENTS >= 0 AND REFUNDED_CENTS >= 0),
    CONSTRAINT CK_ORDERS_PENDING_HAS_EXPIRY CHECK (STATUS <> 'pending_payment' OR RESERVED_UNTIL IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS IX_ORDERS_ACCOUNT ON RECORDS_DBO.ORDERS (ACCOUNT_ID, CREATE_TS DESC);
CREATE INDEX IF NOT EXISTS IX_ORDERS_EXPIRY  ON RECORDS_DBO.ORDERS (RESERVED_UNTIL) WHERE STATUS = 'pending_payment';
-- One open checkout per account, so nobody can lock up the stock.
CREATE UNIQUE INDEX IF NOT EXISTS UX_ORDERS_ONE_PENDING ON RECORDS_DBO.ORDERS (ACCOUNT_ID) WHERE STATUS = 'pending_payment';

-- No DELETE: orders are financial records.
GRANT INSERT, UPDATE, SELECT ON RECORDS_DBO.ORDERS TO APPUSER;
