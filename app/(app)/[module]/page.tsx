import { randomUUID } from "node:crypto";
import Link from "next/link";
import { notFound } from "next/navigation";
import { query } from "@/lib/db";
import { fmtDate, todayIST } from "@/lib/format";
import { MODULE_TITLES } from "@/lib/nav";
import { getProfitOverview, type ProfitOverview, type ProfitPayout } from "@/lib/profit";
import { createClientAction, createExpenseAction, createPaymentAction, createProjectAction, createTaskAction, deleteRecordAction, saveProfitPayoutAction, updateRecordAction } from "@/lib/data-actions";
import RecordEditModal from "@/components/RecordEditModal";

type Client = { id: string; client_name: string; client_type?: string | null; industry?: string | null; company_name: string | null; website?: string | null; email: string | null; phone: string | null; country?: string | null; state?: string | null; city?: string | null; address?: string | null; acquisition_source?: string | null; description?: string | null; notes?: string | null; status: string };
type Project = { id: string; client_id: string; project_name: string; description: string | null; client_name: string; status: string; priority: string; start_date: string | Date | null; deadline: string | Date | null };
type Payment = { id: string; project_id: string; amount: string; currency: string; payment_method: string; payment_date: string | Date; transaction_reference: string | null; notes: string | null; status: string; client_name: string; project_name: string };
type Task = { id: string; title: string; project_id: string | null; description: string | null; status: string; priority: string; due_date: string | Date | null; project_name: string | null };
type Expense = { id: string; title: string; project_id: string | null; total_amount: string; currency: string; expense_date: string | Date; due_date: string | Date | null; category: string | null; description: string | null; vendor_name: string | null; notes: string | null; project_name: string | null };
type Option = { id: string; label: string };

const Field = ({ label, type = "text", ...input }: { label: string } & React.ComponentProps<"input">) => (
  <label className="data-field">{label}<input type={type} step={type === "number" ? "any" : undefined} {...input} /></label>
);
const SelectField = ({ label, name, options, required, emptyLabel = "Select…" }: { label: string; name: string; options: Option[]; required?: boolean; emptyLabel?: string }) => (
  <label className="data-field">{label}<select name={name} required={required}><option value="">{emptyLabel}</option>{options.map((item) => <option key={item.id} value={item.id}>{item.label}</option>)}</select></label>
);
const TextArea = ({ label, name }: { label: string; name: string }) => <label className="data-field data-field-wide">{label}<textarea name={name} rows={3} /></label>;
const Submit = () => <div className="data-form-actions"><button className="btn btn-primary" type="submit">Save</button></div>;
const AddForm = ({ title, action, children }: { title: string; action: (data: FormData) => void | Promise<void>; children: React.ReactNode }) => (
  <section className="card data-add"><h2 className="card-title">{title}</h2><form action={action} className="data-form">{children}</form></section>
);
const Table = ({ headers, children }: { headers: string[]; children: React.ReactNode }) => (
  <div className="card data-list"><div className="data-table-wrap"><table><thead><tr>{headers.map((header) => <th key={header}>{header}</th>)}</tr></thead><tbody>{children}</tbody></table></div></div>
);
const EditField = ({ label, name, value, type = "text", required }: { label: string; name: string; value?: string | number | null; type?: string; required?: boolean }) => (
  <label className="data-field">{label}<input name={name} type={type} defaultValue={value ?? ""} required={required} step={type === "number" ? "any" : undefined} /></label>
);
const EditSelect = ({ label, name, value, options, emptyLabel = "Select..." }: { label: string; name: string; value?: string | null; options: Option[]; emptyLabel?: string }) => (
  <label className="data-field">{label}<select name={name} defaultValue={value ?? ""}><option value="">{emptyLabel}</option>{options.map((item) => <option key={item.id} value={item.id}>{item.label}</option>)}</select></label>
);
const EditTextArea = ({ label, name, value }: { label: string; name: string; value?: string | null }) => (
  <label className="data-field data-field-wide">{label}<textarea name={name} rows={3} defaultValue={value ?? ""} /></label>
);
const Empty = ({ colSpan }: { colSpan: number }) => <tr><td colSpan={colSpan} className="empty-cell">No records yet.</td></tr>;
const displayDate = (date: string | Date | null) => {
  if (!date) return "—";
  const datePart = date instanceof Date ? date.toISOString().slice(0, 10) : date.slice(0, 10);
  const parsed = new Date(`${datePart}T00:00:00`);
  return Number.isNaN(parsed.getTime())
    ? "—"
    : parsed.toLocaleDateString("en-IN", { day: "numeric", month: "short", year: "numeric" });
};
const dateInputValue = (date: string | Date | null) => date instanceof Date ? date.toISOString().slice(0, 10) : date?.slice(0, 10) ?? "";
const dateTimeInputValue = (date: string | Date | null) => date instanceof Date ? date.toISOString().slice(0, 16) : date?.slice(0, 16) ?? "";
const money = (amount: string, currency: string) => new Intl.NumberFormat("en-IN", { style: "currency", currency }).format(Number(amount));

