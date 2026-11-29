// All dates/times in the app are shown in Indian Standard Time.
export const TZ = "Asia/Kolkata";

const inrFmt = new Intl.NumberFormat("en-IN", { style: "currency", currency: "INR", maximumFractionDigits: 0 });
export const inr = (n: number | string | null | undefined) => inrFmt.format(Number(n ?? 0));

/** Today's date in IST as YYYY-MM-DD */
export const todayIST = () => new Date().toLocaleDateString("en-CA", { timeZone: TZ });

/** Format a YYYY-MM-DD string (no timezone shifting) */
export function fmtDate(d: string | null | undefined) {
  if (!d) return "—";
  return new Date(`${d.slice(0, 10)}T00:00:00Z`).toLocaleDateString("en-IN", {
    day: "numeric", month: "short", year: "numeric", timeZone: "UTC",
  });
}

export const fmtDateTime = (d: string | Date) =>
  new Date(d).toLocaleString("en-IN", {
    day: "numeric", month: "short", hour: "numeric", minute: "2-digit", timeZone: TZ,
  });

export const longToday = () =>
  new Date().toLocaleDateString("en-IN", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: TZ });
