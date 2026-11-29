import Link from "next/link";
import { getDashboardData } from "@/lib/dashboard";
import { fmtDate, fmtDateTime, inr, longToday, todayIST } from "@/lib/format";

export const metadata = { title: "Dashboard · AlgoAura Business OS" };

function Stat({ label, value, tone }: { label: string; value: string | number; tone?: "good" | "bad" }) {
  return (
    <div className="card">
      <div className="stat-label">{label}</div>
      <div className={`stat-value${tone ? ` ${tone}` : ""}`}>{value}</div>
    </div>
  );
}

const PRIORITY_PILL: Record<string, string> = { urgent: "pill-red", high: "pill-amber", medium: "pill-blue", low: "pill-gray" };

export default async function Dashboard() {
  const d = await getDashboardData();
  const today = todayIST();
  const dueTag = (due: string | null) =>
    !due ? null : due < today ? <span className="pill pill-red">Overdue</span>
    : due === today ? <span className="pill pill-amber">Today</span>
    : <span className="pill pill-gray">Upcoming</span>;

  return (
    <>
      <div className="page-head">
        <h1>Dashboard</h1>
        <p>{longToday()}</p>
      </div>

      {/* Tasks & Notifications first */}
      <div className="grid grid-2">
        <section className="card">
          <div className="card-title">Tasks <Link href="/tasks">View all</Link></div>
          {d.tasks.length === 0 ? (
            <p className="empty">No tasks due this week. <Link href="/tasks">Add a task</Link></p>
          ) : (
            <div className="rows">
              {d.tasks.map((t) => (
                <div className="row" key={t.id}>
                  <div className="row-main"><b>{t.title}</b><span>{t.project_name ?? "General"}</span></div>
                  <span className={`pill ${PRIORITY_PILL[t.priority] ?? "pill-gray"}`}>{t.priority}</span>
                  <span className="row-date">{fmtDate(t.due)}</span>
                  {dueTag(t.due)}
                </div>
              ))}
            </div>
          )}
        </section>

        <section className="card">
          <div className="card-title">Notifications {d.unread > 0 && <span className="pill pill-red">{d.unread} unread</span>}</div>
          {d.notifications.length === 0 ? (
            <p className="empty">You&apos;re all caught up.</p>
          ) : (
            <div className="rows">
              {d.notifications.map((n) => (
                <div className="row" key={n.id}>
                  <div className="row-main"><b>{n.title}</b><span>{n.body}</span></div>
                  <span className="row-date">{fmtDateTime(n.created_at)}</span>
                </div>
              ))}
            </div>
          )}
        </section>
      </div>

      <h2 className="section-title">Business Overview</h2>
      <div className="grid grid-6">
        <Stat label="Active Clients" value={d.activeClients} />
        <Stat label="Upcoming Projects" value={d.projects.upcoming} />
        <Stat label="On Board Projects" value={d.projects.on_board} />
        <Stat label="In Progress Projects" value={d.projects.in_progress} />
        <Stat label="Completed Projects" value={d.projects.completed} />
        <Stat label="Pending Payments" value={inr(d.finance.pending)} />
      </div>

      <h2 className="section-title">Finance Overview</h2>
      <div className="grid grid-5">
        <Stat label="Total Received" value={inr(d.finance.received)} tone="good" />
        <Stat label="Total Pending" value={inr(d.finance.pending)} />
        <Stat label="Total Expenses Paid" value={inr(d.finance.expenses)} />
        <Stat label="Project Profit" value={inr(d.finance.profit)} tone={d.finance.profit < 0 ? "bad" : "good"} />
        <Stat label="Net Cash Position" value={inr(d.finance.net)} tone={d.finance.net < 0 ? "bad" : undefined} />
      </div>
      <p className="stat-label" style={{ marginTop: 8 }}>
        All amounts converted to INR at the rate saved on each record.{" "}
        <Link href="/finance#profit-payouts">View profit and payouts</Link>
      </p>

      <div className="grid grid-2" style={{ marginTop: 30 }}>
        <section className="card">
          <div className="card-title">Upcoming Activities</div>
          {d.upcoming.length === 0 ? (
            <p className="empty">Nothing due in the next 30 days.</p>
          ) : (
            <div className="rows">
              {d.upcoming.map((u, i) => (
                <div className="row" key={i}>
                  <div className="row-main"><b>{u.title}</b><span>{u.sub}</span></div>
                  <span className="pill pill-blue">{u.kind}</span>
                  <span className="row-date">{fmtDate(u.due)}</span>
                  {u.due < today && <span className="pill pill-red">Overdue</span>}
                </div>
              ))}
            </div>
          )}
        </section>

        <section className="card">
          <div className="card-title">Recent Activity <Link href="/activity">View all</Link></div>
          {d.activity.length === 0 ? (
            <p className="empty">Activity will appear here as you add clients, projects and payments.</p>
          ) : (
            <div className="rows">
              {d.activity.map((a) => (
                <div className="row" key={a.id}>
                  <div className="row-main"><b>{a.action.replace(/[._]/g, " ")}</b></div>
                  <span className="row-date">{fmtDateTime(a.created_at)}</span>
                </div>
              ))}
            </div>
          )}
        </section>
      </div>
    </>
  );
}
