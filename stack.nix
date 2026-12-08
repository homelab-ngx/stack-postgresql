{
  config,
  lib,
  pkgs,
  ...
}:

# PostgreSQL 18 as a database server for LAN clients.
#
# Network access:
#   Port 5432 is forwarded from the LAN (and any addresses in POSTGRES_CLIENTS)
#   by the host's firewall, and linked stacks can reach port 5432 directly.
#   Every TCP/IP connection requires a SCRAM-SHA-256 password; local Unix socket
#   connections inside the stack use peer authentication (with root mapped to
#   the postgres superuser for stack-shell administration and setup).
#
# Configuration at start:
#   postgresql-configure.service runs after postgresql-setup.service on every
#   start or restart of postgresql.service. It sets the postgres superuser
#   password from /run/secrets/POSTGRES_PASSWORD and creates any databases
#   listed in /run/secrets/POSTGRES_DATABASES (comma- or whitespace-separated).
#   Existing databases are never dropped or modified.
#
# Backups:
#   services.postgresqlBackup runs pg_dumpall (zstd) daily and as the backup
#   prepare unit into /var/backup/postgresql/all.sql.zstd.

let
  pgPackage = pkgs.postgresql_18;
  psql = "${config.services.postgresql.finalPackage}/bin/psql";

  configure = pkgs.writeShellScript "postgresql-configure" ''
    set -euo pipefail

    pw_file=/run/secrets/POSTGRES_PASSWORD
    if [ ! -s "$pw_file" ]; then
      echo "postgresql-configure: POSTGRES_PASSWORD is missing or empty" >&2
      exit 1
    fi

    # Read the superuser password without placing it in process arguments.
    # With standard_conforming_strings = on, only single quotes need doubling.
    pw=$(<"$pw_file")
    q="'"
    escaped_pw=''${pw//"$q"/"$q$q"}
    printf "SET standard_conforming_strings = on;\nSET password_encryption = 'scram-sha-256';\nALTER ROLE postgres WITH PASSWORD '%s';\n" "$escaped_pw" \
      | ${psql} -v ON_ERROR_STOP=1 -q -U postgres -d postgres

    # Create any databases listed in POSTGRES_DATABASES. Never drop existing ones.
    dbs_file=/run/secrets/POSTGRES_DATABASES
    if [ -s "$dbs_file" ]; then
      raw_dbs=$(<"$dbs_file")
      raw_dbs=''${raw_dbs//,/ }
      set -f
      for db in $raw_dbs; do
        if [[ ! "$db" =~ ^[a-zA-Z_][a-zA-Z0-9_-]{0,62}$ ]]; then
          echo "postgresql-configure: invalid database name: $db" >&2
          exit 1
        fi
        if ! ${psql} -v ON_ERROR_STOP=1 -U postgres -d postgres -tAc \
          "SELECT 1 FROM pg_database WHERE datname = '$db'" | ${pkgs.gnugrep}/bin/grep -q '^1$'; then
          ${psql} -v ON_ERROR_STOP=1 -q -U postgres -d postgres -c "CREATE DATABASE \"$db\""
        fi
      done
      set +f
    fi
  '';
in
{
  # Pinned: a new major version needs a dump and restore.
  services.postgresql = {
    enable = true;
    package = pgPackage;
    enableTCPIP = true;

    settings = {
      password_encryption = "scram-sha-256";
    };

    # Replace nixpkgs' default pg_hba.conf (which allows md5 on loopback) so
    # every TCP/IP connection requires SCRAM-SHA-256.
    authentication = lib.mkForce ''
      # Local Unix socket connections inside the stack
      local all postgres peer map=postgres
      local all all      peer

      # Every network connection requires a SCRAM-SHA-256 password
      host  all all 0.0.0.0/0 scram-sha-256
      host  all all ::/0      scram-sha-256
    '';

    # Allow root inside the stack shell (and postgresql-configure) to connect
    # over the local Unix socket as the postgres superuser without a password.
    identMap = ''
      postgres root postgres
    '';
  };

  systemd.services.postgresql-configure = {
    description = "Configure PostgreSQL superuser password and databases";
    after = [ "postgresql-setup.service" ];
    requires = [ "postgresql-setup.service" ];
    partOf = [ "postgresql.service" ];
    wantedBy = [
      "postgresql.target"
      "postgresql.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = configure;
    };
  };

  # Full cluster dumps (roles, passwords and every database) compressed with
  # zstd. The manifest names postgresqlBackup.service as the backup prepare
  # unit so a backup run takes a fresh dump before copying.
  services.postgresqlBackup = {
    enable = true;
    backupAll = true;
    pgdumpAllOptions = "--clean --if-exists";
    location = "/var/backup/postgresql";
    compression = "zstd";
    startAt = "*-*-* 03:30:00";
  };

  # Keep zstd in the stack shell so operators can decompress dumps with zstdcat.
  environment.systemPackages = [ pkgs.zstd ];
}