function PayoutFields({ entry }: { entry?: ProfitPayout }) {
  return <>
    <Field label="Payout date" name="paid_on" type="date" defaultValue={entry?.paid_on ?? todayIST()} required />
    <Field label="Rishab received (INR)" name="rishab_amount_inr" type="number" defaultValue={entry?.rishab_amount_inr} min="0" max="999999999999.99" step="0.01" />
    <Field label="Aarti received (INR)" name="aarti_amount_inr" type="number" defaultValue={entry?.aarti_amount_inr} min="0" max="999999999999.99" step="0.01" />
    <EditTextArea label="Notes (optional)" name="notes" value={entry?.notes} />
  </>;
}

function ProfitPayouts({ overview, status }: { overview: ProfitOverview; status?: string }) {
  const { profit_inr, payouts } = overview;
  const stats = [{ label: "Net Profit", amount: profit_inr }];
  if (payouts) {
    stats.push(
      { label: "Rishab Received", amount: payouts.rishab_inr },
      { label: "Aarti Received", amount: payouts.aarti_inr },
      { label: "Profit Remaining", amount: payouts.remaining_inr },
    );
  }

  return <section id="profit-payouts" aria-labelledby="profit-payouts-title" className="profit-payouts">
    <h2 id="profit-payouts-title" className="section-title">Profit &amp; Payouts</h2>
    <div className="grid grid-4">
      {stats.map(({ label, amount }) => (
        <div className="card" key={label}>
          <div className="stat-label">{label}</div>
          <div className={`stat-value${Number(amount) < 0 ? " bad" : ""}`}>{money(amount, "INR")}</div>
        </div>
      ))}
    </div>
    <p className="stat-label profit-description">All-time profit is received payments minus refunds and recorded expenses.</p>
    {status === "saved" && <p className="form-success" role="status">Payout saved.</p>}
    {status === "deleted" && <p className="form-success" role="status">Payout deleted.</p>}
    {status === "invalid" && <p className="form-error profit-description" role="alert">Enter a valid date and at least one positive payout amount with up to two decimal places.</p>}
    {status === "missing" && <p className="form-error profit-description" role="alert">That payout could not be found.</p>}
    {payouts ? <>
      <AddForm title="Record a payout" action={saveProfitPayoutAction.bind(null, randomUUID(), "create")}>
        <PayoutFields />
        <Submit />
      </AddForm>
      <h3 className="card-title">Payout history</h3>
      <Table headers={["Date", "Rishab", "Aarti", "Notes", "Actions"]}>
        {payouts.history.length ? payouts.history.map((entry) => <tr key={entry.id}>
          <td>{fmtDate(entry.paid_on)}</td>
          <td>{money(entry.rishab_amount_inr, "INR")}</td>
          <td>{money(entry.aarti_amount_inr, "INR")}</td>
          <td className="payout-notes">{entry.notes || "—"}</td>
          <td><RecordEditModal action={saveProfitPayoutAction.bind(null, entry.id, "edit")} deleteAction={deleteRecordAction.bind(null, "payout", entry.id)} kind="payout">
            <PayoutFields entry={entry} />
          </RecordEditModal></td>
        </tr>) : <Empty colSpan={5} />}
      </Table>
    </> : <p className="card">Payout tracking requires a database update.</p>}
  </section>;
}

