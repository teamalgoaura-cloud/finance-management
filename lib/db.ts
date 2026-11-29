import { Pool } from "pg";

// Server-only Postgres connection (Supabase "transaction pooler" string).
// Row Level Security is deny-all for public keys; this server connection is the only door.
const g = globalThis as unknown as { _aaPool?: Pool };

export const pool =
  g._aaPool ??
  new Pool({
    connectionString: process.env.DATABASE_URL,
    max: 5,
    ssl:
      process.env.DATABASE_SSL === "false"
        ? false
        : process.env.NODE_ENV === "production"
          ? { rejectUnauthorized: false }
          : undefined,
  });

if (process.env.NODE_ENV !== "production") g._aaPool = pool;

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export async function query<T = any>(text: string, params: unknown[] = []): Promise<T[]> {
  const res = await pool.query(text, params);
  return res.rows as T[];
}
