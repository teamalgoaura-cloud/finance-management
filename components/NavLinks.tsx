"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import {
  LayoutDashboard, ListChecks, Users, FolderKanban, Handshake, Wallet,
  Receipt, KeyRound, FileText, MessagesSquare, BarChart3, Settings,
} from "lucide-react";
import { NAV } from "@/lib/nav";

const ICONS = {
  dashboard: LayoutDashboard, tasks: ListChecks, clients: Users, projects: FolderKanban,
  deals: Handshake, finance: Wallet, expenses: Receipt, credentials: KeyRound,
  documents: FileText, activity: MessagesSquare, reports: BarChart3, settings: Settings,
};

export default function NavLinks() {
  const pathname = usePathname();
  const closeDrawer = () => {
    const t = document.getElementById("nav-toggle") as HTMLInputElement | null;
    if (t) t.checked = false;
  };

  return (
    <nav className="nav">
      {NAV.map((item) => {
        const Icon = ICONS[item.icon];
        const active = item.href === "/" ? pathname === "/" : pathname.startsWith(item.href);
        return (
          <Link key={item.href} href={item.href} onClick={closeDrawer}
                className={`nav-item${active ? " active" : ""}`}>
            <Icon size={18} strokeWidth={1.9} />
            <span>{item.label}</span>
          </Link>
        );
      })}
    </nav>
  );
}
