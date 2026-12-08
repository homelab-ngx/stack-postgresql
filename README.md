# stack-postgresql

[PostgreSQL](https://www.postgresql.org) 18 as a database server for clients
on your LAN, as a stack for
[homelab-ngx](https://github.com/homelab-ngx/homelab-ngx).

Other stacks keep their own databases as before. This stack is for machines on
your network, or other stacks you link to it, that need a PostgreSQL server on
port 5432. Every TCP connection requires a `scram-sha-256` password.

## Getting started

1. Add the stack: `homelab stacks add github:homelab-ngx/stack-postgresql`, or
   Add stack on the dashboard's Stacks page.
2. Set `POSTGRES_PASSWORD` to the password for the `postgres` superuser.
3. Optionally set `POSTGRES_DATABASES` to a comma- or space-separated list of
   databases to create at start.
4. Optionally set `POSTGRES_CLIENTS` to also allow connections from the VPN,
   the tailnet or specific IPv4 addresses.
5. Approve the grants and start the stack.
6. Connect from a LAN machine on port 5432: `psql -h <host address> -U postgres`.

The host's firewall forwards port 5432 from the LAN (and any addresses in
`POSTGRES_CLIENTS`) to the stack. Connections from anywhere else are dropped.

## Creating databases and users

For an application database with its own login, connect as `postgres` and
create a role and a database owned by it:

```sql
CREATE USER myapp WITH PASSWORD 'choose-a-strong-password';
CREATE DATABASE myapp OWNER myapp;
```

You can run `psql` from any allowed client (`psql -h <host address> -U postgres`)
or inside the stack shell (`homelab stacks shell postgresql`, then
`psql -U postgres`). Inside the stack shell, root connects over the local Unix
socket with peer authentication and needs no password.

`POSTGRES_DATABASES` creates each listed database if it does not exist yet,
owned by `postgres`. Names must start with a letter or underscore and use only
letters, digits, underscores and hyphens, up to 63 characters. Removing a name
from `POSTGRES_DATABASES` leaves the database in place.

Changing `POSTGRES_PASSWORD` and restarting `postgresql.service` (or the stack)
updates the `postgres` superuser password. Passwords for other roles stay as
you set them in PostgreSQL.

## Connecting from other stacks

A stack cannot reach another stack until you link them. Link a client stack
with `homelab stacks link add <client stack> postgresql`, or on the client
stack's page. The client stack then resolves `postgresql` on port 5432 and
authenticates with a `scram-sha-256` password like any other TCP client.

## Backups and restore

The stack keeps the live database cluster in `/var/lib/postgresql/18` and
writes a full cluster dump (roles, password hashes and every database) with
`pg_dumpall --clean --if-exists` to `/var/backup/postgresql/all.sql.zstd`
daily at 03:30. When `/var/backup/postgresql` is included in a backup, the
backup run starts `postgresqlBackup.service` first so the dump is current.

To restore from `/var/backup/postgresql/all.sql.zstd`, copy the dump file back
into the stack if needed, start the stack, open `homelab stacks shell postgresql`,
and pipe it to `psql`:

```sh
zstdcat /var/backup/postgresql/all.sql.zstd | psql -U postgres -d postgres
```

Restart `postgresql.service` afterwards if you want the current
`POSTGRES_PASSWORD` variable to override the restored `postgres` password.

## Limits

- Pinned to PostgreSQL 18. A future major version upgrade requires a dump and
  restore.
- Connections on port 5432 use plain TCP with no TLS.
- The port grant forwards IPv4 clients only.
- `POSTGRES_DATABASES` creates databases owned by `postgres` and never drops
  existing ones.

<!-- manifest:start -->
<!-- Made from homelab-stack.json. Change the manifest, not these lines. -->

PostgreSQL relational database server for LAN clients.

## Services

- [PostgreSQL](https://www.postgresql.org) (`postgresql.service`): Open source object-relational database system.

## Grants

You approve each of these before the stack starts.

- Port: 5432/tcp on the host to port 5432 in the stack, from the LAN of the host, the addresses you give in `POSTGRES_CLIENTS`. PostgreSQL connections from the LAN and optional extra clients.

## Variables

| Name | Kind | Required | Default | Description |
| --- | --- | --- | --- | --- |
| `POSTGRES_PASSWORD` | secret | yes |  | Password for the postgres superuser. Applied on every start. |
| `POSTGRES_DATABASES` | env | no |  | Optional comma- or space-separated list of databases to create on start. Existing databases are never dropped. |
| `POSTGRES_CLIENTS` | address | no |  | Who else may connect on port 5432, besides the LAN: the VPN, the tailnet or other addresses. |

## Backup

The stack recommends these folders. None is backed up until you add it to a backup.

- Database dumps: `/var/backup/postgresql` in the stack.

A backup run starts `postgresqlBackup.service` in the stack and waits for it before it copies.

## Health

An update is kept when all of this holds, and rolled back when it does not.

- `postgresql.service` is active.
- `postgresql-configure.service` is active.

Manifest version 1.1, built with nixpkgs `nixos-unstable`. Runs on [homelab-ngx](https://github.com/homelab-ngx/homelab-ngx).

<!-- manifest:end -->

## License

MIT, see [LICENSE](LICENSE).
