#!/usr/bin/env bash
set -Eeuo pipefail
PORT="${PORT:-10000}"
DB_NAME="${DB_NAME:-db_erp_rona}"
DB_USER="${DB_USER:-rona_app}"
DB_PASS="${DB_PASS:-}"
if [[ -z "$DB_PASS" ]]; then echo 'ERROR: DB_PASS environment variable is required.' >&2; exit 1; fi

# Render routes public HTTP traffic to the PORT environment variable.
sed -i "s/^Listen 80$/Listen ${PORT}/" /etc/apache2/ports.conf
sed -i "s/<VirtualHost \\*:80>/<VirtualHost *:${PORT}>/" /etc/apache2/sites-available/000-default.conf

mkdir -p /run/mysqld /var/lib/mysql
chown -R mysql:mysql /run/mysqld /var/lib/mysql
if [[ ! -d /var/lib/mysql/mysql ]]; then
  mariadb-install-db --user=mysql --datadir=/var/lib/mysql --auth-root-authentication-method=normal >/dev/null
fi

# Start local-only MariaDB. This is intentionally ephemeral and suitable only for a demo.
/usr/sbin/mariadbd --user=mysql --datadir=/var/lib/mysql --socket=/run/mysqld/mysqld.sock \
  --pid-file=/run/mysqld/mysqld.pid --bind-address=127.0.0.1 --port=3306 \
  --innodb-buffer-pool-size=64M --max-connections=25 --performance-schema=OFF \
  --skip-log-bin --character-set-server=utf8mb4 --collation-server=utf8mb4_unicode_ci &
DB_PID=$!
cleanup() { kill "$DB_PID" 2>/dev/null || true; }
trap cleanup EXIT
for i in $(seq 1 60); do
  if mariadb-admin --socket=/run/mysqld/mysqld.sock -uroot ping >/dev/null 2>&1; then break; fi
  sleep 1
done
mariadb-admin --socket=/run/mysqld/mysqld.sock -uroot ping >/dev/null

# Initialize the database only on a fresh filesystem. A Render restart/spin-down may reset it.
if ! mariadb --socket=/run/mysqld/mysqld.sock -uroot -Nse "SELECT SCHEMA_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME='${DB_NAME}'" | grep -q .; then
  mariadb --socket=/run/mysqld/mysqld.sock -uroot -e "CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci; CREATE USER IF NOT EXISTS '${DB_USER}'@'127.0.0.1' IDENTIFIED BY '${DB_PASS//\'/\'\'}'; GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'127.0.0.1'; FLUSH PRIVILEGES;"
  import_sql() { echo "Importing $1"; mariadb --socket=/run/mysqld/mysqld.sock -uroot < "/var/www/html/rona_kopi_patch/$1"; }
  import_sql database/001_schema_core.sql
  import_sql database/002_schema_erp_tables.sql
  import_sql database/003_functions_triggers.sql
  import_sql database/004_seed_data.sql
  import_sql database/005_sales_order_lines.sql
  import_sql database/006_below_cost_approval.sql
  import_sql database/007_finance_pin.sql
  import_sql database/008_finance_approvals.sql
  # 009_crm_pipeline.sql is intentionally skipped: README_SETUP.txt says it uses an incompatible CRM schema.
  import_sql database/010_promotions.sql
  import_sql database/011_backorder_priority.sql
  import_sql RonaKopi_CRM_Contacts_Migration.sql
  import_sql database/012_crm_lead_standards.sql
  import_sql database/013_login_security.sql
  import_sql database/014_contact_kyc.sql
  import_sql database/015_accounting_hardening.sql
  import_sql database/016_customer_payment_upgrade.sql
  import_sql database/017_finance_authorization_v2.sql
  import_sql database/018_fa2_transaction_staging.sql
  import_sql database/019_fa2_processor_state_upgrade.sql
  import_sql database/021_fa2_finance_token.sql
  import_sql database/023_contact_kyc_staging.sql
  import_sql database/024_contact_kyc_application_file_access.sql
  # Verification-only SQL files and conditional/manual migration 022 are not auto-executed.
  # Seed one Master demo login using a password stored only in Render environment variables.
  if [[ -z "${DEMO_ADMIN_PASSWORD:-}" ]]; then echo "ERROR: DEMO_ADMIN_PASSWORD environment variable is required." >&2; exit 1; fi
  DEMO_ADMIN_PASSWORD="$DEMO_ADMIN_PASSWORD" php /var/www/html/rona_kopi_patch/setup_auth.php
  rm -f /var/www/html/rona_kopi_patch/setup_auth.php
  mariadb --socket=/run/mysqld/mysqld.sock -uroot -e "CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS//\'/\'\'}'; GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost'; FLUSH PRIVILEGES;"
fi

# Create private upload directories with deny rules; no uploaded files survive a free-tier restart.
mkdir -p /var/www/html/rona_kopi_patch/private_uploads/contact_kyc /var/www/html/rona_kopi_patch/private_uploads/crm_proofs
printf 'Require all denied\n' > /var/www/html/rona_kopi_patch/private_uploads/contact_kyc/.htaccess
printf 'Require all denied\n' > /var/www/html/rona_kopi_patch/private_uploads/crm_proofs/.htaccess
chown -R www-data:www-data /var/www/html/rona_kopi_patch/private_uploads
exec apache2-foreground
