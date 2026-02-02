#!/bin/bash

# MariaDB 10.6 Installation Script for Rocky Linux 9
# Run as: sudo bash install_mariadb_10.6.sh

set -e  # Exit on any error

# Variables
MARIADB_ROOT_PASSWORD="Passw0rd!"
MARIADB_VERSION="10.6"
LOG_FILE="/tmp/mariadb_install.log"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Log function
log() {
    echo -e "${GREEN}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} $1" | tee -a "$LOG_FILE"
}

error() {
    echo -e "${RED}[$(date '+%Y-%m-%d %H:%M:%S')] ERROR:${NC} $1" | tee -a "$LOG_FILE"
    exit 1
}

# Check if running as root
if [[ $EUID -ne 0 ]]; then
   error "This script must be run as root. Use: sudo $0"
fi

log "Starting MariaDB 10.6 installation on Rocky Linux 9..."

# Step 1: Remove existing MariaDB/MySQL
log "Step 1: Removing existing MariaDB/MySQL installations..."
dnf remove -y mariadb-server mariadb mysql-server mysql mariadb-connector-c-config mariadb-c* 2>/dev/null || true
rm -rf /var/lib/mysql
rm -f /etc/my.cnf.d/server.cnf

# Step 2: Download and setup MariaDB repository
log "Step 2: Setting up MariaDB 10.6 repository..."
cd /tmp
curl -LsS -O https://downloads.mariadb.com/MariaDB/mariadb_repo_setup || error "Failed to download repository setup script"
chmod +x mariadb_repo_setup

# Run repository setup
./mariadb_repo_setup --mariadb-server-version="$MARIADB_VERSION" --os-type=rhel --os-version=9 || {
    error "Repository setup failed. Creating repository manually..."
    
    # Create repo file manually
    cat > /etc/yum.repos.d/mariadb.repo << 'EOF'
[mariadb-main]
name = MariaDB Server
baseurl = https://mirror.mariadb.org/yum/10.6/rhel/9/x86_64
gpgkey = https://mirror.mariadb.org/yum/RPM-GPG-KEY-MariaDB
gpgcheck = 1
enabled = 1
module_hotfixes = 1

[mariadb-maxscale]
name = MariaDB MaxScale
baseurl = https://mirror.mariadb.org/yum/maxscale/latest/rhel/9/x86_64
gpgkey = https://mirror.mariadb.org/yum/RPM-GPG-KEY-MariaDB-MaxScale
gpgcheck = 1
enabled = 0
EOF
}

# Clean up script
rm -f mariadb_repo_setup

# Step 3: Import GPG keys
log "Step 3: Importing GPG keys..."
rpm --import https://mirror.mariadb.org/yum/RPM-GPG-KEY-MariaDB 2>/dev/null || true

# Step 4: Clean and update cache
log "Step 4: Updating package cache..."
dnf clean all
dnf makecache

# Step 5: Check available packages
log "Step 5: Checking available MariaDB packages..."
dnf --disablerepo="*" --enablerepo="mariadb-main" list available MariaDB-server 2>/dev/null || {
    # Try alternative repository
    log "Trying alternative repository..."
    cat > /etc/yum.repos.d/mariadb.repo << 'EOF'
[mariadb]
name = MariaDB 10.6
baseurl = https://mirror.kumi.systems/mariadb/yum/10.6/rhel/9/x86_64
gpgkey = https://mirror.kumi.systems/mariadb/yum/RPM-GPG-KEY-MariaDB
gpgcheck = 1
enabled = 1
EOF
    dnf clean all
    dnf makecache
}

# Step 6: Install MariaDB
log "Step 6: Installing MariaDB 10.6..."
if dnf install -y MariaDB-server MariaDB-client MariaDB-common --enablerepo=mariadb-main --disablerepo="*"; then
    log "MariaDB installed successfully from mariadb-main repo"
elif dnf install -y MariaDB-server MariaDB-client MariaDB-common --enablerepo=mariadb; then
    log "MariaDB installed successfully from mariadb repo"
else
    # Last resort: Try installing just mariadb-server from AppStream
    log "Trying to install from AppStream..."
    dnf module reset mariadb -y
    dnf module install mariadb:10.6 -y || dnf install -y mariadb-server mariadb
fi

# Step 7: Start and enable MariaDB
log "Step 7: Starting MariaDB service..."
systemctl enable --now mariadb
systemctl status mariadb --no-pager

# Step 8: Wait for MariaDB to be ready
log "Step 8: Waiting for MariaDB to be ready..."
for i in {1..30}; do
    if [[ -S /var/lib/mysql/mysql.sock ]]; then
        log "MariaDB socket found"
        break
    fi
    if [[ $i -eq 30 ]]; then
        error "MariaDB socket not found after 30 seconds"
    fi
    sleep 1
