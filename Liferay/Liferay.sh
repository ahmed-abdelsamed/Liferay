#!/bin/bash

# Liferay DXP 7.4 Installation Script for Rocky Linux 9
# Run as: sudo bash install_liferay_74.sh

set -e  # Exit on any error

# Variables
LIFERAY_VERSION="2024.q3.0"
LIFERAY_HOME="/opt/liferay-dxp"
JAVA_VERSION="11"
LICENSE_FILE="activation-key-dxp-trial-7.4.xml"
LOG_FILE="/tmp/liferay_install.log"
DOMAIN="linkdev.local"
LIFERAY_NODES=("192.168.100.72")
NODE_NAMES=("liferay")
TOMCAT_DIR="${LIFERAY_HOME}/tomcat/"

# SSL Variables (modify as needed)
SSL_KEY_FILE="prod-mohap-key.key"
SSL_CERT_FILE="prod-mohap-cert.crt"
SSL_KEYSTORE_PASSWORD="Password!"
SSL_KEYSTORE_ALIAS="liferay-alias":wq
SSL_KEYSTORE_NAME="prod-mohap-key.p12"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Log function
log() {
    echo -e "${GREEN}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} $1" | tee -a "$LOG_FILE"
}

error() {
    echo -e "${RED}[$(date '+%Y-%m-%d %H:%M:%S')] ERROR:${NC} $1" | tee -a "$LOG_FILE"
    exit 1
}

warn() {
    echo -e "${YELLOW}[$(date '+%Y-%m-%d %H:%M:%S')] WARNING:${NC} $1" | tee -a "$LOG_FILE"
}

info() {
    echo -e "${BLUE}[$(date '+%Y-%m-%d %H:%M:%S')] INFO:${NC} $1" | tee -a "$LOG_FILE"
}

# Check if running as root
if [[ $EUID -ne 0 ]]; then
   error "This script must be run as root. Use: sudo $0"
fi

log "Starting Liferay DXP ${LIFERAY_VERSION} installation on Rocky Linux 9..."
log "Log file: $LOG_FILE"

# Function to check if a command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Function to wait for user confirmation
confirm() {
    read -p "$1 [y/N]: " -n 1 -r
    echo
    [[ $REPLY =~ ^[Yy]$ ]]
}

# Step 1: System Update and Configuration
log "Step 1: System Update and Configuration..."

# Update system
log "Updating system packages..."
dnf update -y

# Disable SELinux
log "Disabling SELinux..."
sed -i 's/^SELINUX=.*/SELINUX=disabled/g' /etc/selinux/config
log "SELINUX disabled. System reboot required for changes to take effect."

# Disable firewalld
log "Stopping and disabling firewalld..."
systemctl stop firewalld
systemctl disable firewalld

# Configure hosts file
log "Configuring /etc/hosts..."
echo "" | tee -a /etc/hosts
echo "# Liferay Cluster Nodes" | tee -a /etc/hosts
for i in "${!LIFERAY_NODES[@]}"; do
    echo "${LIFERAY_NODES[$i]} ${NODE_NAMES[$i]} ${NODE_NAMES[$i]}.${DOMAIN}" | tee -a /etc/hosts
done

# Get current hostname
CURRENT_HOSTNAME=$(hostname)
log "Current hostname: $CURRENT_HOSTNAME"

# Ask if user wants to set hostname
if confirm "Do you want to set hostname to match one of the Liferay nodes?"; then
    PS3="Select hostname: "
    select NODE_NAME in "${NODE_NAMES[@]}"; do
        if [[ -n $NODE_NAME ]]; then
            hostnamectl set-hostname $NODE_NAME
            log "Hostname set to: $NODE_NAME"
            break
        fi
    done
fi

# Step 2: Install Java
log "Step 2: Installing Java ${JAVA_VERSION}..."

# Check if Java is already installed
if command_exists java; then
    CURRENT_JAVA_VERSION=$(java -version 2>&1 | head -1 | cut -d'"' -f2)
    log "Java already installed: $CURRENT_JAVA_VERSION"
    if ! echo "$CURRENT_JAVA_VERSION" | grep -q "11"; then
        warn "Java version is not 11. Liferay DXP 7.4 requires Java 11."
        if confirm "Do you want to install Java 11?"; then
            dnf install -y java-11-openjdk-devel
        fi
    fi
else
    log "Installing Java 11..."
    dnf install -y java-11-openjdk-devel
fi

# Find Java installation paths
JAVA_HOME_PATH=/usr/lib/jvm/java-11-openjdk-11.0.25.0.9-7.el9.x86_64/
JRE_HOME_PATH=/usr/lib/jvm/jre-11-openjdk-11.0.25.0.9-7.el9.x86_64/

