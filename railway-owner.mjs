// Creates the owner through Deft's own signup, on the local API, before Caddy opens the
// public port. Deft gives the workspace to whoever signs up first, so on a public address
// that would otherwise be a race with strangers. Does nothing once a workspace exists.
const api = 'http://127.0.0.1:3001';
const deadline = Date.now() + 300_000;
while (true) {
  try {
    const r = await fetch(`${api}/health`);
    if (r.ok) break;
  } catch {}
  if (Date.now() > deadline) { console.error('railway: the Deft API did not come up'); process.exit(1); }
  await new Promise((r) => setTimeout(r, 2000));
}
const has = await (await fetch(`${api}/api/auth/has-workspace`)).json();
if (has.hasWorkspace) process.exit(0);
const r = await fetch(`${api}/api/auth/signup`, {
  method: 'POST',
  headers: { 'content-type': 'application/json' },
  body: JSON.stringify({
    name: process.env.ADMIN_NAME || 'Owner',
    email: process.env.ADMIN_EMAIL,
    password: process.env.ADMIN_PASSWORD,
    org_name: process.env.WORKSPACE_NAME || 'My Workspace',
  }),
});
if (!r.ok) {
  console.error(`railway: creating the owner failed: HTTP ${r.status} ${await r.text()}`);
  process.exit(1);
}
console.log(`railway: created the owner ${process.env.ADMIN_EMAIL} and the workspace "${process.env.WORKSPACE_NAME || 'My Workspace'}"`);
