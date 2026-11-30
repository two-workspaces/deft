# Deft's own image, pinned to a release. The wrapper adds what Railway needs: Caddy on the
# one public port in front of Deft's web app (3000) and API (3001), the database set up or
# upgraded on start, the owner created from variables before the site opens, uploads on
# the volume, and a notice page instead of a crash loop.
FROM ghcr.io/maneek21/deft:0.3.0-preview.157

RUN apk add --no-cache caddy \
    # Deft writes the public URL into its built web files on every start, in place. Keep
    # the untouched copies so a changed domain is written into fresh ones on the next boot.
    && cd /app/apps/web && grep -rlF '__DEFT_' .next | while read -r f; do \
         mkdir -p "/app/.railway-pristine/$(dirname "$f")" && cp -p "$f" "/app/.railway-pristine/$f"; done \
    && rm -rf /app/uploads /app/apps/api/uploads \
    && ln -s /data /app/uploads && ln -s /data /app/apps/api/uploads

COPY --chmod=0755 railway-entrypoint.sh /usr/local/bin/railway-entrypoint.sh
COPY railway-db.mjs /app/packages/db/railway-db.mjs
COPY railway-owner.mjs /app/railway-owner.mjs
WORKDIR /app
ENTRYPOINT ["/usr/local/bin/railway-entrypoint.sh"]
CMD []