export default async function ModulePage({ params, searchParams }: { params: Promise<{ module: string }>; searchParams: Promise<{ created?: string; updated?: string; deleted?: string; error?: string; payout?: string }> }) {
  const { module } = await params;
  const { created, updated, deleted, error, payout } = await searchParams;
  const title = MODULE_TITLES[module];
  if (!title) notFound();

  let content: React.ReactNode;
  if (module === "clients") {
    const clients = await query<Client>("SELECT id, client_name, client_type, industry, company_name, website, email, phone, country, state, city, address, acquisition_source, description, notes, status FROM clients WHERE NOT is_archived ORDER BY created_at DESC LIMIT 100");
    content = <>
      <AddForm title="Add client" action={createClientAction}>
        <Field label="Client name" name="client_name" required /><Field label="Company" name="company_name" /><Field label="Email" name="email" type="email" /><Field label="Phone" name="phone" type="tel" />
        <Field label="Client type" name="client_type" placeholder="Individual or company" /><Field label="Industry" name="industry" /><Field label="Website" name="website" type="url" /><Field label="City" name="city" /><Field label="Country" name="country" /><TextArea label="Notes" name="notes" />
        <Submit />
      </AddForm>
      <Table headers={["Client", "Company", "Email", "Phone", "Status", "Actions"]}>{clients.length ? clients.map((c) => <tr key={c.id}>
        <td><b>{c.client_name}</b></td><td>{c.company_name || "-"}</td><td>{c.email || "-"}</td><td>{c.phone || "-"}</td><td>{c.status}</td>
        <td><RecordEditModal action={updateRecordAction.bind(null, "client", c.id)} deleteAction={deleteRecordAction.bind(null, "client", c.id)} kind="client">
          <EditField label="Client name" name="client_name" value={c.client_name} required /><EditField label="Company" name="company_name" value={c.company_name} />
          <EditField label="Email" name="email" type="email" value={c.email} /><EditField label="Phone" name="phone" type="tel" value={c.phone} />
          <EditField label="Client type" name="client_type" value={c.client_type} /><EditField label="Industry" name="industry" value={c.industry} />
          <EditField label="Website" name="website" type="url" value={c.website} /><EditField label="City" name="city" value={c.city} />
          <EditField label="State" name="state" value={c.state} /><EditField label="Country" name="country" value={c.country} />
          <EditField label="Address" name="address" value={c.address} /><EditField label="Acquisition source" name="acquisition_source" value={c.acquisition_source} />
          <EditField label="Status" name="status" value={c.status} /><EditTextArea label="Description" name="description" value={c.description} /><EditTextArea label="Notes" name="notes" value={c.notes} />
        </RecordEditModal></td>
      </tr>) : <Empty colSpan={6} />}</Table>
    </>;
  } else if (module === "projects") {
    const [projects, clients] = await Promise.all([
      query<Project>("SELECT p.id, p.client_id, p.project_name, p.description, p.start_date, c.client_name, p.status, p.priority, p.deadline FROM projects p JOIN clients c ON c.id=p.client_id WHERE NOT p.is_archived ORDER BY p.created_at DESC LIMIT 100"),
      query<Option>("SELECT id, client_name AS label FROM clients WHERE NOT is_archived ORDER BY client_name"),
    ]);
    content = <>
      <AddForm title="Add project" action={createProjectAction}>
        <SelectField label="Client" name="client_id" required options={clients} emptyLabel={clients.length ? "Choose a client…" : "Add a client first"} />
        <Field label="Project name" name="project_name" required /><SelectField label="Status" name="status" options={["upcoming", "on_board", "in_progress", "on_hold", "completed"].map((v) => ({ id: v, label: v.replaceAll("_", " ") }))} />
        <SelectField label="Priority" name="priority" options={["low", "medium", "high", "urgent"].map((v) => ({ id: v, label: v }))} /><Field label="Start date" name="start_date" type="date" /><Field label="Deadline" name="deadline" type="date" /><TextArea label="Description" name="description" />
        <Submit />
      </AddForm>
      <Table headers={["Project", "Client", "Status", "Priority", "Deadline", "Actions"]}>{projects.length ? projects.map((p) => <tr key={p.id}>
        <td><b>{p.project_name}</b></td><td>{p.client_name}</td><td>{p.status.replaceAll("_", " ")}</td><td>{p.priority}</td><td>{displayDate(p.deadline)}</td>
        <td><RecordEditModal action={updateRecordAction.bind(null, "project", p.id)} deleteAction={deleteRecordAction.bind(null, "project", p.id)} kind="project">
          <EditSelect label="Client" name="client_id" value={p.client_id} options={clients} emptyLabel="Choose a client" />
          <EditField label="Project name" name="project_name" value={p.project_name} required /><EditTextArea label="Description" name="description" value={p.description} />
          <EditSelect label="Status" name="status" value={p.status} options={["upcoming", "on_board", "in_progress", "on_hold", "completed"].map((v) => ({ id: v, label: v.replaceAll("_", " ") }))} />
          <EditSelect label="Priority" name="priority" value={p.priority} options={["low", "medium", "high", "urgent"].map((v) => ({ id: v, label: v }))} />
          <EditField label="Start date" name="start_date" type="date" value={dateInputValue(p.start_date)} /><EditField label="Deadline" name="deadline" type="date" value={dateInputValue(p.deadline)} />
        </RecordEditModal></td>
      </tr>) : <Empty colSpan={6} />}</Table>
    </>;
  } else if (module === "finance") {
    const [payments, projects, profit] = await Promise.all([
      query<Payment>("SELECT pay.id, pay.project_id, pay.amount, pay.currency, pay.payment_method, pay.payment_date, pay.transaction_reference, pay.notes, pay.status, c.client_name, p.project_name FROM payments pay JOIN clients c ON c.id=pay.client_id JOIN projects p ON p.id=pay.project_id ORDER BY pay.payment_date DESC LIMIT 100"),
      query<Option>("SELECT p.id, p.project_name || ' — ' || c.client_name AS label FROM projects p JOIN clients c ON c.id=p.client_id WHERE NOT p.is_archived ORDER BY p.project_name"),
      getProfitOverview(),
    ]);
    content = <>
      <ProfitPayouts overview={profit} status={payout} />
      <h2 className="section-title">Payments</h2>
      <AddForm title="Add payment" action={createPaymentAction}>
        <SelectField label="Project" name="project_id" required options={projects} emptyLabel={projects.length ? "Choose a project…" : "Add a project first"} /><Field label="Amount (INR)" name="amount" type="number" required />
        <SelectField label="Payment method" name="payment_method" options={["upi", "bank_transfer", "cash", "card", "cheque", "other"].map((v) => ({ id: v, label: v.replaceAll("_", " ") }))} />
        <SelectField label="Status" name="status" options={["received", "pending", "failed", "cancelled"].map((v) => ({ id: v, label: v }))} /><Field label="Payment date" name="payment_date" type="datetime-local" /><Field label="Transaction reference" name="transaction_reference" /><TextArea label="Notes" name="notes" />
        <Submit />
      </AddForm>
      <Table headers={["Date", "Client", "Project", "Amount", "Status", "Actions"]}>{payments.length ? payments.map((p) => <tr key={p.id}>
        <td>{displayDate(p.payment_date)}</td><td>{p.client_name}</td><td>{p.project_name}</td><td>{money(p.amount, p.currency)}</td><td>{p.status}</td>
        <td><RecordEditModal action={updateRecordAction.bind(null, "payment", p.id)} deleteAction={deleteRecordAction.bind(null, "payment", p.id)} kind="payment">
          <EditSelect label="Project" name="project_id" value={p.project_id} options={projects} emptyLabel="Choose a project" />
          <EditField label="Amount (INR)" name="amount" type="number" value={p.amount} required />
          <EditSelect label="Payment method" name="payment_method" value={p.payment_method} options={["upi", "bank_transfer", "cash", "card", "cheque", "other"].map((v) => ({ id: v, label: v.replaceAll("_", " ") }))} />
          <EditSelect label="Status" name="status" value={p.status} options={["received", "pending", "failed", "cancelled"].map((v) => ({ id: v, label: v }))} />
          <EditField label="Payment date" name="payment_date" type="datetime-local" value={dateTimeInputValue(p.payment_date)} />
          <EditField label="Transaction reference" name="transaction_reference" value={p.transaction_reference} /><EditTextArea label="Notes" name="notes" value={p.notes} />
        </RecordEditModal></td>
      </tr>) : <Empty colSpan={6} />}</Table>
    </>;
  } else if (module === "tasks") {
    const [tasks, projects] = await Promise.all([
      query<Task>("SELECT t.id, t.title, t.project_id, t.description, t.status, t.priority, t.due_date, p.project_name FROM tasks t LEFT JOIN projects p ON p.id=t.project_id ORDER BY t.created_at DESC LIMIT 100"),
      query<Option>("SELECT id, project_name AS label FROM projects WHERE NOT is_archived ORDER BY project_name"),
    ]);
    content = <>
      <AddForm title="Add task" action={createTaskAction}>
        <Field label="Task title" name="title" required /><SelectField label="Project (optional)" name="project_id" options={projects} emptyLabel="No project" />
        <SelectField label="Status" name="status" options={["todo", "in_progress", "review", "completed", "blocked"].map((v) => ({ id: v, label: v.replaceAll("_", " ") }))} /><SelectField label="Priority" name="priority" options={["low", "medium", "high", "urgent"].map((v) => ({ id: v, label: v }))} />
        <Field label="Due date" name="due_date" type="date" /><TextArea label="Description" name="description" /><Submit />
      </AddForm>
      <Table headers={["Task", "Project", "Status", "Priority", "Due date", "Actions"]}>{tasks.length ? tasks.map((t) => <tr key={t.id}>
        <td><b>{t.title}</b></td><td>{t.project_name || "-"}</td><td>{t.status.replaceAll("_", " ")}</td><td>{t.priority}</td><td>{displayDate(t.due_date)}</td>
        <td><RecordEditModal action={updateRecordAction.bind(null, "task", t.id)} deleteAction={deleteRecordAction.bind(null, "task", t.id)} kind="task">
          <EditField label="Task title" name="title" value={t.title} required /><EditSelect label="Project" name="project_id" value={t.project_id} options={projects} emptyLabel="No project" />
          <EditSelect label="Status" name="status" value={t.status} options={["todo", "in_progress", "review", "completed", "blocked"].map((v) => ({ id: v, label: v.replaceAll("_", " ") }))} />
          <EditSelect label="Priority" name="priority" value={t.priority} options={["low", "medium", "high", "urgent"].map((v) => ({ id: v, label: v }))} />
          <EditField label="Due date" name="due_date" type="date" value={dateInputValue(t.due_date)} /><EditTextArea label="Description" name="description" value={t.description} />
        </RecordEditModal></td>
      </tr>) : <Empty colSpan={6} />}</Table>
    </>;
  } else if (module === "expenses") {
    const [expenses, projects] = await Promise.all([
      query<Expense>("SELECT e.id, e.title, e.project_id, e.total_amount, e.currency, e.expense_date, e.due_date, e.category, e.description, e.vendor_name, e.notes, p.project_name FROM expenses e LEFT JOIN projects p ON p.id=e.project_id ORDER BY e.expense_date DESC LIMIT 100"),
      query<Option>("SELECT id, project_name AS label FROM projects WHERE NOT is_archived ORDER BY project_name"),
    ]);
    content = <>
      <AddForm title="Add expense" action={createExpenseAction}>
        <Field label="Expense title" name="title" required /><SelectField label="Related project" name="project_id" options={projects} emptyLabel="General expense (no project)" />
        <Field label="Amount (INR)" name="total_amount" type="number" required /><Field label="Category" name="category" /><Field label="Vendor" name="vendor_name" />
        <Field label="Expense date" name="expense_date" type="date" /><Field label="Due date" name="due_date" type="date" /><TextArea label="Description" name="description" /><TextArea label="Notes" name="notes" /><Submit />
      </AddForm>
      <Table headers={["Date", "Expense", "Category", "Project", "Amount", "Actions"]}>{expenses.length ? expenses.map((e) => <tr key={e.id}>
        <td>{displayDate(e.expense_date)}</td><td><b>{e.title}</b></td><td>{e.category || "-"}</td><td>{e.project_name || "-"}</td><td>{money(e.total_amount, e.currency)}</td>
        <td><RecordEditModal action={updateRecordAction.bind(null, "expense", e.id)} deleteAction={deleteRecordAction.bind(null, "expense", e.id)} kind="expense">
          <EditField label="Expense title" name="title" value={e.title} required /><EditSelect label="Related project" name="project_id" value={e.project_id} options={projects} emptyLabel="General expense (no project)" />
          <EditField label="Amount (INR)" name="total_amount" type="number" value={e.total_amount} required /><EditField label="Category" name="category" value={e.category} />
          <EditField label="Vendor" name="vendor_name" value={e.vendor_name} /><EditField label="Expense date" name="expense_date" type="date" value={dateInputValue(e.expense_date)} />
          <EditField label="Due date" name="due_date" type="date" value={dateInputValue(e.due_date)} /><EditTextArea label="Description" name="description" value={e.description} /><EditTextArea label="Notes" name="notes" value={e.notes} />
        </RecordEditModal></td>
      </tr>) : <Empty colSpan={6} />}</Table>
    </>;
  } else {
    content = <div className="card"><p className="empty">This module is not implemented yet.</p><Link href="/">Return to dashboard</Link></div>;
  }

  return <>
    <div className="page-head"><h1>{title}</h1><p>Manage {title.toLowerCase()}.</p></div>
    {(created || updated) && <p className="form-success" role="status">{updated ? "Changes saved successfully." : "Saved successfully."}</p>}
    {deleted && <p className="form-success" role="status">Record deleted.</p>}
    {error && <p className="form-error" role="alert">Please complete the required fields and try again.</p>}
    {content}
  </>;
}
