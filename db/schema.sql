-- =====================================================================
-- AlgoAura Business OS — Database Schema (PostgreSQL / Supabase)
-- Run the whole file once in the Supabase SQL Editor.
--
-- Key decisions baked in:
--  * Single-operator business management app (no account system)
--  * Multi-currency: default INR (+ USD, CAD, AUD), editable in Settings
--  * Manual exchange rates; the rate is SAVED on every money record
--    (auto-filled by a trigger when omitted) so old totals never change
--  * No invoice module: Finance = detailed payments ledger
--  * Payments are allocated to services manually, validated in the DB
--  * Deal services copy into projects automatically
--  * Renewals for recurring services (hosting, domain, retainers)
--  * Permanent client delete cascades to everything linked to the client
--  * RLS enabled everywhere (deny-all). The Next.js SERVER uses the
--    service-role key; never expose that key to the browser.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Helper functions
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END $$ LANGUAGE plpgsql;

-- Fills exchange_rate from the currencies table when the app omits it.
CREATE OR REPLACE FUNCTION fill_exchange_rate() RETURNS trigger AS $$
BEGIN
  IF NEW.exchange_rate IS NULL THEN
    SELECT rate_to_inr INTO NEW.exchange_rate FROM currencies WHERE code = NEW.currency;
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;

