FROM frappe/erpnext:v16.61.0

# ZATCA CLI + JRE, pinned to exactly what the app's own "Setup ZATCA CLI" button
# downloads (ksa_compliance/zatca_cli.py: DEFAULT_CLI_VERSION / JRE_URL_TEMPLATE).
# Java 11 is mandatory: the ZATCA SDK signs with secp256k1, dropped from later JDKs.
# These sit outside sites/ (a runtime volume), so redeploys and volume resets can't
# wipe them. Point ZATCA Business Settings at them:
#   zatca_cli_path = /home/frappe/zatca-tools/cli/bin/zatca-cli
#   java_home      = /home/frappe/zatca-tools/jre
USER root
ENV JAVA_HOME=/home/frappe/zatca-tools/jre
ENV PATH=/home/frappe/zatca-tools/jre/bin:$PATH
RUN set -eux; \
    mkdir -p /home/frappe/zatca-tools/jre; \
    curl -fsSL -o /tmp/zatca-jre.tar.gz "https://github.com/adoptium/temurin11-binaries/releases/download/jdk-11.0.23%2B9/OpenJDK11U-jre_x64_linux_hotspot_11.0.23_9.tar.gz"; \
    tar xzf /tmp/zatca-jre.tar.gz -C /home/frappe/zatca-tools/jre --strip-components=1; \
    rm -f /tmp/zatca-jre.tar.gz; \
    test -x /home/frappe/zatca-tools/jre/bin/java; \
    /home/frappe/zatca-tools/jre/bin/java -version

RUN set -eux; \
    mkdir -p /home/frappe/zatca-tools/cli; \
    curl -fsSL -o /tmp/zatca-cli.zip "https://github.com/lavaloon-eg/zatca-cli/releases/download/2.10.0/zatca-cli-2.10.0.zip"; \
    python3 -c "import zipfile; zipfile.ZipFile('/tmp/zatca-cli.zip').extractall('/tmp/zatca-cli')"; \
    cp -a /tmp/zatca-cli/zatca-cli-2.10.0/. /home/frappe/zatca-tools/cli/; \
    rm -rf /tmp/zatca-cli.zip /tmp/zatca-cli; \
    chmod +x /home/frappe/zatca-tools/cli/bin/zatca-cli; \
    test -x /home/frappe/zatca-tools/cli/bin/zatca-cli; \
    chown -R frappe:frappe /home/frappe/zatca-tools

USER frappe

# Install the ZATCA app into the image (persists across redeploys).
RUN cd /home/frappe/frappe-bench \
 && bench get-app --branch master https://github.com/lavaloon-eg/ksa_compliance.git \
 && mkdir -p /home/frappe/logs \
 && touch /home/frappe/logs/zatca.log

# The app's hooks point at /assets/ksa_compliance/images/zatca-icon.svg,
# but the app does not ship that file. Bake it into the app's public dir.
COPY zatca-icon.svg /home/frappe/frappe-bench/apps/ksa_compliance/ksa_compliance/public/images/zatca-icon.svg

# sites/ is a volume at runtime, so assets built into it vanish on every deploy.
# Build into the image's own assets dir instead (sites/assets symlinks here).
RUN cd /home/frappe/frappe-bench \
 && rm -rf sites/assets \
 && ln -s /home/frappe/frappe-bench/assets sites/assets \
 && bench build --app ksa_compliance \
 && test -f assets/ksa_compliance/images/zatca-icon.svg

# Frappe 16's realtime server rejects socket.io unless the Host and Origin
# hostnames match. The bundled nginx template sends Origin as the internal site
# name ("frontend"), so send the public host instead. The grep makes the build
# fail loudly if that template line ever changes upstream.
USER root
RUN grep -qF 'proxy_set_header Origin $proxy_x_forwarded_proto://${FRAPPE_SITE_NAME_HEADER};' /templates/nginx/frappe.conf.template \
 && sed -i 's|proxy_set_header Origin $proxy_x_forwarded_proto://${FRAPPE_SITE_NAME_HEADER};|proxy_set_header Origin $proxy_x_forwarded_proto://$host;|' /templates/nginx/frappe.conf.template
USER frappe
