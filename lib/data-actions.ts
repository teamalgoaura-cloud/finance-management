"use server";

import { redirect } from "next/navigation";
import { query } from "./db";

const value = (data: FormData, key: string) => String(data.get(key) ?? "").trim();
const optional = (data: FormData, key: string) => value(data, key) || null;

export async function createClientAction(data: FormData) {
  const name = value(data, "client_name");
  if (!name) redirect("/clients?error=required");
  await query(
    `INSERT INTO clients (client_name, company_name, email, phone, client_type, industry, website, city, country, notes, created_by)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
    [name, optional(data, "company_name"), optional(data, "email"), optional(data, "phone"), optional(data, "client_type"), optional(data, "industry"), optional(data, "website"), optional(data, "city"), optional(data, "country"), optional(data, "notes"), null],
  );
  redirect("/clients?created=1");
}

export async function createProjectAction(data: FormData) {
  const clientId = value(data, "client_id");
  const name = value(data, "project_name");
  if (!clientId || !name) redirect("/projects?error=required");
  await query(
    `INSERT INTO projects (client_id, project_name, description, status, priority, start_date, deadline, created_by)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
    [clientId, name, optional(data, "description"), value(data, "status") || "upcoming", value(data, "priority") || "medium", optional(data, "start_date"), optional(data, "deadline"), null],
  );
  redirect("/projects?created=1");
}

export async function createPaymentAction(data: FormData) {
  const projectId = value(data, "project_id");
  const amount = Number(value(data, "amount"));
  if (!projectId || !Number.isFinite(amount) || amount <= 0) redirect("/finance?error=required");
  await query(
    `INSERT INTO payments (project_id, client_id, amount, currency, exchange_rate, payment_method, payment_date, transaction_reference, status, notes, created_by)
     SELECT p.id, p.client_id, $2, 'INR', 1, $3, COALESCE($4::timestamptz, now()), $5, $6, $7, $8
       FROM projects p WHERE p.id = $1`,
    [projectId, amount, value(data, "payment_method") || "upi", optional(data, "payment_date"), optional(data, "transaction_reference"), value(data, "status") || "received", optional(data, "notes"), null],
  );
  redirect("/finance?created=1");
}

export async function saveProfitPayoutAction(id: string, mode: "create" | "edit", data: FormData) {
  const paidOn = value(data, "paid_on");
  const rishab = value(data, "rishab_amount_inr") || "0";
  const aarti = value(data, "aarti_amount_inr") || "0";
  const amountFormat = /^\d{1,12}(?:\.\d{1,2})?$/;
  const date = new Date(`${paidOn}T00:00:00Z`);
  if (
    !/^[1-9]\d{3}-\d{2}-\d{2}$/.test(paidOn) ||
    Number.isNaN(date.getTime()) ||
    date.toISOString().slice(0, 10) !== paidOn ||
    !amountFormat.test(rishab) ||
    !amountFormat.test(aarti) ||
    (Number(rishab) === 0 && Number(aarti) === 0)
  ) {
    redirect("/finance?payout=invalid#profit-payouts");
  }

  const values = [id, paidOn, rishab, aarti, optional(data, "notes")];
  if (mode === "create") {
    await query(
      `INSERT INTO public.profit_payouts (id, paid_on, rishab_amount_inr, aarti_amount_inr, notes)
       VALUES ($1, $2, $3, $4, $5) ON CONFLICT (id) DO NOTHING`,
      values,
    );
  } else {
    const updated = await query<{ id: string }>(
      `UPDATE public.profit_payouts
          SET paid_on = $2, rishab_amount_inr = $3, aarti_amount_inr = $4, notes = $5
        WHERE id = $1 RETURNING id`,
      values,
    );
    if (!updated.length) redirect("/finance?payout=missing#profit-payouts");
  }

  redirect("/finance?payout=saved#profit-payouts");
}

export async function createTaskAction(data: FormData) {
  const title = value(data, "title");
  if (!title) redirect("/tasks?error=required");
  await query(
    `INSERT INTO tasks (title, project_id, description, priority, status, due_date, created_by)
     VALUES ($1,$2,$3,$4,$5,$6,$7)`,
    [title, optional(data, "project_id"), optional(data, "description"), value(data, "priority") || "medium", value(data, "status") || "todo", optional(data, "due_date"), null],
  );
  redirect("/tasks?created=1");
}

export async function createExpenseAction(data: FormData) {
  const title = value(data, "title");
  const amount = Number(value(data, "total_amount"));
  if (!title || !Number.isFinite(amount) || amount < 0) redirect("/expenses?error=required");
  await query(
    `INSERT INTO expenses (title, project_id, category, description, vendor_name, total_amount, currency, exchange_rate, expense_date, due_date, notes, created_by)
     VALUES ($1,$2,$3,$4,$5,$6,'INR',1,COALESCE($7::date,CURRENT_DATE),$8,$9,$10)`,
    [title, optional(data, "project_id"), optional(data, "category"), optional(data, "description"), optional(data, "vendor_name"), amount, optional(data, "expense_date"), optional(data, "due_date"), optional(data, "notes"), null],
  );
  redirect("/expenses?created=1");
}

