// Waits for Postgres and prints how many application tables exist (0 = a fresh database).
// Exits 2 with the reason when the database refuses us outright (bad password, no such
// database), 1 when it never came up. Lives in packages/db so `pg` resolves.
import pg from 'pg';

const deadline = Date.now() + 180_000;
let last = '';
while (Date.now() < deadline) {
  const client = new pg.Client({ connectionString: process.env.DATABASE_URL, connectionTimeoutMillis: 5000 });
  try {
    await client.connect();
    const r = await client.query(
      "SELECT count(*)::int AS n FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE'");
    await client.end();
    console.log(r.rows[0].n);
    process.exit(0);
  } catch (e) {
    last = e instanceof Error ? e.message : String(e);
    await client.end().catch(() => {});
    if (/password authentication|does not exist|no pg_hba|invalid/i.test(last)) {
      console.error(last);
      process.exit(2);
    }
    await new Promise((r) => setTimeout(r, 3000));
  }
}
console.error(last || 'timed out');
process.exit(1);
