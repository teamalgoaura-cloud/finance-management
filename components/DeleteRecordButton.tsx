"use client";

import type { FormEvent } from "react";

type Props = {
  action: () => void | Promise<void>;
  kind: "client" | "project" | "payment" | "task" | "expense" | "payout";
};

const LABELS: Record<Props["kind"], string> = {
  client: "client",
  project: "project",
  payment: "payment",
  task: "task",
  expense: "expense",
  payout: "payout",
};

export default function DeleteRecordButton({ action, kind }: Props) {
  const confirmDelete = (event: FormEvent<HTMLFormElement>) => {
    const related = kind === "client" || kind === "project"
      ? " Related records may also be deleted."
      : "";
    if (!window.confirm(`Delete this ${LABELS[kind]}? This cannot be undone.${related}`)) {
      event.preventDefault();
    }
  };

  return (
    <form action={action} onSubmit={confirmDelete}>
      <button type="submit" className="btn btn-danger">Delete</button>
    </form>
  );
}
