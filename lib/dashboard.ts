import { query } from "./db";

const TODAY = `(now() AT TIME ZONE 'Asia/Kolkata')::date`;

export type TaskRow = { id: string; title: string; due: string | null; priority: string; project_name: string | null };
export type UpcomingRow = { kind: string; title: string; sub: string; due: string };
export type NotificationRow = { id: string; title: string; body: string | null; created_at: string };
export type ActivityRow = { id: string; action: string; details: Record<string, unknown> | null; created_at: string };

export async function getDashboardData() {
  const [clients, projects, finance, profit, tasks, upcoming, notifications, unread, activity] = await Promise.all([
    query<{ n: string }>(`SELECT count(*) AS n FROM clients WHERE NOT is_archived`),
    query<{ status: string; n: string }>(`SELECT status, count(*) AS n FROM projects WHERE NOT is_archived GROUP BY status`),
    query<Record<string, string>>(`SELECT * FROM v_finance_overview`),
    query<{ p: string }>(`SELECT COALESCE(SUM(cash_profit_inr),0) AS p FROM v_project_finance WHERE NOT is_archived`),
    query<TaskRow>(
      `SELECT t.id, t.title, t.due_date::text AS due, t.priority, p.project_name
         FROM tasks t LEFT JOIN projects p ON p.id = t.project_id
        WHERE t.status <> 'completed' AND t.due_date IS NOT NULL AND t.due_date <= ${TODAY} + 7
        ORDER BY t.due_date, t.position LIMIT 8`,
    ),
    query<UpcomingRow>(
      `SELECT * FROM (
         SELECT 'Project deadline' AS kind, p.project_name AS title, c.client_name AS sub, p.deadline::text AS due
           FROM projects p JOIN clients c ON c.id = p.client_id
          WHERE NOT p.is_archived AND p.status <> 'completed' AND p.deadline <= ${TODAY} + 30
         UNION ALL
         SELECT 'Service renewal', s.service_name, c.client_name, ps.renewal_date::text
           FROM project_services ps JOIN services s ON s.id = ps.service_id
           JOIN projects p ON p.id = ps.project_id JOIN clients c ON c.id = p.client_id
          WHERE NOT p.is_archived AND ps.renewal_date <= ${TODAY} + 30
         UNION ALL
         SELECT 'Contract expiry', ct.title, c.client_name, ct.end_date::text
           FROM contracts ct JOIN clients c ON c.id = ct.client_id
          WHERE ct.status = 'active' AND ct.end_date <= ${TODAY} + 30
       ) u ORDER BY due LIMIT 8`,
    ),
    query<NotificationRow>(
      `SELECT id, title, body, created_at FROM notifications WHERE NOT is_read ORDER BY created_at DESC LIMIT 5`,
    ),
    query<{ n: string }>(`SELECT count(*) AS n FROM notifications WHERE NOT is_read`),
    query<ActivityRow>(`SELECT id, action, details, created_at FROM activity_logs ORDER BY created_at DESC LIMIT 8`),
  ]);

  const byStatus = Object.fromEntries(projects.map((r) => [r.status, Number(r.n)]));
  const f = finance[0] ?? {};

  return {
    activeClients: Number(clients[0]?.n ?? 0),
    projects: {
      upcoming: byStatus.upcoming ?? 0,
      on_board: byStatus.on_board ?? 0,
      in_progress: byStatus.in_progress ?? 0,
      completed: byStatus.completed ?? 0,
    },
    finance: {
      received: Number(f.total_received_inr ?? 0),
      pending: Number(f.total_pending_inr ?? 0),
      expenses: Number(f.total_expenses_paid_inr ?? 0),
      refunded: Number(f.total_refunded_inr ?? 0),
      net: Number(f.net_cash_position_inr ?? 0),
      profit: Number(profit[0]?.p ?? 0),
    },
    tasks,
    upcoming,
    notifications,
    unread: Number(unread[0]?.n ?? 0),
    activity,
  };
}

export async function getUnreadCount() {
  const r = await query<{ n: string }>(`SELECT count(*) AS n FROM notifications WHERE NOT is_read`);
  return Number(r[0]?.n ?? 0);
}
