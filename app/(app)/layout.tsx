import Image from "next/image";
import Link from "next/link";
import { Bell, Menu, Plus } from "lucide-react";
import { getUnreadCount } from "@/lib/dashboard";
import NavLinks from "@/components/NavLinks";

export const dynamic = "force-dynamic";

const QUICK_ADD = [
  { label: "Add Client", href: "/clients" },
  { label: "Add Project", href: "/projects" },
  { label: "Add Payment", href: "/finance" },
  { label: "Add Task", href: "/tasks" },
  { label: "Add Expense", href: "/expenses" },
];

export default async function AppLayout({ children }: { children: React.ReactNode }) {
  const unread = await getUnreadCount();

  return (
    <div>
      <input id="nav-toggle" type="checkbox" className="nav-toggle" aria-hidden />
      <aside className="sidebar">
        <div className="brand">
          <Image src="/logo.png" alt="AlgoAura" width={497} height={429} priority />
        </div>
        <NavLinks />
      </aside>
      <label htmlFor="nav-toggle" className="scrim" />

      <div className="main">
        <header className="topbar">
          <label htmlFor="nav-toggle" className="menu-btn" aria-label="Open menu"><Menu size={22} /></label>
          <input className="search" placeholder="Search clients, projects, payments… (coming soon)" disabled />
          <div className="topbar-right">
            <details className="menu">
              <summary className="btn btn-primary"><Plus size={16} /> Quick Add</summary>
              <div className="menu-pop">
                {QUICK_ADD.map((q) => <Link key={q.label} href={q.href}>{q.label}</Link>)}
              </div>
            </details>
            <Link href="/tasks" className="icon-btn" aria-label="Notifications">
              <Bell size={18} />
              {unread > 0 && <span className="badge-dot">{unread > 99 ? "99+" : unread}</span>}
            </Link>
          </div>
        </header>
        <main className="content">{children}</main>
      </div>
    </div>
  );
}
