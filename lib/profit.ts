import { query } from "./db";

export type ProfitPayout = {
  id: string;
  paid_on: string;
  rishab_amount_inr: string;
  aarti_amount_inr: string;
  notes: string | null;
};

export type ProfitOverview = {
  profit_inr: string;
  payouts: {
    rishab_inr: string;
    aarti_inr: string;
    remaining_inr: string;
    history: ProfitPayout[];
  } | null;
};

const profitQuery = `
  SELECT total_received_inr - total_refunded_inr - total_expenses_inr AS profit_inr
    FROM v_finance_overview
`;

export async function getProfitOverview(): Promise<ProfitOverview> {
  try {
    const [overview] = await query<ProfitOverview>(`
      WITH profit AS (${profitQuery}),
           payouts AS (
             SELECT COALESCE(SUM(rishab_amount_inr), 0) AS rishab_inr,
                    COALESCE(SUM(aarti_amount_inr), 0) AS aarti_inr,
                    COALESCE(json_agg(json_build_object(
                      'id', id,
                      'paid_on', paid_on::text,
                      'rishab_amount_inr', rishab_amount_inr::text,
                      'aarti_amount_inr', aarti_amount_inr::text,
                      'notes', notes
                    ) ORDER BY paid_on DESC, created_at DESC, id DESC), '[]'::json) AS history
               FROM public.profit_payouts
           )
      SELECT profit_inr, json_build_object(
               'rishab_inr', rishab_inr::text,
               'aarti_inr', aarti_inr::text,
               'remaining_inr', (profit_inr - rishab_inr - aarti_inr)::text,
               'history', history
             ) AS payouts
        FROM profit CROSS JOIN payouts
    `);
    return overview;
  } catch (error) {
    // Keep Finance usable on an existing database while the migration is pending.
    if (!(error instanceof Error && "code" in error && error.code === "42P01")) throw error;
    const [overview] = await query<{ profit_inr: string }>(profitQuery);
    return { ...overview, payouts: null };
  }
}