export async function updateRecordAction(kind: string, id: string, data: FormData) {
  switch (kind) {
    case "client": {
      const name = value(data, "client_name");
      if (!name) redirect("/clients?error=required");
      await query(
        `UPDATE clients SET client_name=$1, company_name=$2, email=$3, phone=$4,
          client_type=$5, industry=$6, website=$7, city=$8, country=$9, notes=$10,
          state=$11, address=$12, acquisition_source=$13, description=$14, status=$15, updated_at=now()
         WHERE id=$16`,
        [name, optional(data, "company_name"), optional(data, "email"), optional(data, "phone"), optional(data, "client_type"), optional(data, "industry"), optional(data, "website"), optional(data, "city"), optional(data, "country"), optional(data, "notes"), optional(data, "state"), optional(data, "address"), optional(data, "acquisition_source"), optional(data, "description"), value(data, "status") || "active", id],
      );
      redirect("/clients?updated=1");
    }
    case "project": {
      const clientId = value(data, "client_id");
      const name = value(data, "project_name");
      if (!clientId || !name) redirect("/projects?error=required");
      await query(
        `UPDATE projects SET client_id=$1, project_name=$2, description=$3, status=$4,
          priority=$5, start_date=$6, deadline=$7, updated_at=now() WHERE id=$8`,
        [clientId, name, optional(data, "description"), value(data, "status") || "upcoming", value(data, "priority") || "medium", optional(data, "start_date"), optional(data, "deadline"), id],
      );
      redirect("/projects?updated=1");
    }
    case "payment": {
      const projectId = value(data, "project_id");
      const amount = Number(value(data, "amount"));
      if (!projectId || !Number.isFinite(amount) || amount <= 0) redirect("/finance?error=required");
      await query(
        `UPDATE payments pay SET project_id=p.id, client_id=p.client_id, amount=$2,
          payment_method=$3, payment_date=COALESCE($4::timestamptz, now()),
          transaction_reference=$5, status=$6, notes=$7, updated_at=now()
         FROM projects p WHERE p.id=$1 AND pay.id=$8`,
        [projectId, amount, value(data, "payment_method") || "upi", optional(data, "payment_date"), optional(data, "transaction_reference"), value(data, "status") || "received", optional(data, "notes"), id],
      );
      redirect("/finance?updated=1");
    }
    case "task": {
      const title = value(data, "title");
      if (!title) redirect("/tasks?error=required");
      await query(
        `UPDATE tasks SET title=$1, project_id=$2, description=$3, priority=$4,
          status=$5, due_date=$6, updated_at=now() WHERE id=$7`,
        [title, optional(data, "project_id"), optional(data, "description"), value(data, "priority") || "medium", value(data, "status") || "todo", optional(data, "due_date"), id],
      );
      redirect("/tasks?updated=1");
    }
    case "expense": {
      const title = value(data, "title");
      const amount = Number(value(data, "total_amount"));
      if (!title || !Number.isFinite(amount) || amount < 0) redirect("/expenses?error=required");
      await query(
        `UPDATE expenses SET title=$1, project_id=$2, category=$3, description=$4,
          vendor_name=$5, total_amount=$6, expense_date=COALESCE($7::date,CURRENT_DATE),
          due_date=$8, notes=$9, updated_at=now() WHERE id=$10`,
        [title, optional(data, "project_id"), optional(data, "category"), optional(data, "description"), optional(data, "vendor_name"), amount, optional(data, "expense_date"), optional(data, "due_date"), optional(data, "notes"), id],
      );
      redirect("/expenses?updated=1");
    }
    default:
      redirect("/");
  }
}

export async function deleteRecordAction(kind: string, id: string) {
  switch (kind) {
    case "client":
      await query("DELETE FROM clients WHERE id=$1", [id]);
      redirect("/clients?deleted=1");
    case "project":
      await query("DELETE FROM projects WHERE id=$1", [id]);
      redirect("/projects?deleted=1");
    case "payment":
      await query("DELETE FROM payments WHERE id=$1", [id]);
      redirect("/finance?deleted=1");
    case "task":
      await query("DELETE FROM tasks WHERE id=$1", [id]);
      redirect("/tasks?deleted=1");
    case "expense":
      await query("DELETE FROM expenses WHERE id=$1", [id]);
      redirect("/expenses?deleted=1");
    case "payout":
      await query("DELETE FROM public.profit_payouts WHERE id=$1", [id]);
      redirect("/finance?payout=deleted#profit-payouts");
    default:
      redirect("/");
  }
}
