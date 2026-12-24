# Whodunit

Run the party game of villagers and hidden werewolves from your phone, with
the game up on the TV and everyone's role on their own phone.

- **The GM** (you) signs in and runs the game from a phone: who's at the
  table and where they sit, dealing the roles, calling each role at night
  with one tap per choice, the vote, and fixing mistakes.
- **The TV** opens `/watch/<your username>`: no sign-in, easy to type with
  a remote. It shows the code to join, then the night and day, who's out
  and what happened, and who won. Never anything secret.
- **Players** go to `/play` on their phones and type the four-letter code
  from the TV. No account: they tap their name (or add themselves, with a
  photo) and their phone shows their role, with its rules, and only theirs.

Every game is **Werewolf or Mafia**: same rules, different names (the
village and the werewolves, a Seer and a Healer; or the town and the Mafia,
an Investigator and a Doctor). Pick when you make the game. English and
Spanish.

Votes work like Among Us: everyone starts on Skip, and Skip counts. The
person with the most votes goes out only with more votes than Skip.

Accounts are invite-only and sign-in supports passkeys, emailed sign-in
links, passwords and two-step verification, from the
[Hearth Auth](https://github.com/midnightslicer/hearth-auth) gem. Built with
Rails 8.1 and SQLite in the [Hearth](https://github.com/midnightslicer/hearth)
design system. Ships as one Docker container; deploy it with Docker Compose
or Kamal.

## Run it on a server in two minutes

With Docker installed:

```sh
git clone https://github.com/midnightslicer/whodunit.git && cd whodunit
docker compose up -d --build
docker compose logs web | grep -A2 "setup code"
```

Open http://localhost:3000 (or the machine's address), enter the setup code
from the log, then create your account (or, moving from another server,
restore its backup zip instead: see [Backups](#backups)).
That's all the configuration there is: secrets are generated on first boot and
kept in the `storage` volume with the database.

Then invite anyone else who runs games from **Admin > Invitations**. Each invite is a
single-use link that lasts a week; if email isn't set up you get the link to
send by text or chat instead.

Optional settings go in a `.env` file next to `compose.yml`:

| Variable | What it does |
| --- | --- |
| `APP_URL` | Public address used in email links, e.g. `https://whodunit.example.com`; its host is then the only one accepted (plus `APP_HOSTS`) |
| `FORCE_SSL=true` | Set when a reverse proxy serves the app over https. Compose defaults to `false` (plain http on a LAN, so cookies aren't https-only) |
| `APP_HOSTS` | Extra hostnames to accept (comma separated), e.g. a LAN name. With neither this nor `APP_URL` set, any Host header is accepted |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD`, `SMTP_FROM` | Email, if you'd rather not enter it in Admin > Settings |
| `TRUSTED_PROXIES` | Only behind a proxy or CDN on a public address (Cloudflare, say): its IP ranges, comma separated, so sign-in rate limits count each visitor rather than the proxy. Kamal's `config/deploy.yml` already lists Cloudflare's. Not needed for Kamal, Docker or a LAN proxy on their own |
| `APP_NAME` | The app's name before an admin changes it (default "Whodunit") |

**https matters.** Passkeys and the copy buttons only work over https (or on
`http://localhost`). On plain http over a LAN the app still works with
passwords; put Caddy, Traefik or Tailscale in front to get the rest.

### Email

Admin > Settings takes any SMTP server (your email provider, Resend, Postmark,
Mailgun...) and has a **Send test email** button. Email is used for exactly
invitations, sign-in links and password resets. Players never need email. Without SMTP, invitations give you a link to pass on, and an admin
can make a password reset link from Admin > People.

### Deploy with Kamal (a VPS with a domain)

You need Docker and the Ruby from `.ruby-version` on your machine
(`bundle install` gets Kamal), SSH access to the server, and a container
registry account.

1. Point a DNS name at the server.
2. Copy the example settings and fill them in. `config/deploy.yml` reads
   them, so you don't need to edit it.

   ```sh
   cp .env.kamal.example .env.kamal
   chmod 600 .env.kamal
   ```

   | Variable | What it is |
   | --- | --- |
   | `DEPLOY_SERVER` | The server's hostname or IP, as you'd SSH to it |
   | `DEPLOY_DOMAIN` | The DNS name from step 1, without `https://`. Sets the certificate, `APP_URL` and Host header checking |
   | `KAMAL_REGISTRY_USERNAME` | Your registry user; the image is `<user>/werewolf` |
   | `KAMAL_REGISTRY_PASSWORD` | A registry token (on GitHub, a classic token with `write:packages`) |

   Optional: `DEPLOY_SSH_USER` (default `root`), `DEPLOY_ARCH` (`amd64`, or
   `arm64` for a Raspberry Pi or ARM VPS), `KAMAL_REGISTRY_SERVER` (default
   `ghcr.io`).

3. Deploy:

   ```sh
   source .env.kamal
   bin/kamal setup     # first time: installs Docker on the server, gets a certificate
   bin/kamal deploy    # every time after
   bin/kamal setup-code
   ```

   Then open `https://<your domain>/setup` and enter the code.

`bin/kamal logs`, `bin/kamal console` and `bin/kamal backup` are there too.

## Backups

Everything lives in the `storage` volume: the SQLite database, profile photos
and the generated secret. **Admin > Backup** downloads it all as one zip
(`bin/rails backup:create` does the same from a shell).

To move servers, set up the new one fresh and choose **Restore a backup** on
its setup page instead of creating an account. Everyone signs in with their
usual email and password. Passkeys keep working only if the address is the
same, and two-step verification needs setting up again on a server with a
different secret.

To roll a server in use back to a backup, use **Restore a backup** at the
bottom of **Admin > Backup**. It overwrites the whole database (every
account, game and photo), so it asks you to type `RESTORE` and
confirm, checks the zip first, and saves a copy of what was there in
`storage/backups/before-restore-*.zip` in case it was a mistake. You're
signed out afterwards; everyone signs in with the accounts from the backup.
The server keeps its own address for emailed links, even if the backup came
from somewhere else.
`bin/rails "backup:restore[path/to/backup.zip]"` only works on a server with
no accounts.

A backup holds every role ever dealt, games in progress included. Keep it
somewhere as safe as the server itself (the `before-restore` copies too).

## Develop

```sh
bin/setup          # gems, npm packages, database; then starts bin/dev
bin/dev           # Rails on :3400 and esbuild watching app/javascript
bin/rails test     # the test suite
bin/ci             # rubocop, bundler-audit, npm audit, brakeman, tests, seeds
```

In development there's no setup code, and email opens in your browser
(letter_opener). `bin/rails db:seed` on an empty development database makes
a game master with a game ready to deal (accounts and password are in
`db/seeds.rb`). See [AGENTS.md](AGENTS.md) for how the code fits together.
