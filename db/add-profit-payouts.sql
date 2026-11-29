BEGIN;

CREATE TABLE IF NOT EXISTS public.profit_payouts (
  id                UUID PRIMARY KEY,
  paid_on           DATE NOT NULL,
  rishab_amount_inr NUMERIC(14,2) NOT NULL CHECK (rishab_amount_inr BETWEEN 0 AND 999999999999.99),
  aarti_amount_inr  NUMERIC(14,2) NOT NULL CHECK (aarti_amount_inr BETWEEN 0 AND 999999999999.99),
  notes             TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (rishab_amount_inr > 0 OR aarti_amount_inr > 0)
);

ALTER TABLE public.profit_payouts ENABLE ROW LEVEL SECURITY;

COMMIT;
