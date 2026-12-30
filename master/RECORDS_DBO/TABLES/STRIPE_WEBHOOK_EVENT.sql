-- Stripe can deliver an event more than once; EVENT_ID makes a repeat a no-op.
-- The event body is not stored because it holds customer names and addresses.
CREATE TABLE IF NOT EXISTS RECORDS_DBO.STRIPE_WEBHOOK_EVENT (
    EVENT_ID        VARCHAR(100) PRIMARY KEY, --Stripe evt_..., unique per event
    EVENT_TYPE      VARCHAR(100) NOT NULL, --checkout.session.completed
    OBJECT_ID       VARCHAR(300), --the session, refund or dispute the event is about
    STATUS          VARCHAR(20) NOT NULL, --processed, ignored, failed
    ATTEMPTS        INTEGER NOT NULL DEFAULT 1,
    LAST_ERROR      TEXT,
    LIVEMODE        BOOLEAN NOT NULL,
    RECEIVED_TS     TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PROCESSED_TS    TIMESTAMPTZ,

    CONSTRAINT CK_STRIPE_EVENT_STATUS CHECK (STATUS IN ('processed','ignored','failed'))
);

CREATE INDEX IF NOT EXISTS IX_STRIPE_EVENT_FAILED ON RECORDS_DBO.STRIPE_WEBHOOK_EVENT (RECEIVED_TS) WHERE STATUS = 'failed';

GRANT INSERT, UPDATE, SELECT ON RECORDS_DBO.STRIPE_WEBHOOK_EVENT TO APPUSER;