done

# Give MariaDB extra time to initialize
sleep 3

# Step 9: Secure MariaDB installation
log "Step 9: Securing MariaDB installation..."

# Check if root password is already set
if ! mysql -u root -e "SELECT 1;" &>/dev/null; then
    log "Setting root password..."
    mysql -u root <<EOF
SET PASSWORD FOR 'root'@'localhost' = PASSWORD('$MARIADB_ROOT_PASSWORD');
FLUSH PRIVILEGES;
EOF
fi

# Run security commands
mysql -u root -p"$MARIADB_ROOT_PASSWORD" <<EOF 2>/dev/null || mysql -u root <<EOF
-- Remove anonymous users
DELETE FROM mysql.user WHERE User='';

-- Remove remote root access
DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');

-- Remove test database
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';

-- Create a new admin user (optional)
-- CREATE USER 'admin'@'localhost' IDENTIFIED BY '${MARIADB_ROOT_PASSWORD}';
-- GRANT ALL PRIVILEGES ON *.* TO 'admin'@'localhost' WITH GRANT OPTION;

FLUSH PRIVILEGES;
EOF

# Step 10: Configure MariaDB
log "Step 10: Configuring MariaDB..."

# Create custom configuration
cat > /etc/my.cnf.d/server.cnf << 'EOF'
[mysqld]
# Network
bind-address = 0.0.0.0
port = 3306

# Character set
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci

# InnoDB Settings
innodb_buffer_pool_size = 256M
innodb_log_file_size = 128M
innodb_file_per_table = 1
innodb_flush_log_at_trx_commit = 2

# Security
local-infile = 0
skip_name_resolve = 1

# Performance
max_connections = 100
thread_cache_size = 8
table_open_cache = 2000

# Logging
log_error = /var/log/mariadb/mariadb.log
slow_query_log = 1
slow_query_log_file = /var/log/mariadb/slow-queries.log
long_query_time = 2

# Binary Logging (for replication, disable if not needed)
# log_bin = /var/log/mariadb/mariadb-bin
# expire_logs_days = 10
# max_binlog_size = 100M

[client]
default-character-set = utf8mb4

[mysql]
default-character-set = utf8mb4
EOF

# Set proper permissions
chown root:mysql /etc/my.cnf.d/server.cnf
chmod 640 /etc/my.cnf.d/server.cnf

# Step 11: Restart MariaDB
log "Step 11: Restarting MariaDB with new configuration..."
systemctl restart mariadb
sleep 2

# Step 12: Verify installation
log "Step 12: Verifying installation..."

# Check version
VERSION=$(mysql -u root -p"$MARIADB_ROOT_PASSWORD" -e "SELECT VERSION();" 2>/dev/null | tail -1)
if [[ -n "$VERSION" ]]; then
    log "✓ MariaDB successfully installed: $VERSION"
else
    error "Failed to verify MariaDB installation"
fi

# Test connection
if mysql -u root -p"$MARIADB_ROOT_PASSWORD" -e "SELECT 1;" &>/dev/null; then
    log "✓ MariaDB connection test successful"
else
    error "MariaDB connection test failed"
fi

# Step 13: Configure firewall (optional)
read -p "Do you want to open MariaDB port (3306) in firewall? [y/N]: " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    log "Configuring firewall..."
    if command -v firewall-cmd &>/dev/null; then
        firewall-cmd --permanent --add-port=3306/tcp
        firewall-cmd --reload
        log "✓ Firewall configured"
    else
        log "Firewall-cmd not found, skipping firewall configuration"
    fi
fi

# Step 14: Create a test database (optional)
read -p "Do you want to create a test database? [y/N]: " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    TEST_DB_NAME="testdb_$(date +%s)"
    mysql -u root -p"$MARIADB_ROOT_PASSWORD" -e "CREATE DATABASE $TEST_DB_NAME;"
    mysql -u root -p"$MARIADB_ROOT_PASSWORD" -e "SHOW DATABASES LIKE '$TEST_DB_NAME';" | grep -q "$TEST_DB_NAME" && \
        log "✓ Test database '$TEST_DB_NAME' created successfully"
fi

# Step 15: Display connection information
log "================================================"
log "MariaDB 10.6 Installation Complete!"
log "================================================"
log "Root Password: $MARIADB_ROOT_PASSWORD"
log "Socket: /var/lib/mysql/mysql.sock"
log "Config: /etc/my.cnf.d/server.cnf"
log "Logs: /var/log/mariadb/mariadb.log"
log ""
log "To connect: mysql -u root -p"
log "To check status: systemctl status mariadb"
log "================================================"

log "Installation completed successfully! Check $LOG_FILE for details."
