-- Customer credit (sell now, pay later) for retail.
-- Balance owed = SUM(charge) - SUM(payment) - SUM(write_off).
-- credit_limit 0 means the customer cannot buy on credit.
ALTER TABLE customers
  ADD COLUMN IF NOT EXISTS credit_limit NUMERIC(14,2) NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS customer_ledger (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  business_id UUID NOT NULL,
  customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
  sale_id UUID,
  entry_type TEXT NOT NULL CHECK (entry_type IN ('charge', 'payment', 'write_off')),
  amount NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  method TEXT,
  note TEXT,
  due_date DATE,
  created_by UUID,
  created_by_name TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_customer_ledger_customer
  ON customer_ledger (business_id, customer_id, created_at);
-- One credit charge per sale, so a retried or re-synced sale cannot double-charge.
CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_ledger_sale_charge
  ON customer_ledger (sale_id) WHERE entry_type = 'charge' AND sale_id IS NOT NULL;