log "JAVA_HOME detected: $JAVA_HOME_PATH"
log "JRE_HOME detected: $JRE_HOME_PATH"

# Configure Java environment
log "Configuring Java environment variables..."

cat > /etc/profile.d/java_env.sh << EOF
# Java Environment Variables
export JAVA_HOME="${JAVA_HOME_PATH}"
export JRE_HOME="${JRE_HOME_PATH}"
export PATH="\$JAVA_HOME/bin:\$PATH"
EOF

# Source the environment file
source /etc/profile.d/java_env.sh

# Verify Java installation
if ! command_exists java; then
    error "Java installation failed!"
fi

log "Java installation verified: $(java -version 2>&1 | head -1)"

# Step 3: Prepare Liferay Installation Directory
log "Step 3: Preparing Liferay installation directory..."

# Create installation directory

cd /opt

# Check if Liferay already exists
if [[ -d "$LIFERAY_HOME" ]]; then
    warn "Liferay directory already exists at $LIFERAY_HOME"
    if confirm "Do you want to remove existing installation?"; then
        rm -rf "$LIFERAY_HOME"
        log "Existing Liferay installation removed."
    else
        log "Using existing Liferay installation."
        # Skip to configuration
        skip_download=true
    fi
fi

# Download Liferay if needed
if [[ ! $skip_download ]]; then
    log "Please download Liferay DXP ${LIFERAY_VERSION} manually and place it in /opt"
    log "Expected file: liferay-dxp-${LIFERAY_VERSION}.tar.gz"
    log "After downloading, run: tar liferay-dxp-${LIFERAY_VERSION}.tar.gz"
    
    if [[ -f "liferay-dxp-${LIFERAY_VERSION}.tar.gz" ]]; then
        log "Found Liferay DXP zip file, extracting..."
        tar xvf  "liferay-dxp-${LIFERAY_VERSION}.tar.gz"
    else
        info "Liferay DXP ${LIFERAY_VERSION} not found in /opt"
        info "Please download from: https://customer.liferay.com/downloads"
        info "Or use: wget [Liferay_DXP_URL] -O liferay-dxp-${LIFERAY_VERSION}.tar.gz"
        read -p "Press Enter to continue after downloading Liferay DXP..."
        
        if [[ -f "liferay-dxp-${LIFERAY_VERSION}.tar.gz" ]]; then
            log "Extracting Liferay DXP..."
            tar xvf "liferay-dxp-${LIFERAY_VERSION}.tar.gz"
        else
            error "Liferay DXP zip file not found. Please download it manually."
        fi
    fi
fi

# Verify Liferay directory
if [[ ! -d "$LIFERAY_HOME" ]]; then
    error "Liferay directory not found at $LIFERAY_HOME"
fi

log "Liferay installed at: $LIFERAY_HOME"

# Step 4: Configure Liferay Environment
log "Step 4: Configuring Liferay environment..."

# Add Liferay to environment
cat >> /etc/profile.d/java_env.sh << EOF

# Liferay Environment Variables
export LIFERAY_HOME="${LIFERAY_HOME}"
export PATH="\$LIFERAY_HOME:\$PATH"
EOF

source /etc/profile.d/java_env.sh

# Step 5: Configure Liferay Properties
log "Step 5: Configuring Liferay properties..."



# Step 6: Add License File
log "Step 6: Adding license file..."

# Check if license file exists
if [[ -f "$LICENSE_FILE" ]]; then
    cp "$LICENSE_FILE" "${LIFERAY_HOME}/deploy/"
    log "License file copied to deploy folder."
else
    warn "License file '$LICENSE_FILE' not found."
    info "Please place your license file in ${LIFERAY_HOME}/deploy/"
    info "You can download a trial license from: https://customer.liferay.com"
fi

# Step 7: Configure Tomcat
log "Step 7: Configuring Tomcat..."

# Check Tomcat directory
if [[ ! -d "$TOMCAT_DIR" ]]; then
    error "Tomcat directory not found at $TOMCAT_DIR"
fi

# Make scripts executable
chmod -R +x "${TOMCAT_DIR}/bin/"*.sh

# Configure Catalina properties
cat >> "${TOMCAT_DIR}/conf/catalina.properties" << 'EOF'

## Liferay DXP JVM Configuration
-Dfile.encoding=UTF-8
-Djava.net.preferIPv4Stack=true
-Dorg.apache.catalina.loader.WebappClassLoader.ENABLE_CLEAR_REFERENCES=false
-Duser.timezone=GMT
-Xms2560m
-Xmx2560m
EOF

# Configure JVM options for Tomcat
cat > "${TOMCAT_DIR}/bin/setenv.sh" << 'EOF'
#!/bin/sh

