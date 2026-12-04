FROM frappe/erpnext:v16.61.0

USER frappe

# Install the ZATCA app into the image (persists across redeploys).
# KSA_COMPLIANCE_COMMIT pins the exact fork commit AND busts Docker's layer
# cache whenever it changes (otherwise rebuilds silently reuse stale app code).
ARG KSA_COMPLIANCE_COMMIT=4c51108
RUN cd /home/frappe/frappe-bench \
 && bench get-app --branch fix/profileid-and-cancel-guard https://github.com/mahmoudfathy557/ksa_compliance.git \
 && cd apps/ksa_compliance && (git fetch --unshallow origin || git fetch origin) && git checkout ${KSA_COMPLIANCE_COMMIT} && cd /home/frappe/frappe-bench \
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

# Test-only mock of the ZATCA (Fatoora) gateway + its dev CA.
# Baked into the image because Coolify does not keep repo files in the compose
# project dir at runtime, so bind mounts from the repo would be empty.
COPY mock-fatoora /mock
RUN sed -i 's/\r$//' /mock/zatca-cli-stub && chmod +x /mock/zatca-cli-stub
USER frappe
