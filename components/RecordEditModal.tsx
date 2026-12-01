"use client";

import { useEffect, useState, type MouseEvent, type ReactNode } from "react";
import DeleteRecordButton from "./DeleteRecordButton";

type Props = {
  action: (formData: FormData) => void | Promise<void>;
  deleteAction: () => void | Promise<void>;
  kind: "client" | "project" | "payment" | "task" | "expense" | "payout";
  children: ReactNode;
};

export default function RecordEditModal({ action, deleteAction, kind, children }: Props) {
  const [open, setOpen] = useState(false);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") setOpen(false);
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open]);

  const closeOnBackdrop = (event: MouseEvent<HTMLDivElement>) => {
    if (event.target === event.currentTarget) setOpen(false);
  };

  return (
    <>
      <div className="record-actions">
        <button type="button" className="btn" onClick={() => setOpen(true)}>Edit</button>
        <DeleteRecordButton action={deleteAction} kind={kind} />
      </div>
      {open && (
        <div className="record-modal-backdrop" onMouseDown={closeOnBackdrop}>
          <section className="record-modal" role="dialog" aria-modal="true" aria-labelledby="record-modal-title">
            <div className="record-modal-heading">
              <h2 id="record-modal-title">Edit record</h2>
              <button type="button" className="record-modal-close" aria-label="Close" onClick={() => setOpen(false)}>&times;</button>
            </div>
            <form action={action} className="data-form">
              {children}
              <div className="data-form-actions">
                <button type="button" className="btn" onClick={() => setOpen(false)}>Cancel</button>
                <button className="btn btn-primary" type="submit">Save changes</button>
              </div>
            </form>
          </section>
        </div>
      )}
    </>
  );
}
