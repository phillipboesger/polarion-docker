#!/bin/bash
# Configure Polarion properties file
FILE="/opt/polarion/etc/polarion.properties"

# Define additional Polarion parameters
OTHER_PARAMS=(
    "com.siemens.polarion.rest.enabled=true"
    "com.siemens.polarion.rest.swaggerUi.enabled=true"
    "com.siemens.polarion.rest.security.restApiToken.enabled=true"
    "com.siemens.polarion.rest.cors.allowedOrigins=*"
    "com.siemens.polarion.tomcat.cors.allowedOrigins=*"
    "com.siemens.polarion.tomcat.cors.allowedHeaders=*"
    "com.siemens.polarion.tomcat.cors.allowedMethods=*"
    "com.siemens.polarion.analytics.enabled=false"
    "com.polarion.platform.internalPG=polarion:polarion@localhost:5433"
    "com.siemens.polarion.platform.locationIndex.enabled=true"
    "com.siemens.polarion.collaborationNotifications.enabled=true"
    "com.siemens.polarion.ui.showStackTraces=true"
    # Polarion 2612+: official MCP server (/polarion/mcp/, needs the REST API with token auth
    # above). Older versions ignore it. Polarion Applications are enabled in 06-configure-copilot.sh.
    "com.siemens.polarion.mcp.enabled=true"
    # Polarion Scripting usable out of the box: engine, scheduled scripts, the ad hoc
    # /polarion/scripting servlet (admins), the Script Monitor database (role/database
    # 'scripting', created by 03-configure-script-monitor-db.sh) and generous developer
    # execution limits. Older Polarion versions without these features ignore them.
    # NOTE: scripting.httpClient.allowedHosts deliberately NOT here — it is a repository
    # Configuration Property, seeded by 06-configure-copilot.sh. And
    # com.polarion.scripting.allowedSecurityServiceMethods stays unset (blocked).
    "com.siemens.polarion.scripting.enabled=true"
    "com.siemens.polarion.scripting.scheduledScripts.enabled=true"
    "com.siemens.polarion.scripting.monitoringDb.connectionUri=postgresql://scripting:scripting@localhost:5433/scripting"
    "com.siemens.polarion.scripting.monitoringDb.preserveHours=720"
    "com.siemens.polarion.scripting.maxScriptExecutionTime=60"
    "com.siemens.polarion.scripting.maxTotalScriptsExecutionTime=120"
    "com.polarion.scripting.servlet.enabled=true"
)

# Configure allowed hosts for Tomcat service
if [[ -n "$ALLOWED_HOSTS" ]]; then
    TomcatServiceRequestSafeListedHosts="TomcatService.request.safeListedHosts=$ALLOWED_HOSTS"
elif [[ "$#" -gt 0 ]]; then
    # Note: $@ access in sourced script is from the parent script arguments
    TomcatServiceRequestSafeListedHostsValues=$(printf "%s," "$@")
    TomcatServiceRequestSafeListedHosts="TomcatService.request.safeListedHosts=${TomcatServiceRequestSafeListedHostsValues%,}" # Remove trailing comma
else
    # Default allowed hosts if none provided
    echo "No ALLOWED_HOSTS provided, using defaults: localhost,127.0.0.1,0.0.0.0"
    TomcatServiceRequestSafeListedHosts="TomcatService.request.safeListedHosts=localhost,127.0.0.1,0.0.0.0"
fi

# Combine all parameters
PARAMS=(
    "$TomcatServiceRequestSafeListedHosts"
    "${OTHER_PARAMS[@]}"
)

# Licensing: legacy activation (trial or polarion.lic) by default. Setting SALT_LICENSE_SERVER
# (e.g. 29000@salt.example.com, or a node-locked license file path) switches Polarion to SALT
# licensing against that server instead. The property is used rather than the env var because
# `service polarion start` does not pass the container environment through to the JVM.
if [[ -n "${SALT_LICENSE_SERVER:-}" ]]; then
    echo "Enabling SALT licensing via $SALT_LICENSE_SERVER"
    PARAMS+=(
        "com.siemens.polarion.license.salt.enabled=true"
        "com.siemens.polarion.license.salt.server=$SALT_LICENSE_SERVER"
    )