-- ---------------------------------------------------------------------
-- 1. Core business data
-- ---------------------------------------------------------------------
-- Settings: currencies, configurable lists, app settings
-- ---------------------------------------------------------------------
CREATE TABLE currencies (
  code        CHAR(3) PRIMARY KEY,                   -- ISO code, e.g. INR
  name        VARCHAR(60) NOT NULL,
  symbol      VARCHAR(8)  NOT NULL,
  rate_to_inr NUMERIC(18,6) NOT NULL CHECK (rate_to_inr > 0),  -- 1 unit = X INR
  is_default  BOOLEAN NOT NULL DEFAULT false,
  is_active   BOOLEAN NOT NULL DEFAULT true,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX one_default_currency ON currencies(is_default) WHERE is_default;

CREATE TABLE currency_rate_history (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  currency    CHAR(3) NOT NULL REFERENCES currencies(code) ON DELETE CASCADE,
  rate_to_inr NUMERIC(18,6) NOT NULL,
  changed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  changed_by  UUID
);

CREATE OR REPLACE FUNCTION log_currency_rate() RETURNS trigger AS $$
BEGIN
  IF TG_OP = 'INSERT' OR NEW.rate_to_inr IS DISTINCT FROM OLD.rate_to_inr THEN
    INSERT INTO currency_rate_history(currency, rate_to_inr) VALUES (NEW.code, NEW.rate_to_inr);
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_currency_rate_log AFTER INSERT OR UPDATE OF rate_to_inr ON currencies
  FOR EACH ROW EXECUTE FUNCTION log_currency_rate();

-- One table for every dropdown list that must be editable in Settings
CREATE TABLE config_options (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  group_key  VARCHAR(40) NOT NULL,   -- client_type | acquisition_source | expense_category | credential_category | service_category
  label      VARCHAR(100) NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active  BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (group_key, label)
);

CREATE TABLE app_settings (
  key        VARCHAR(80) PRIMARY KEY,
  value      JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------
-- 3. Clients
-- ---------------------------------------------------------------------
CREATE TABLE clients (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_name        VARCHAR(200) NOT NULL,
  client_type        VARCHAR(50),
  industry           VARCHAR(150),
  company_name       VARCHAR(200),
  website            TEXT,
  email              VARCHAR(255),
  phone              VARCHAR(30),
  country            VARCHAR(100),
  state              VARCHAR(100),
  city               VARCHAR(100),
  address            TEXT,
  acquisition_source VARCHAR(100),
  description        TEXT,
  notes              TEXT,
  status             VARCHAR(30) NOT NULL DEFAULT 'active',
  created_by         UUID,
  is_archived        BOOLEAN NOT NULL DEFAULT false,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_clients_name ON clients(client_name);
CREATE INDEX idx_clients_archived ON clients(is_archived);

CREATE TABLE client_contacts (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id   UUID NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
  name        VARCHAR(150) NOT NULL,
  designation VARCHAR(100),
  email       VARCHAR(255),
  phone       VARCHAR(30),
  is_primary  BOOLEAN NOT NULL DEFAULT false,
  notes       TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_contacts_client ON client_contacts(client_id);

CREATE TABLE client_requirements (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id        UUID NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
  title            VARCHAR(200) NOT NULL,
  description      TEXT,
  requirement_type VARCHAR(50),
  status           VARCHAR(30) NOT NULL DEFAULT 'open',
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_requirements_client ON client_requirements(client_id);

-- ---------------------------------------------------------------------
-- 4. Services catalogue
-- ---------------------------------------------------------------------
CREATE TABLE services (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  service_name     VARCHAR(150) NOT NULL UNIQUE,
  category         VARCHAR(100),
  description      TEXT,
  default_price    NUMERIC(14,2),
  default_currency CHAR(3) NOT NULL DEFAULT 'INR' REFERENCES currencies(code),
  default_duration INTEGER,
  duration_unit    VARCHAR(20) CHECK (duration_unit IN ('days','weeks','months','years')),
  status           VARCHAR(20) NOT NULL DEFAULT 'active' CHECK (status IN ('active','archived')),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------
-- 5. Deals & bundles
-- ---------------------------------------------------------------------
CREATE TABLE deals (
  id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id             UUID NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
  deal_name             VARCHAR(200) NOT NULL,
  initial_quoted_amount NUMERIC(14,2),
  negotiated_amount     NUMERIC(14,2),
  currency              CHAR(3) NOT NULL DEFAULT 'INR' REFERENCES currencies(code),
  exchange_rate         NUMERIC(18,6) NOT NULL,
  negotiated_amount_inr NUMERIC(14,2) GENERATED ALWAYS AS (ROUND(COALESCE(negotiated_amount,0) * exchange_rate, 2)) STORED,
  status                VARCHAR(30) NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','negotiation','won','lost','merged')),
  merged_into_deal_id   UUID REFERENCES deals(id) ON DELETE SET NULL,
  deal_date             DATE NOT NULL DEFAULT CURRENT_DATE,
  notes                 TEXT,
  created_by            UUID,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_deals_client ON deals(client_id);
CREATE INDEX idx_deals_status ON deals(status);

CREATE TABLE deal_services (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  deal_id          UUID NOT NULL REFERENCES deals(id) ON DELETE CASCADE,
  service_id       UUID NOT NULL REFERENCES services(id),
  individual_price NUMERIC(14,2) NOT NULL DEFAULT 0,
  origin_deal_id   UUID,                             -- set when moved by a merge (preserves history)
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_deal_services_deal ON deal_services(deal_id);

CREATE TABLE deal_merge_history (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  target_deal_id UUID NOT NULL REFERENCES deals(id) ON DELETE CASCADE,
  source_deal_id UUID NOT NULL,
  merged_by      UUID,
  snapshot       JSONB,                              -- full copy of source deal + its services before merging
  merged_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------
-- 6. Projects
-- ---------------------------------------------------------------------
CREATE TABLE projects (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id     UUID NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
  deal_id       UUID REFERENCES deals(id) ON DELETE SET NULL,
  project_name  VARCHAR(200) NOT NULL,
  description   TEXT,
  status        VARCHAR(30) NOT NULL DEFAULT 'upcoming'
                CHECK (status IN ('upcoming','on_board','in_progress','on_hold','completed')),
  status_locked BOOLEAN NOT NULL DEFAULT false,      -- admin override: automation will not touch the status
  priority      VARCHAR(20) NOT NULL DEFAULT 'medium' CHECK (priority IN ('low','medium','high','urgent')),
  start_date    DATE,
  deadline      DATE,
  completed_at  TIMESTAMPTZ,
  notes         TEXT,
  created_by    UUID,
  is_archived   BOOLEAN NOT NULL DEFAULT false,      -- cancelled projects are archived
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_projects_client ON projects(client_id);
CREATE INDEX idx_projects_status ON projects(status);
CREATE INDEX idx_projects_deadline ON projects(deadline);

CREATE TABLE project_services (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id       UUID NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  service_id       UUID NOT NULL REFERENCES services(id),
  status           VARCHAR(30) NOT NULL DEFAULT 'upcoming'
                   CHECK (status IN ('upcoming','in_progress','on_hold','completed')),
  agreed_price     NUMERIC(14,2) NOT NULL DEFAULT 0,
  currency         CHAR(3) NOT NULL DEFAULT 'INR' REFERENCES currencies(code),
  exchange_rate    NUMERIC(18,6) NOT NULL,
  agreed_price_inr NUMERIC(14,2) GENERATED ALWAYS AS (ROUND(agreed_price * exchange_rate, 2)) STORED,
  start_date       DATE,
  end_date         DATE,
  renewal_date     DATE,                             -- hosting / domain / retainers
  renewal_repeat   VARCHAR(10) NOT NULL DEFAULT 'none' CHECK (renewal_repeat IN ('none','monthly','yearly')),
  started_at       TIMESTAMPTZ,
  completed_at     TIMESTAMPTZ,
  notes            TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_ps_project ON project_services(project_id);
CREATE INDEX idx_ps_service ON project_services(service_id);
CREATE INDEX idx_ps_status ON project_services(status);
CREATE INDEX idx_ps_renewal ON project_services(renewal_date);

CREATE TABLE service_renewals (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  project_service_id UUID NOT NULL REFERENCES project_services(id) ON DELETE CASCADE,
  previous_date      DATE,
  new_date           DATE NOT NULL,
  payment_id         UUID,                           -- optional link to the renewal payment
  notes              TEXT,
  renewed_by         UUID,
  renewed_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_renewals_ps ON service_renewals(project_service_id);

-- History of every status change; source = manual | system
CREATE TABLE status_history (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  entity_type VARCHAR(30) NOT NULL,                  -- project | project_service | deal
  entity_id   UUID NOT NULL,
  old_status  VARCHAR(30),
  new_status  VARCHAR(30) NOT NULL,
  source      VARCHAR(10) NOT NULL DEFAULT 'manual' CHECK (source IN ('manual','system')),
  changed_by  UUID,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_status_history_entity ON status_history(entity_type, entity_id);

-- ---------------------------------------------------------------------
-- 7. Tasks & milestones (project-level, service-level or standalone)
-- ---------------------------------------------------------------------
CREATE TABLE tasks (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id          UUID REFERENCES clients(id) ON DELETE CASCADE,
  project_id         UUID REFERENCES projects(id) ON DELETE CASCADE,
  project_service_id UUID REFERENCES project_services(id) ON DELETE CASCADE,
  title              VARCHAR(200) NOT NULL,
  description        TEXT,
  status             VARCHAR(30) NOT NULL DEFAULT 'todo'
                     CHECK (status IN ('todo','in_progress','review','completed','blocked')),
  priority           VARCHAR(20) NOT NULL DEFAULT 'medium' CHECK (priority IN ('low','medium','high','urgent')),
  start_date         DATE,
  due_date           DATE,
  completed_at       TIMESTAMPTZ,
  position           INTEGER NOT NULL DEFAULT 0,     -- kanban ordering
  notes              TEXT,
  created_by         UUID,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_tasks_project ON tasks(project_id);
CREATE INDEX idx_tasks_client ON tasks(client_id);
CREATE INDEX idx_tasks_status ON tasks(status);
CREATE INDEX idx_tasks_due ON tasks(due_date);

CREATE TABLE project_milestones (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id         UUID NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  project_service_id UUID REFERENCES project_services(id) ON DELETE CASCADE,
  title              VARCHAR(200) NOT NULL,
  description        TEXT,
  status             VARCHAR(30) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','in_progress','completed')),
  due_date           DATE,
  completed_at       TIMESTAMPTZ,
  position           INTEGER NOT NULL DEFAULT 0,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_milestones_project ON project_milestones(project_id);

-- ---------------------------------------------------------------------
-- 8. Payments ledger (Finance) — no invoice module
-- ---------------------------------------------------------------------
CREATE TABLE payments (
  id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id            UUID NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  client_id             UUID NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
  amount                NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  currency              CHAR(3) NOT NULL DEFAULT 'INR' REFERENCES currencies(code),
  exchange_rate         NUMERIC(18,6) NOT NULL,
  amount_inr            NUMERIC(14,2) GENERATED ALWAYS AS (ROUND(amount * exchange_rate, 2)) STORED,
  payment_method        VARCHAR(30) NOT NULL DEFAULT 'upi'
                        CHECK (payment_method IN ('cash','upi','bank_transfer','card','cheque','other')),
  payment_date          TIMESTAMPTZ NOT NULL DEFAULT now(),
  transaction_reference VARCHAR(255),
  invoice_number        VARCHAR(80),                 -- optional: invoice made elsewhere
  status                VARCHAR(30) NOT NULL DEFAULT 'received'
                        CHECK (status IN ('pending','received','failed','cancelled')),
  notes                 TEXT,
  created_by            UUID,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_payments_project ON payments(project_id);
CREATE INDEX idx_payments_client ON payments(client_id);
CREATE INDEX idx_payments_status ON payments(status);
CREATE INDEX idx_payments_date ON payments(payment_date);

-- Manual, service-wise split of ONE payment (a payment is stored once)
CREATE TABLE payment_allocations (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id         UUID NOT NULL REFERENCES payments(id) ON DELETE CASCADE,
  project_service_id UUID NOT NULL REFERENCES project_services(id) ON DELETE CASCADE,
  allocated_amount   NUMERIC(14,2) NOT NULL CHECK (allocated_amount > 0),  -- in the payment's currency
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (payment_id, project_service_id)
);
CREATE INDEX idx_alloc_payment ON payment_allocations(payment_id);
CREATE INDEX idx_alloc_service ON payment_allocations(project_service_id);

ALTER TABLE service_renewals
  ADD CONSTRAINT fk_renewal_payment FOREIGN KEY (payment_id) REFERENCES payments(id) ON DELETE SET NULL;

CREATE TABLE refunds (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id    UUID NOT NULL REFERENCES payments(id) ON DELETE CASCADE,
  amount        NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  currency      CHAR(3) NOT NULL DEFAULT 'INR' REFERENCES currencies(code),
  exchange_rate NUMERIC(18,6) NOT NULL,
  amount_inr    NUMERIC(14,2) GENERATED ALWAYS AS (ROUND(amount * exchange_rate, 2)) STORED,
  refund_date   TIMESTAMPTZ NOT NULL DEFAULT now(),
  reason        TEXT,
  created_by    UUID,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_refunds_payment ON refunds(payment_id);

CREATE TABLE profit_payouts (
  id                UUID PRIMARY KEY,
  paid_on           DATE NOT NULL,
  rishab_amount_inr NUMERIC(14,2) NOT NULL CHECK (rishab_amount_inr BETWEEN 0 AND 999999999999.99),
  aarti_amount_inr  NUMERIC(14,2) NOT NULL CHECK (aarti_amount_inr BETWEEN 0 AND 999999999999.99),
  notes             TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (rishab_amount_inr > 0 OR aarti_amount_inr > 0)
);

-- ---------------------------------------------------------------------
-- 9. Expenses
-- ---------------------------------------------------------------------
CREATE TABLE expenses (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id       UUID REFERENCES projects(id) ON DELETE CASCADE,   -- NULL = general business expense
  title            VARCHAR(200) NOT NULL,
  category         VARCHAR(50),
  description      TEXT,
  vendor_name      VARCHAR(200),
  total_amount     NUMERIC(14,2) NOT NULL CHECK (total_amount >= 0),
  currency         CHAR(3) NOT NULL DEFAULT 'INR' REFERENCES currencies(code),
  exchange_rate    NUMERIC(18,6) NOT NULL,
  total_amount_inr NUMERIC(14,2) GENERATED ALWAYS AS (ROUND(total_amount * exchange_rate, 2)) STORED,
  expense_date     DATE NOT NULL DEFAULT CURRENT_DATE,
  due_date         DATE,
  notes            TEXT,
  created_by       UUID,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_expenses_project ON expenses(project_id);
CREATE INDEX idx_expenses_date ON expenses(expense_date);

-- Amount is in the expense's currency; INR value uses the expense's saved rate
CREATE TABLE expense_payments (
  id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  expense_id            UUID NOT NULL REFERENCES expenses(id) ON DELETE CASCADE,
  amount                NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  payment_method        VARCHAR(30) CHECK (payment_method IN ('cash','upi','bank_transfer','card','cheque','other')),
  payment_date          TIMESTAMPTZ NOT NULL DEFAULT now(),
  transaction_reference VARCHAR(255),
  notes                 TEXT,
  created_by            UUID,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_exp_payments_expense ON expense_payments(expense_id);

-- ---------------------------------------------------------------------
-- 10. Credentials & access (vault)
-- NOTE: secrets rely on Supabase's built-in at-rest encryption only.
-- ---------------------------------------------------------------------
CREATE TABLE credentials (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id       UUID REFERENCES clients(id) ON DELETE CASCADE,   -- NULL = global credential
  credential_name VARCHAR(200) NOT NULL,
  category        VARCHAR(50),
  login_url       TEXT,
  username        VARCHAR(255),
  secret_value    TEXT,                                            -- password
  api_key         TEXT,
  notes           TEXT,
  is_archived     BOOLEAN NOT NULL DEFAULT false,
  deleted_at      TIMESTAMPTZ,                                     -- recycle bin; permanent delete = real DELETE
  created_by      UUID,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_credentials_client ON credentials(client_id);

CREATE TABLE credential_links (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  credential_id      UUID NOT NULL REFERENCES credentials(id) ON DELETE CASCADE,
  project_id         UUID REFERENCES projects(id) ON DELETE CASCADE,
  project_service_id UUID REFERENCES project_services(id) ON DELETE CASCADE,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (project_id IS NOT NULL OR project_service_id IS NOT NULL)
);
CREATE INDEX idx_credlinks_cred ON credential_links(credential_id);

-- ---------------------------------------------------------------------
-- 11. Documents & contracts (files live in Supabase Storage, not here)
-- ---------------------------------------------------------------------
CREATE TABLE documents (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id          UUID REFERENCES clients(id) ON DELETE CASCADE,
  project_id         UUID REFERENCES projects(id) ON DELETE CASCADE,
  project_service_id UUID REFERENCES project_services(id) ON DELETE CASCADE,
  doc_type           VARCHAR(50),               -- contract | agreement | invoice | receipt | other
  title              VARCHAR(200) NOT NULL,
  file_name          VARCHAR(255),
  storage_path       TEXT NOT NULL,
  mime_type          VARCHAR(100),
  size_bytes         BIGINT,
  version            INTEGER NOT NULL DEFAULT 1,
  uploaded_by        UUID,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_documents_client ON documents(client_id);
CREATE INDEX idx_documents_project ON documents(project_id);

CREATE TABLE contracts (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id   UUID NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
  project_id  UUID REFERENCES projects(id) ON DELETE SET NULL,
  title       VARCHAR(200) NOT NULL,
  start_date  DATE,
  end_date    DATE,
  status      VARCHAR(30) NOT NULL DEFAULT 'active' CHECK (status IN ('draft','active','expired','terminated')),
  document_id UUID REFERENCES documents(id) ON DELETE SET NULL,
  notes       TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_contracts_client ON contracts(client_id);
CREATE INDEX idx_contracts_end ON contracts(end_date);

-- ---------------------------------------------------------------------
-- 12. Communication & activity
-- ---------------------------------------------------------------------
CREATE TABLE communications (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id      UUID NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
  project_id     UUID REFERENCES projects(id) ON DELETE SET NULL,
  comm_type      VARCHAR(30) NOT NULL CHECK (comm_type IN ('whatsapp','email','call','meeting','internal_note')),
  comm_date      TIMESTAMPTZ NOT NULL DEFAULT now(),
  summary        TEXT NOT NULL,
  follow_up_date DATE,
  follow_up_done BOOLEAN NOT NULL DEFAULT false,
  created_by     UUID,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_comms_client ON communications(client_id);
CREATE INDEX idx_comms_followup ON communications(follow_up_date) WHERE follow_up_done = false;

CREATE TABLE activity_logs (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  action      VARCHAR(60) NOT NULL,        -- e.g. payment.created, credential.revealed, deal.merged
  entity_type VARCHAR(40),
  entity_id   UUID,
  client_id   UUID,                        -- no FK: log survives client deletion
  project_id  UUID,
  details     JSONB,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_activity_created ON activity_logs(created_at DESC);
CREATE INDEX idx_activity_client ON activity_logs(client_id);
CREATE INDEX idx_activity_project ON activity_logs(project_id);
CREATE INDEX idx_activity_entity ON activity_logs(entity_type, entity_id);

-- ---------------------------------------------------------------------
-- 13. Notifications (reminder days are editable in Settings)
-- ---------------------------------------------------------------------
CREATE TABLE notification_settings (
  type             VARCHAR(40) PRIMARY KEY,
  label            VARCHAR(100) NOT NULL,
  days_before      INTEGER[] NOT NULL DEFAULT '{}',
  in_app_enabled   BOOLEAN NOT NULL DEFAULT true,
  email_enabled    BOOLEAN NOT NULL DEFAULT true,
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE notifications (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  type        VARCHAR(40) NOT NULL REFERENCES notification_settings(type),
  title       VARCHAR(200) NOT NULL,
  body        TEXT,
  entity_type VARCHAR(40),
  entity_id   UUID,
  link        TEXT,
  dedupe_key  TEXT UNIQUE,                 -- stops the daily cron creating the same reminder twice
  is_read     BOOLEAN NOT NULL DEFAULT false,
  emailed_at  TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_notifications_unread ON notifications(is_read, created_at DESC);

-- =====================================================================
-- AUTOMATION (triggers & functions)
-- =====================================================================

-- Auto-fill exchange rates (INR rows get 1 automatically)
CREATE TRIGGER trg_rate_deals    BEFORE INSERT ON deals            FOR EACH ROW EXECUTE FUNCTION fill_exchange_rate();
CREATE TRIGGER trg_rate_ps       BEFORE INSERT ON project_services FOR EACH ROW EXECUTE FUNCTION fill_exchange_rate();
CREATE TRIGGER trg_rate_payments BEFORE INSERT ON payments         FOR EACH ROW EXECUTE FUNCTION fill_exchange_rate();
CREATE TRIGGER trg_rate_refunds  BEFORE INSERT ON refunds          FOR EACH ROW EXECUTE FUNCTION fill_exchange_rate();
CREATE TRIGGER trg_rate_expenses BEFORE INSERT ON expenses         FOR EACH ROW EXECUTE FUNCTION fill_exchange_rate();

-- Status history (source = 'system' when set by automation, else 'manual')
CREATE OR REPLACE FUNCTION log_status_change() RETURNS trigger AS $$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO status_history(entity_type, entity_id, old_status, new_status, source)
    VALUES (TG_ARGV[0], NEW.id, OLD.status, NEW.status,
            COALESCE(NULLIF(current_setting('app.status_source', true), ''), 'manual'));
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;

CREATE TRIGGER trg_hist_projects AFTER UPDATE OF status ON projects
  FOR EACH ROW EXECUTE FUNCTION log_status_change('project');
CREATE TRIGGER trg_hist_ps AFTER UPDATE OF status ON project_services
  FOR EACH ROW EXECUTE FUNCTION log_status_change('project_service');
CREATE TRIGGER trg_hist_deals AFTER UPDATE OF status ON deals
  FOR EACH ROW EXECUTE FUNCTION log_status_change('deal');

-- completed_at / started_at stamping
CREATE OR REPLACE FUNCTION stamp_completion() RETURNS trigger AS $$
BEGIN
  IF NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed' THEN
    NEW.completed_at = COALESCE(NEW.completed_at, now());
  ELSIF NEW.status <> 'completed' AND OLD.status = 'completed' THEN
    NEW.completed_at = NULL;
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_stamp_projects BEFORE UPDATE OF status ON projects         FOR EACH ROW EXECUTE FUNCTION stamp_completion();
CREATE TRIGGER trg_stamp_ps       BEFORE UPDATE OF status ON project_services FOR EACH ROW EXECUTE FUNCTION stamp_completion();
CREATE TRIGGER trg_stamp_tasks    BEFORE UPDATE OF status ON tasks            FOR EACH ROW EXECUTE FUNCTION stamp_completion();
CREATE TRIGGER trg_stamp_miles    BEFORE UPDATE OF status ON project_milestones FOR EACH ROW EXECUTE FUNCTION stamp_completion();

CREATE OR REPLACE FUNCTION stamp_service_start() RETURNS trigger AS $$
BEGIN
  IF NEW.status = 'in_progress' AND OLD.status IS DISTINCT FROM 'in_progress' THEN
    NEW.started_at = COALESCE(NEW.started_at, now());
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_stamp_ps_start BEFORE UPDATE OF status ON project_services
  FOR EACH ROW EXECUTE FUNCTION stamp_service_start();

-- First RECEIVED payment: Upcoming -> On Board (unless status is locked).
-- Refunds never touch project status.
CREATE OR REPLACE FUNCTION payment_received_updates_project() RETURNS trigger AS $$
BEGIN
  IF NEW.status = 'received' THEN
    PERFORM set_config('app.status_source', 'system', true);
    UPDATE projects SET status = 'on_board'
     WHERE id = NEW.project_id AND status = 'upcoming' AND NOT status_locked;
    PERFORM set_config('app.status_source', '', true);
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_payment_received AFTER INSERT OR UPDATE OF status ON payments
  FOR EACH ROW EXECUTE FUNCTION payment_received_updates_project();

-- All services completed -> project Completed (unless locked / on hold)
CREATE OR REPLACE FUNCTION auto_complete_project() RETURNS trigger AS $$
BEGIN
  IF NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed' THEN
    IF NOT EXISTS (SELECT 1 FROM project_services
                    WHERE project_id = NEW.project_id AND status <> 'completed') THEN
      PERFORM set_config('app.status_source', 'system', true);
      UPDATE projects SET status = 'completed'
       WHERE id = NEW.project_id AND status NOT IN ('completed','on_hold') AND NOT status_locked;
      PERFORM set_config('app.status_source', '', true);
    END IF;
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_auto_complete_project AFTER UPDATE OF status ON project_services
  FOR EACH ROW EXECUTE FUNCTION auto_complete_project();

-- Allocation validation: only received payments, same project,
-- total allocations can never exceed the payment amount.
CREATE OR REPLACE FUNCTION validate_payment_allocation() RETURNS trigger AS $$
DECLARE
  v_amount NUMERIC; v_status TEXT; v_project UUID; v_other NUMERIC;
BEGIN
  SELECT amount, status, project_id INTO v_amount, v_status, v_project
    FROM payments WHERE id = NEW.payment_id FOR UPDATE;      -- serialises concurrent allocations
  IF v_status <> 'received' THEN
    RAISE EXCEPTION 'Only received payments can be allocated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM project_services
                  WHERE id = NEW.project_service_id AND project_id = v_project) THEN
    RAISE EXCEPTION 'Service does not belong to the payment''s project';
  END IF;
  SELECT COALESCE(SUM(allocated_amount), 0) INTO v_other
    FROM payment_allocations WHERE payment_id = NEW.payment_id AND id <> NEW.id;
  IF v_other + NEW.allocated_amount > v_amount THEN
    RAISE EXCEPTION 'Allocations (%) exceed payment amount (%)', v_other + NEW.allocated_amount, v_amount;
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_validate_allocation BEFORE INSERT OR UPDATE ON payment_allocations
  FOR EACH ROW EXECUTE FUNCTION validate_payment_allocation();

-- Refund cannot exceed what was received on that payment
CREATE OR REPLACE FUNCTION validate_refund() RETURNS trigger AS $$
DECLARE v_amount NUMERIC; v_other NUMERIC;
BEGIN
  SELECT amount INTO v_amount FROM payments WHERE id = NEW.payment_id FOR UPDATE;
  SELECT COALESCE(SUM(amount), 0) INTO v_other FROM refunds WHERE payment_id = NEW.payment_id AND id <> NEW.id;
  IF v_other + NEW.amount > v_amount THEN
    RAISE EXCEPTION 'Refunds exceed the original payment amount';
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_validate_refund BEFORE INSERT OR UPDATE ON refunds
  FOR EACH ROW EXECUTE FUNCTION validate_refund();

-- Expense payments cannot exceed the expense total
CREATE OR REPLACE FUNCTION validate_expense_payment() RETURNS trigger AS $$
DECLARE v_total NUMERIC; v_other NUMERIC;
BEGIN
  SELECT total_amount INTO v_total FROM expenses WHERE id = NEW.expense_id FOR UPDATE;
  SELECT COALESCE(SUM(amount), 0) INTO v_other FROM expense_payments WHERE expense_id = NEW.expense_id AND id <> NEW.id;
  IF v_other + NEW.amount > v_total THEN
    RAISE EXCEPTION 'Payments exceed the expense total';
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_validate_expense_payment BEFORE INSERT OR UPDATE ON expense_payments
  FOR EACH ROW EXECUTE FUNCTION validate_expense_payment();

-- Create a project from a deal: services + prices copy over automatically.
-- Pass p_deal_service_ids to include only some of the deal's services.
CREATE OR REPLACE FUNCTION create_project_from_deal(
  p_deal_id UUID,
  p_project_name TEXT DEFAULT NULL,
  p_deal_service_ids UUID[] DEFAULT NULL,
  p_created_by UUID DEFAULT NULL
) RETURNS UUID AS $$
DECLARE v_deal deals%ROWTYPE; v_project_id UUID;
BEGIN
  SELECT * INTO v_deal FROM deals WHERE id = p_deal_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Deal not found'; END IF;

  INSERT INTO projects(client_id, deal_id, project_name, created_by)
  VALUES (v_deal.client_id, v_deal.id, COALESCE(p_project_name, v_deal.deal_name), p_created_by)
  RETURNING id INTO v_project_id;

  INSERT INTO project_services(project_id, service_id, agreed_price, currency, exchange_rate)
  SELECT v_project_id, ds.service_id, ds.individual_price, v_deal.currency, v_deal.exchange_rate
    FROM deal_services ds
   WHERE ds.deal_id = p_deal_id
     AND (p_deal_service_ids IS NULL OR ds.id = ANY(p_deal_service_ids));

  RETURN v_project_id;
END $$ LANGUAGE plpgsql;

-- Merge deals into one package: keeps every service's own price, keeps a snapshot
-- of each merged deal, never touches dates or payments.
CREATE OR REPLACE FUNCTION merge_deals(
  p_target UUID,
  p_sources UUID[],
  p_negotiated_amount NUMERIC DEFAULT NULL,
  p_user UUID DEFAULT NULL
) RETURNS VOID AS $$
DECLARE
  v_src UUID; v_client UUID; v_cur CHAR(3);
  v_neg NUMERIC; v_init NUMERIC;
BEGIN
  SELECT client_id, currency INTO v_client, v_cur FROM deals WHERE id = p_target;
  IF NOT FOUND THEN RAISE EXCEPTION 'Target deal not found'; END IF;

  IF EXISTS (SELECT 1 FROM deals WHERE id = ANY(p_sources) AND (client_id <> v_client OR currency <> v_cur)) THEN
    RAISE EXCEPTION 'Deals must belong to the same client and use the same currency';
  END IF;

  SELECT COALESCE(SUM(negotiated_amount),0), COALESCE(SUM(initial_quoted_amount),0)
    INTO v_neg, v_init FROM deals WHERE id = p_target OR id = ANY(p_sources);

  FOREACH v_src IN ARRAY p_sources LOOP
    INSERT INTO deal_merge_history(target_deal_id, source_deal_id, merged_by, snapshot)
    SELECT p_target, v_src, p_user,
           jsonb_build_object('deal', to_jsonb(d),
                              'services', (SELECT COALESCE(jsonb_agg(to_jsonb(ds)), '[]'::jsonb)
                                             FROM deal_services ds WHERE ds.deal_id = v_src))
      FROM deals d WHERE d.id = v_src;

    UPDATE deal_services SET origin_deal_id = COALESCE(origin_deal_id, deal_id), deal_id = p_target
     WHERE deal_id = v_src;
    UPDATE deals SET status = 'merged', merged_into_deal_id = p_target WHERE id = v_src;
  END LOOP;

  UPDATE deals SET negotiated_amount = COALESCE(p_negotiated_amount, v_neg),
                   initial_quoted_amount = v_init
   WHERE id = p_target;
END $$ LANGUAGE plpgsql;

-- Renew a recurring service: moves the date forward and records the renewal.
-- Uses p_new_date if given, otherwise adds 1 month / 1 year per the repeat setting.
CREATE OR REPLACE FUNCTION renew_project_service(
  p_ps_id UUID,
  p_new_date DATE DEFAULT NULL,
  p_payment_id UUID DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_user UUID DEFAULT NULL
) RETURNS DATE AS $$
DECLARE v_ps project_services%ROWTYPE; v_new DATE;
BEGIN
  SELECT * INTO v_ps FROM project_services WHERE id = p_ps_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Service not found'; END IF;

  v_new := COALESCE(p_new_date,
    CASE v_ps.renewal_repeat
      WHEN 'monthly' THEN (v_ps.renewal_date + INTERVAL '1 month')::date
      WHEN 'yearly'  THEN (v_ps.renewal_date + INTERVAL '1 year')::date
    END);
  IF v_new IS NULL THEN
    RAISE EXCEPTION 'No new date given and this service has no repeat set';
  END IF;

  INSERT INTO service_renewals(project_service_id, previous_date, new_date, payment_id, notes, renewed_by)
  VALUES (p_ps_id, v_ps.renewal_date, v_new, p_payment_id, p_notes, p_user);

  UPDATE project_services SET renewal_date = v_new WHERE id = p_ps_id;
  RETURN v_new;
END $$ LANGUAGE plpgsql;

-- updated_at triggers on every table that has the column
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN
    SELECT table_name FROM information_schema.columns
     WHERE table_schema = 'public' AND column_name = 'updated_at'
       AND table_name IN (SELECT tablename FROM pg_tables WHERE schemaname = 'public')
  LOOP
    EXECUTE format('CREATE TRIGGER trg_%I_updated_at BEFORE UPDATE ON %I
                    FOR EACH ROW EXECUTE FUNCTION set_updated_at()', r.table_name, r.table_name);
  END LOOP;
END $$;

-- =====================================================================
-- VIEWS (all balances are calculated, never typed in)
-- =====================================================================

-- Per payment: how much is allocated and how much is still unallocated
CREATE VIEW v_payment_allocation_summary WITH (security_invoker = true) AS
SELECT p.id AS payment_id, p.project_id, p.client_id, p.amount, p.currency, p.amount_inr, p.status,
       COALESCE(SUM(a.allocated_amount), 0)              AS allocated_amount,
       p.amount - COALESCE(SUM(a.allocated_amount), 0)   AS unallocated_amount
  FROM payments p
  LEFT JOIN payment_allocations a ON a.payment_id = p.id
 GROUP BY p.id;

-- Per project service: agreed vs received vs pending (INR; native currency alongside)
CREATE VIEW v_project_service_finance WITH (security_invoker = true) AS
SELECT ps.id AS project_service_id, ps.project_id, ps.service_id, ps.status,
       ps.currency, ps.agreed_price, ps.agreed_price_inr,
       COALESCE(SUM(ROUND(a.allocated_amount * p.exchange_rate, 2))
                FILTER (WHERE p.status = 'received'), 0)                          AS received_inr,
       ps.agreed_price_inr - COALESCE(SUM(ROUND(a.allocated_amount * p.exchange_rate, 2))
                FILTER (WHERE p.status = 'received'), 0)                          AS pending_inr
  FROM project_services ps
  LEFT JOIN payment_allocations a ON a.project_service_id = ps.id
  LEFT JOIN payments p ON p.id = a.payment_id
 GROUP BY ps.id;

-- Expense payment status: Unpaid / Partially Paid / Paid
CREATE VIEW v_expense_status WITH (security_invoker = true) AS
SELECT e.id AS expense_id, e.project_id, e.title, e.category, e.vendor_name, e.currency,
       e.total_amount, e.total_amount_inr, e.expense_date, e.due_date,
       COALESCE(SUM(ep.amount), 0)                          AS paid_amount,
       e.total_amount - COALESCE(SUM(ep.amount), 0)         AS pending_amount,
       ROUND(COALESCE(SUM(ep.amount), 0) * e.exchange_rate, 2) AS paid_inr,
       CASE WHEN COALESCE(SUM(ep.amount), 0) = 0              THEN 'Unpaid'
            WHEN COALESCE(SUM(ep.amount), 0) >= e.total_amount THEN 'Paid'
            ELSE 'Partially Paid' END                       AS payment_status
  FROM expenses e
  LEFT JOIN expense_payments ep ON ep.expense_id = e.id
 GROUP BY e.id;

-- Per project: value, received, pending, expenses, cash profit (all INR)
CREATE VIEW v_project_finance WITH (security_invoker = true) AS
SELECT pr.id AS project_id, pr.client_id, pr.project_name, pr.status, pr.is_archived,
       COALESCE(v.value_inr, 0)                                   AS project_value_inr,
       COALESCE(r.received_inr, 0)                                AS received_inr,
       COALESCE(v.value_inr, 0) - COALESCE(r.received_inr, 0)     AS pending_inr,
       COALESCE(x.expenses_paid_inr, 0)                           AS expenses_paid_inr,
       COALESCE(r.received_inr, 0) - COALESCE(rf.refunded_inr, 0)
         - COALESCE(x.expenses_paid_inr, 0)                       AS cash_profit_inr,
       COALESCE(rf.refunded_inr, 0)                               AS refunded_inr
  FROM projects pr
  LEFT JOIN (SELECT project_id, SUM(agreed_price_inr) AS value_inr
               FROM project_services GROUP BY project_id) v ON v.project_id = pr.id
  LEFT JOIN (SELECT project_id, SUM(amount_inr) AS received_inr
               FROM payments WHERE status = 'received' GROUP BY project_id) r ON r.project_id = pr.id
  LEFT JOIN (SELECT p.project_id, SUM(f.amount_inr) AS refunded_inr
               FROM refunds f JOIN payments p ON p.id = f.payment_id GROUP BY p.project_id) rf ON rf.project_id = pr.id
  LEFT JOIN (SELECT project_id, SUM(paid_inr) AS expenses_paid_inr
               FROM v_expense_status WHERE project_id IS NOT NULL GROUP BY project_id) x ON x.project_id = pr.id;

-- Per client totals for the Clients list / profile
CREATE VIEW v_client_finance WITH (security_invoker = true) AS
SELECT c.id AS client_id,
       COUNT(f.project_id) FILTER (WHERE NOT f.is_archived AND f.status IN ('on_board','in_progress')) AS active_projects,
       COALESCE(SUM(f.project_value_inr) FILTER (WHERE NOT f.is_archived), 0)  AS total_business_value_inr,
       COALESCE(SUM(f.received_inr)      FILTER (WHERE NOT f.is_archived), 0)  AS received_inr,
       COALESCE(SUM(f.pending_inr)       FILTER (WHERE NOT f.is_archived), 0)  AS pending_inr
  FROM clients c
  LEFT JOIN v_project_finance f ON f.client_id = c.id
 GROUP BY c.id;

-- One-row Finance overview for the dashboard
CREATE VIEW v_finance_overview WITH (security_invoker = true) AS
SELECT
  (SELECT COALESCE(SUM(amount_inr),0) FROM payments WHERE status = 'received')            AS total_received_inr,
  (SELECT COALESCE(SUM(pending_inr),0) FROM v_project_finance WHERE NOT is_archived)      AS total_pending_inr,
  (SELECT COALESCE(SUM(amount_inr),0) FROM refunds)                                       AS total_refunded_inr,
  (SELECT COALESCE(SUM(total_amount_inr),0) FROM expenses)                                AS total_expenses_inr,
  (SELECT COALESCE(SUM(paid_inr),0) FROM v_expense_status)                                AS total_expenses_paid_inr,
  (SELECT COALESCE(SUM(amount_inr),0) FROM payments WHERE status = 'received')
    - (SELECT COALESCE(SUM(amount_inr),0) FROM refunds)
    - (SELECT COALESCE(SUM(paid_inr),0) FROM v_expense_status)                            AS net_cash_position_inr;

-- Services catalogue: how many clients use each service
CREATE VIEW v_service_usage WITH (security_invoker = true) AS
SELECT s.id AS service_id, s.service_name,
       COUNT(DISTINCT pr.client_id) AS clients_using,
       COUNT(ps.id)                 AS times_sold,
       COALESCE(SUM(ps.agreed_price_inr), 0) AS revenue_value_inr
  FROM services s
  LEFT JOIN project_services ps ON ps.service_id = s.id
  LEFT JOIN projects pr ON pr.id = ps.project_id AND NOT pr.is_archived
 GROUP BY s.id;

-- =====================================================================
-- SEED DATA
-- =====================================================================
INSERT INTO currencies (code, name, symbol, rate_to_inr, is_default) VALUES
  ('INR', 'Indian Rupee',      '₹',  1,     true),
  ('USD', 'US Dollar',         '$',  84,    false),   -- placeholder rates: set real ones in Settings
  ('CAD', 'Canadian Dollar',   'C$', 61,    false),
  ('AUD', 'Australian Dollar', 'A$', 55,    false);

INSERT INTO config_options (group_key, label, sort_order) VALUES
  ('client_type', 'Company', 1), ('client_type', 'Individual', 2), ('client_type', 'Startup', 3),
  ('client_type', 'Agency', 4),  ('client_type', 'Other', 5),
  ('acquisition_source', 'Referral', 1), ('acquisition_source', 'Instagram', 2),
  ('acquisition_source', 'Meta Ads', 3), ('acquisition_source', 'Website', 4),
  ('acquisition_source', 'WhatsApp', 5), ('acquisition_source', 'Other', 6),
  ('expense_category', 'Hosting', 1), ('expense_category', 'Domain', 2), ('expense_category', 'Software', 3),
  ('expense_category', 'Salary', 4),  ('expense_category', 'Freelancer', 5), ('expense_category', 'Marketing', 6),
  ('expense_category', 'Equipment', 7), ('expense_category', 'Travel', 8), ('expense_category', 'Office', 9),
  ('expense_category', 'Utilities', 10), ('expense_category', 'Other', 11),
  ('credential_category', 'Website', 1), ('credential_category', 'Hosting', 2), ('credential_category', 'Domain', 3),
  ('credential_category', 'Social Media', 4), ('credential_category', 'Google', 5), ('credential_category', 'API', 6),
  ('credential_category', 'Server', 7), ('credential_category', 'Database', 8), ('credential_category', 'Custom', 9),
  ('service_category', 'Marketing', 1), ('service_category', 'Development', 2),
  ('service_category', 'Infrastructure', 3), ('service_category', 'Automation', 4), ('service_category', 'Other', 5);

-- Hosting and Domain are separate services
INSERT INTO services (service_name, category) VALUES
  ('SEO', 'Marketing'), ('SMM', 'Marketing'), ('AIU', 'Marketing'), ('AEO', 'Marketing'), ('GEO', 'Marketing'),
  ('Website Development', 'Development'), ('Hosting', 'Infrastructure'), ('Domain', 'Infrastructure'),
  ('Automation', 'Automation'), ('Custom Service', 'Other');

-- Default reminder timing (editable in Settings)
INSERT INTO notification_settings (type, label, days_before) VALUES
  ('service_expiry',   'Service renewal / expiry', '{30,7,1}'),
  ('contract_expiry',  'Contract expiry',          '{30,7,1}'),
  ('project_deadline', 'Project deadline',         '{3,1}'),
  ('task_deadline',    'Task deadline',            '{1}'),
  ('expense_due',      'Expense due date',         '{3,1}'),
  ('payment_pending',  'Pending payment',          '{}'),
  ('payment_received', 'Payment received',         '{}'),
  ('follow_up',        'Client follow-up',         '{0}');

INSERT INTO app_settings (key, value) VALUES
  ('company', '{"name":"AlgoAura","website":"algoaura.in"}');

-- =====================================================================
-- SECURITY: Row Level Security ON for every table, no policies = deny-all
-- for anon/authenticated keys. Only the server-side service-role key works.
-- =====================================================================
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN SELECT tablename FROM pg_tables WHERE schemaname = 'public' LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', r.tablename);
  END LOOP;
END $$;

-- =====================================================================
-- No login or user records are required.
-- =====================================================================
