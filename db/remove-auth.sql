-- Remove the legacy login tables while preserving business records.
-- Existing audit UUID columns are cleared before their user foreign keys are removed.
DO $$
DECLARE
  ref RECORD;
BEGIN
  IF to_regclass('public.users') IS NOT NULL THEN
    FOR ref IN
      SELECT child.relname AS table_name, child_ns.nspname AS schema_name, attr.attname AS column_name
      FROM pg_constraint constraint_row
      JOIN pg_class child ON child.oid = constraint_row.conrelid
      JOIN pg_namespace child_ns ON child_ns.oid = child.relnamespace
      JOIN unnest(constraint_row.conkey) AS key_col(attnum) ON true
      JOIN pg_attribute attr ON attr.attrelid = child.oid AND attr.attnum = key_col.attnum
      WHERE constraint_row.contype = 'f'
        AND constraint_row.confrelid = 'public.users'::regclass
        AND child.relname <> 'user_sessions'
    LOOP
      EXECUTE format('UPDATE %I.%I SET %I = NULL', ref.schema_name, ref.table_name, ref.column_name);
    END LOOP;
  END IF;
END $$;

DROP TABLE IF EXISTS public.user_sessions;
DROP TABLE IF EXISTS public.users CASCADE;
ALTER TABLE IF EXISTS public.activity_logs DROP COLUMN IF EXISTS user_id;