# Liferay DXP JVM Settings
CATALINA_OPTS="$CATALINA_OPTS -Dfile.encoding=UTF-8"
CATALINA_OPTS="$CATALINA_OPTS -Djava.net.preferIPv4Stack=true"
CATALINA_OPTS="$CATALINA_OPTS -Dorg.apache.catalina.loader.WebappClassLoader.ENABLE_CLEAR_REFERENCES=false"
CATALINA_OPTS="$CATALINA_OPTS -Duser.timezone=GMT"
CATALINA_OPTS="$CATALINA_OPTS -Xms2560m"
CATALINA_OPTS="$CATALINA_OPTS -Xmx2560m"
CATALINA_OPTS="$CATALINA_OPTS -XX:MaxMetaspaceSize=512m"
CATALINA_OPTS="$CATALINA_OPTS -XX:MetaspaceSize=256m"

# Set Liferay Home
LIFERAY_HOME="/opt/liferay-dxp-2024.q3.0"
EOF

chmod +x "${TOMCAT_DIR}/bin/setenv.sh"

# Step 8: SSL Configuration (Optional)
log "Step 8: SSL Configuration (Optional)..."

if confirm "Do you want to configure SSL for Liferay?"; then
    info "SSL Configuration requires certificate files."
    info "Please ensure you have the following files:"
    info "1. $SSL_KEY_FILE (decrypted private key)"
    info "2. $SSL_CERT_FILE (certificate)"
    
    if [[ -f "$SSL_KEY_FILE" && -f "$SSL_CERT_FILE" ]]; then
        log "Found SSL certificate files, configuring..."
        
        # Install keytool (Amazon Corretto)
        log "Installing keytool..."
        rpm --import https://yum.corretto.aws/corretto.key
        curl -L -o /etc/yum.repos.d/corretto.repo https://yum.corretto.aws/corretto.repo
        dnf install -y java-11-amazon-corretto-devel
        
        # Create PKCS12 file
        log "Creating PKCS12 file..."
        openssl pkcs12 -export \
            -in "$SSL_CERT_FILE" \
            -inkey "$SSL_KEY_FILE" \
            -out key.p12 \
            -passout pass:"$SSL_KEYSTORE_PASSWORD"
        
        # Get alias from PKCS12
        log "Getting certificate alias..."
        ALIAS=$(keytool -v -list -storetype pkcs12 -keystore key.p12 -storepass "$SSL_KEYSTORE_PASSWORD" 2>/dev/null | grep "Alias name" | head -1 | awk '{print $3}')
        
        if [[ -z "$ALIAS" ]]; then
            ALIAS="1"
            warn "Could not determine alias, using default: $ALIAS"
        fi
        
        # Convert to JKS
        log "Converting to JKS format..."
        keytool -importkeystore \
            -srckeystore key.p12 \
            -srcstoretype pkcs12 \
            -srcalias "$ALIAS" \
            -destkeystore "$SSL_KEYSTORE_NAME" \
            -deststoretype jks \
            -deststorepass "$SSL_KEYSTORE_PASSWORD" \
            -destalias "$SSL_KEYSTORE_ALIAS"
        
        # Move keystore to Tomcat conf
        mv "$SSL_KEYSTORE_NAME" "${TOMCAT_DIR}/conf/"
        
        # Configure server.xml for SSL
        log "Configuring Tomcat server.xml for SSL..."
        
        # Backup original server.xml
        cp "${TOMCAT_DIR}/conf/server.xml" "${TOMCAT_DIR}/conf/server.xml.backup"
        
        # Create SSL connector configuration
        SSL_CONNECTOR='<Connector port="8443" protocol="org.apache.coyote.http11.Http11NioProtocol"
            maxThreads="150" SSLEnabled="true" scheme="https" secure="true"
            keystoreFile="'"${TOMCAT_DIR}/conf/${SSL_KEYSTORE_NAME}"'" keystorePass="'"${SSL_KEYSTORE_PASSWORD}"'"
            clientAuth="false" sslProtocol="TLS"
            maxParameterCount="1000"
 />'
        
        # Insert SSL connector into server.xml
        sed -i "/Service name=\"Catalina\">/a\    $SSL_CONNECTOR" "${TOMCAT_DIR}/conf/server.xml"
        
        # Configure web.xml for SSL
        log "Configuring web.xml for SSL..."
        
        # Backup original web.xml
        cp "${TOMCAT_DIR}/conf/web.xml" "${TOMCAT_DIR}/conf/web.xml.backup"
        
        # Add security constraint before closing web-app tag
        SECURITY_CONSTRAINT='<security-constraint>
        <web-resource-collection>
            <web-resource-name>securedapp</web-resource-name>
            <url-pattern>/*</url-pattern>
        </web-resource-collection>
        <user-data-constraint>
            <transport-guarantee>CONFIDENTIAL</transport-guarantee>
        </user-data-constraint>
    </security-constraint>'
        
        # Insert security constraint
        sed -i "s|</web-app>|$SECURITY_CONSTRAINT\n</web-app>|" "${TOMCAT_DIR}/conf/web.xml"
        
        # Update portal properties for SSL
        log "Updating portal properties for SSL..."
        cat >> "${LIFERAY_HOME}/portal-ext.properties" << EOF

# SSL Configuration
company.security.auth.requires.https=true
session.enable.phishing.protection=false
web.server.protocol=https
web.server.https.port=8443
EOF
        
        log "SSL configuration completed."
    else
        warn "SSL certificate files not found. Skipping SSL configuration."
    fi
fi



# Step 11: Test Configuration
log "Step 11: Testing configuration..."

# Run configtest
log "Running Tomcat configuration test..."
cd "$TOMCAT_DIR/bin"
./configtest.sh

if [[ $? -eq 0 ]]; then
    log "âœ“ Configuration test passed"
else
    error "Configuration test failed. Please check logs."
fi

# Step 12: Start Liferay
log "Step 12: Starting Liferay DXP..."

if confirm "Do you want to start Liferay now?"; then
    log "Starting Liferay DXP..."
    cd /opt/liferay-dxp/tomcat/bin
    ./startup.sh
    
    log "Liferay is starting. Checking logs..."
    
    # Wait a bit and check logs
    sleep 10
    
    log "================================================"
    log "Liferay DXP ${LIFERAY_VERSION} Installation Complete!"
    log "================================================"
    log ""
    log "Installation Details:"
    log "  Liferay Home: $LIFERAY_HOME"
    log "  Java Home: $JAVA_HOME_PATH"
    log "  Tomcat Directory: $TOMCAT_DIR"
    log ""
    log "Access URLs:"
    log "  HTTP: http://$(hostname -I | awk '{print $1}'):8080"
    
    if [[ $configure_ssl == "yes" ]]; then
        log "  HTTPS: https://$(hostname -I | awk '{print $1}'):8443"
    fi
    
    log ""
    log "Configuration Files:"
    log "  Portal Properties: ${LIFERAY_HOME}/portal-ext.properties"
    log "  Setup Wizard: ${LIFERAY_HOME}/portal-setup-wizard.properties"
    log "  Elasticsearch Config: ${LIFERAY_HOME}/osgi/configs/com.liferay.portal.search.elasticsearch7.configuration.ElasticsearchConfiguration.config"
    log ""
    log "Logs:"
    log "  Tomcat Logs: ${TOMCAT_DIR}/logs/catalina.out"
    log "  Liferay Logs: ${LIFERAY_HOME}/logs"
    log ""
    log "Service Commands:"
    log "  Start: ${TOMCAT_DIR}/bin/startup.sh"
    log "  Stop: ${TOMCAT_DIR}/bin/shutdown.sh"
    log "  Restart: ${TOMCAT_DIR}/bin/shutdown.sh && ${TOMCAT_DIR}/bin/startup.sh"
    log "  Check Logs: tail -f ${TOMCAT_DIR}/logs/catalina.out"
    log ""
    log "Database Verification (if MariaDB was installed):"
    log "  mysql -u root -p"
    log "  USE lportal;"
    log "  SELECT * FROM Group_;  # Should show all groups"
    log "  SELECT * FROM User_;   # Should contain users"
    log ""
    log "Next Steps:"
    log "1. Complete the setup wizard at http://your-server:8080"
    log "2. Import your license file to ${LIFERAY_HOME}/deploy/"
    log "3. Configure additional settings in portal-ext.properties"
    log "4. Set up clustering if needed"
    log "================================================"
    
    # Show initial logs
    info "Showing last 50 lines of catalina.out..."
    tail -50 "${TOMCAT_DIR}/logs/catalina.out"
    
    # Offer to follow logs
    if confirm "Do you want to follow the logs in real-time?"; then
        tail -f "${TOMCAT_DIR}/logs/catalina.out"
    fi
else
    log "Liferay installation completed but not started."
    log "To start Liferay manually:"
    log "  cd $TOMCAT_DIR/bin"
    log "  ./startup.sh"
    log "  tail -f ../logs/catalina.out"
fi

log "Installation script completed successfully!"
log "Check $LOG_FILE for detailed logs."

# Reminder about SELinux
warn "REMINDER: SELinux has been disabled. A system reboot is required for this change to take effect."
if confirm "Do you want to reboot now?"; then
    log "Rebooting system..."
    reboot
fi
