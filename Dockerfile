FROM frappe/erpnext:v16.61.0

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
