# AlgoAura Business OS

Next.js + Supabase (Postgres). English only, times in IST.

## Setup
1. Supabase SQL Editor: run `db/schema.sql` once.
2. `cp .env.example .env.local` and paste your Supabase **transaction pooler** connection string into `DATABASE_URL`.
3. `npm install`
4. `npm run dev` → http://localhost:3000

For an existing database, run `db/remove-auth.sql` once to remove the old login tables.
For profit payouts on an existing database, run `db/add-profit-payouts.sql` in the Supabase SQL Editor.

## Deploy (Vercel)
Add `DATABASE_URL` as an environment variable, push, deploy.

## Built so far
Layout (sidebar, header), dashboard.
Next: Clients, Services & Deals, Projects, Finance, Expenses, Tasks, Credentials, ...
