// Exact sidebar structure from the design document.
export const NAV = [
  { label: "Dashboard", href: "/", icon: "dashboard" },
  { label: "Tasks & Notifications", href: "/tasks", icon: "tasks" },
  { label: "Clients", href: "/clients", icon: "clients" },
  { label: "Projects", href: "/projects", icon: "projects" },
  { label: "Services & Deals", href: "/services-deals", icon: "deals" },
  { label: "Finance", href: "/finance", icon: "finance" },
  { label: "Expenses", href: "/expenses", icon: "expenses" },
  { label: "Credentials & Access", href: "/credentials", icon: "credentials" },
  { label: "Documents & Contracts", href: "/documents", icon: "documents" },
  { label: "Communication & Activity", href: "/activity", icon: "activity" },
  { label: "Reports & Analytics", href: "/reports", icon: "reports" },
  { label: "Settings", href: "/settings", icon: "settings" },
] as const;

export const MODULE_TITLES: Record<string, string> = Object.fromEntries(
  NAV.filter((n) => n.href !== "/").map((n) => [n.href.slice(1), n.label]),
);
