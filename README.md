# Skrifari

A headless, API-first, multi-site CMS. JavaScript only (ES modules + JSDoc), Fastify, MongoDB, Redis. Apache-2.0.
The admin UI will be built on [Athena UI](https://github.com/csabatibortoth/athena-ui) (MIT, a versioned npm dependency).

**Status: 0.1.1 (a patch of the first release: a look of its own for the admin, Athena UI 2.14.0), for development and evaluation. Not yet recommended for production.** See `LICENSE`, `NOTICE`, `TRADEMARKS.md`, `CONTRIBUTING.md`, `THIRD_PARTY_NOTICES.md`.

## Layout

```
apps/api        the API server (Fastify): config, database + migrations, Redis, sessions, users / languages / sites / domains, audit log, jobs, events, OpenAPI
apps/admin      the admin app: plain ES modules on Athena UI, no build step, served by the API under /admin/
packages/       shared packages (later)
scripts/        check-dco.mjs (the DCO sign-off check used by CI)
```

## Develop

Needs Node.js 22 or later, MongoDB and Redis (for example from Docker).

```
npm install
cp .env.example .env        # development defaults work without edits; .env is never committed
npm run migrate             # applies the database migrations (idempotent)
npm run dev                 # http://127.0.0.1:3000/health  /ready  /openapi.json  /admin/
printf '%s' 'a long password' | npm run create-admin -w @skrifari/api -- you@example.com "Your Name"   # the first administrator (password from stdin)
npm run check               # lint + format check + tests (they need MongoDB at 127.0.0.1:27017 and Redis at 127.0.0.1:6379; override with SKRIFARI_TEST_MONGODB_URI and SKRIFARI_TEST_REDIS_URL)
npm run test:e2e            # Playwright (npx playwright install chromium first)
docker compose up --build   # the whole stack (needs REDIS_PASSWORD and SKRIFARI_SESSION_SECRET in .env)
```

Environment variables are loaded by your shell or process manager (the API does not read `.env` itself; use `node --env-file=.env` if you want that).

## Install on a server (installer)

Debian 12 or 13, or Ubuntu 24.04. From an unpacked release archive (or a checkout), as root:

```
sudo deploy/install.sh --host 192.0.2.10 --admin-email you@example.com
```

It installs Node.js 24 (asks before replacing another version), MongoDB 9.0 and Redis when they are missing (an installed MongoDB is used as
it is), writes `/etc/skrifari/skrifari.env` with new secrets, sets up the hardened `skrifari` service and creates the first administrator.
`--mongo-auth` turns on authentication of the local MongoDB (recommended wherever others have access to the machine); `--mongo-uri` and
`--redis-url` use external services. `sudo deploy/update.sh` from a newer version backs up, switches over and goes back by itself when the
new version does not become ready (database migrations are not undone). `sudo deploy/uninstall.sh` removes the service and keeps the data.

Automatic deployment (a development server with a CI runner): `sudo deploy/setup-ci-deploy.sh --repo https://git.example/you/skrifari.git`
once; the CI job then runs `sudo -n /usr/local/sbin/skrifari-deploy`, which fetches the branch itself and runs the update. Nothing fetched runs as root: run the setup again when the scripts in `deploy/` change. Whoever can push to that branch still decides what the service runs, so protect it.

HTTPS is the job of a reverse proxy; allow the API port only from it. For nginx:

```
location / {
    proxy_pass http://192.0.2.10:3000;
    proxy_set_header Host $host;                  # required: sign-in compares it with the Origin of the browser
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
}
```

The API does not trust forwarded headers yet, so the audit log shows the proxy's address.

## Install a release by hand

A release is `skrifari-<version>.tar.gz` with a `.sha256` file. It needs Node.js 24.7 or later, MongoDB and Redis.

```
sha256sum -c skrifari-<version>.tar.gz.sha256
tar xzf skrifari-<version>.tar.gz && cd skrifari-<version>
npm ci --omit=dev --ignore-scripts
export SKRIFARI_HOST=127.0.0.1 SKRIFARI_MONGODB_URI=mongodb://127.0.0.1:27017/skrifari SKRIFARI_REDIS_URL=redis://127.0.0.1:6379
export SKRIFARI_SESSION_SECRET="$(openssl rand -base64 48)"     # keep it: a new secret signs everybody out
npm run migrate
printf '%s' 'a long password' | npm run create-admin -w @skrifari/api -- you@example.com "Your Name"
npm start                                                       # http://127.0.0.1:3000/health  /ready  /admin/
```

Put a TLS reverse proxy in front of it: the session cookie is `Secure`.

With Docker instead: set `REDIS_PASSWORD` and `SKRIFARI_SESSION_SECRET` in `.env`, then

```
docker compose up --build -d
docker compose exec api node apps/api/src/database/migrate-cli.js
printf '%s' 'a long password' | docker compose exec -T api node apps/api/src/cli/create-admin.js you@example.com "Your Name"
```

## Build a release

On a clean work tree after `npm ci`: `node scripts/release.mjs` writes the archive and its checksum to `dist/`. It takes committed files only.

## Configuration fails closed

`NODE_ENV` unset means production. In production the API refuses to start unless `SKRIFARI_HOST`, `SKRIFARI_MONGODB_URI`, `SKRIFARI_REDIS_URL`
and `SKRIFARI_SESSION_SECRET` are set, and the secret is at least 32 characters and not a known placeholder. Development binds to `127.0.0.1` only.

## Endpoints

- `GET /health` liveness. `GET /ready` readiness (503 and which dependency is down, never why). `GET /openapi.json` the OpenAPI 3 document.

## Security design (M1)

Argon2id passwords; server-side sessions in Redis (random id in an HttpOnly, SameSite=Strict cookie, `__Host-` and Secure in production; only a hash of the id is stored); the id changes at every login and
a password, role or state change ends all sessions of that user; Origin check plus a CSRF token (kept in memory by the admin, never in storage) on every state-changing request; JSON Schema validation that refuses
unknown fields; roles checked on the server; an audit log. Rate limiting, MFA, per-site roles and tenant isolation come in M2.

## Contributing

Commits need a DCO sign-off (`git commit -s`), see `CONTRIBUTING.md`.
