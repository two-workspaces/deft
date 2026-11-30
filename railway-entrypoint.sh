#!/bin/sh
# Railway entrypoint for Deft. Checks the variables, sets up or upgrades the database,
# starts Deft's web app and API on their usual internal ports, creates the owner from
# variables, and only then opens the public port through Caddy. Any setup problem shows
# a notice page instead of a crash loop.
set -u
cd /app
PORT="${PORT:-8080}"

notice() {
  echo "railway: Deft did not start: $1" >&2
  mkdir -p /tmp/notice
  msg="$(printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"
  cat > /tmp/notice/index.html <<HTML
<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Deft needs one fix</title>
<body style="font:16px/1.5 system-ui,sans-serif;max-width:40rem;margin:4rem auto;padding:0 1rem;color:#222">
<h1 style="font-size:1.4rem">Deft did not start</h1>
<p>$msg</p>
<p>Fix it in the Railway dashboard: open the Deft service, then Variables. The service
redeploys after you save, and this page goes away once Deft starts.</p></body>
HTML
  cat > /tmp/notice/Caddyfile <<CADDY
{
	admin off
	auto_https off
}
:$PORT {
	root * /tmp/notice
	header Cache-Control no-store
	rewrite * /index.html
	file_server
}
CADDY
  exec caddy run --config /tmp/notice/Caddyfile --adapter caddyfile
}

secret_ok() { [ "${#1}" -ge 32 ]; }
[ -n "${DATABASE_URL:-}" ] || notice "DATABASE_URL is empty. It should point at the Postgres service."
secret_ok "${JWT_SECRET:-}" || notice "JWT_SECRET must be a random value of at least 32 characters."
secret_ok "${JWT_REFRESH_SECRET:-}" || notice "JWT_REFRESH_SECRET must be a random value of at least 32 characters."
[ "${JWT_SECRET}" != "${JWT_REFRESH_SECRET}" ] || notice "JWT_SECRET and JWT_REFRESH_SECRET must be different."
secret_ok "${ENCRYPTION_KEY:-}" || notice "ENCRYPTION_KEY must be a random value of at least 32 characters. If Deft already holds AI keys, set it back to the old value or they can't be read."
case "${PUBLIC_URL:-}" in
  https://?*|http://?*) PUBLIC_URL="${PUBLIC_URL%/}" ;;
  *) notice "PUBLIC_URL must be the address people open Deft at, starting with https://. It is \"${PUBLIC_URL:-}\"." ;;
esac

# The browser talks to the web app and the API on one origin; Caddy splits the paths.
export NEXT_PUBLIC_APP_URL="$PUBLIC_URL" NEXT_PUBLIC_API_URL="$PUBLIC_URL" NEXT_PUBLIC_WS_URL="$PUBLIC_URL"
export NODE_ENV=production API_PORT=3001 DEFT_SELF_HOSTED=true DEFT_INVITE_TRUSTED_PROXIES=127.0.0.1
export DEFT_SOURCE_CODE_URL="${DEFT_SOURCE_CODE_URL:-https://github.com/Maneek21/Deft/tree/v0.3.0-preview.157}"

# Fresh copies of the built web files that carry the public URL (see the Dockerfile).
(cd /app/.railway-pristine && find . -type f -exec cp -p {} /app/apps/web/{} \;)

tables="$(node /app/packages/db/railway-db.mjs 2>/tmp/db-err)"
case $? in
  0) ;;
  2) notice "Postgres refused the connection: $(head -c 300 /tmp/db-err). Check DATABASE_URL." ;;
  *) notice "Deft can't reach its database: $(head -c 300 /tmp/db-err). Check that the Postgres service is running." ;;
esac

if [ "$tables" = "0" ]; then
  ADMIN_EMAIL="$(printf '%s' "${ADMIN_EMAIL:-}" | tr -d '[:space:]')"
  echo "$ADMIN_EMAIL" | grep -Eq '^[^@]+@[^@]+\.[^@]+$' || notice "ADMIN_EMAIL must be an email address; it is \"$ADMIN_EMAIL\". The owner signs in with it, and the workspace is created once it is fixed."
  ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
  [ "${#ADMIN_PASSWORD}" -ge 8 ] || notice "ADMIN_PASSWORD must be at least 8 characters."
  export ADMIN_EMAIL
  echo "railway: fresh database, creating Deft's tables"
  pnpm --silent db:push-full && pnpm --silent db:seed || notice "Setting up the database failed, and Deft will not use a half-built one; the deploy logs show why. Deft only accepts the exact pgvector image this template pins, so keep the Postgres service on it, empty its volume and redeploy."
else
  echo "railway: upgrading Deft's database ($tables tables)"
  pnpm --silent db:upgrade || notice "Upgrading the database failed; the deploy logs show why. Nothing was changed by this page."
fi

# Deft's API listens on PORT before API_PORT, which would put it on the public port ahead
# of Caddy and the owner step (a stranger could claim the workspace). Hide PORT from it.
env -u PORT sh /app/scripts/docker-entrypoint.sh &
deft=$!

if ! node /app/railway-owner.mjs; then
  kill -TERM "$deft" 2>/dev/null; wait "$deft" 2>/dev/null
  notice "Creating the owner failed; the deploy logs show why."
fi

cat > /tmp/Caddyfile <<CADDY
{
	admin off
	auto_https off
	servers {
		trusted_proxies static private_ranges 100.64.0.0/10
	}
}
:$PORT {
	encode zstd gzip
	@api path /health /health/* /api/* /socket.io/* /.well-known/* /oauth/*
	handle @api {
		reverse_proxy 127.0.0.1:3001
	}
	handle {
		reverse_proxy 127.0.0.1:3000
	}
}
CADDY
caddy run --config /tmp/Caddyfile --adapter caddyfile &
caddy=$!
echo "railway: Deft is open at $PUBLIC_URL"

trap 'kill -TERM "$deft" "$caddy" 2>/dev/null; wait "$deft"; exit 0' TERM INT
while kill -0 "$deft" 2>/dev/null && kill -0 "$caddy" 2>/dev/null; do sleep 2; done
kill -TERM "$deft" "$caddy" 2>/dev/null
wait "$deft"
exit 1