else
    PARAMS+=("com.siemens.polarion.license.salt.enabled=false")
fi

# Polarion Copilot (Siemens AI add-on) needs this switch plus a Copilot license and an LLM.
# Unset leaves a manually configured value alone.
if [[ "${POLARION_COPILOT_ENABLED:-}" == "true" || "${POLARION_COPILOT_ENABLED:-}" == "false" ]]; then
    PARAMS+=("com.siemens.polarion.copilot.enabled=$POLARION_COPILOT_ENABLED")
fi

# The built-in Mailpit catcher (entrypoint.d/60-mailpit.sh) runs by default, so unless
# it is disabled (MAILPIT_EMBEDDED=false) or Polarion is pointed at a real mail server
# (SMTP_HOST), wire notifications to the in-container catcher at 127.0.0.1:25. An explicit
# external SMTP_HOST always takes precedence.
if [[ "${MAILPIT_EMBEDDED:-}" != "false" && -z "${SMTP_HOST:-}" ]]; then
    SMTP_HOST="127.0.0.1"
    SMTP_PORT="${SMTP_PORT:-25}"
fi

# Configure outgoing SMTP for mail notifications. Routes Polarion's notification mail to
# the resolved SMTP host — the built-in catcher by default, or a real server via SMTP_HOST.
# Skipped only when the catcher is disabled (MAILPIT_EMBEDDED=false) and no SMTP_HOST is set.
if [[ -n "${SMTP_HOST:-}" ]]; then
    echo "Configuring SMTP notifications via $SMTP_HOST:${SMTP_PORT:-25}"
    PARAMS+=(
        "com.polarion.platform.persistence.notifications.disabled=false"
        "announcer.smtp.host=$SMTP_HOST"
        "announcer.smtp.port=${SMTP_PORT:-25}"
        "announcer.smtp.auth=false"
    )
fi

# Remove existing end marker
sed -i '/^# End property file$/d' "$FILE"

# Function to add or update parameter in properties file
add_or_update_param() {
    local param="$1"
    local param_name=$(echo "$param" | cut -d '=' -f 1)

    if grep -q "^$param_name=" "$FILE"; then
        sed -i "/^$param_name=/c\\$param" "$FILE"
    else
        echo "$param" >> "$FILE"
    fi
}

# Apply all parameters to the properties file
for param in "${PARAMS[@]}"; do
    add_or_update_param "$param"
done

# Configuration profile hardening (see entrypoint.d/00-load-profile.sh). prod tightens the
# dev-friendly defaults above; each value is written via add_or_update_param, so it also
# replaces a value a previous dev start left in the file. The wildcard CORS lines are
# deleted outright: in prod they must not exist at all, not even as a leftover of an
# earlier dev start (e.g. a dev -> prod profile switch across a plain `docker start`
# instead of a container recreate).
if [[ "${POLARION_PROFILE:-dev}" == "prod" ]]; then
    echo "Applying prod profile hardening to $FILE..."
    add_or_update_param "com.siemens.polarion.rest.swaggerUi.enabled=false"
    add_or_update_param "com.siemens.polarion.ui.showStackTraces=false"
    add_or_update_param "com.polarion.scripting.servlet.enabled=false"
    add_or_update_param "com.siemens.polarion.scripting.maxScriptExecutionTime=10"
    add_or_update_param "com.siemens.polarion.scripting.maxTotalScriptsExecutionTime=10"
    add_or_update_param "com.siemens.polarion.scripting.monitoringDb.preserveHours=168"
    sed -i '/^com\.siemens\.polarion\.rest\.cors\.allowedOrigins=/d; /^com\.siemens\.polarion\.tomcat\.cors\./d' "$FILE"
fi

# Add end marker back
echo "# End property file" >> "$FILE"

echo "Polarion Properties Updated Successfully."
