#!/bin/bash
# Configure JDWP debugging by modifying config.sh before service start
CONFIG_FILE="/opt/polarion/etc/config.sh"

if [ ! -f "$CONFIG_FILE" ]; then
    echo "WARNING: $CONFIG_FILE not found; skipping Java/JDWP configuration." >&2
    return 1
fi

# Further JVM flags from JAVA_OPTS live in one marked line at the end of config.sh, rebuilt on every
# start. The JVM lets the last occurrence of a flag win, so that line overrides shipped flags without
# rewriting them. It is removed first, so the edits below never touch it.
JVM_MARKER='# polarion-docker:extra-jvm-flags'
sed -i "/ $JVM_MARKER\$/d" "$CONFIG_FILE"

# config.sh is sourced by a shell, so only tokens that cannot break out of the double quotes pass.
# Flags that load further options or run programs are refused. Rejected entries are reported by
# position only, because they may be pieces of a secret.
append_jvm_flags() {
    local LC_ALL=C IFS=$' \t\r\n'
    local -a words=() flags=()
    local allowed='^(-XX:|-Xss|-Xlog:|-D)[A-Za-z0-9_.:+=,/@%-]+$'
    # any operator after the name: HotSpot also takes ':=', '+=' and '-='
    local refused='^-XX:(Flags|VMOptionsFile|OnError|OnOutOfMemoryError)[^A-Za-z0-9_]'
    local tok n=0
    read -r -d '' -a words <<< "$JAVA_OPTS" || true # splits without glob expansion
    for tok in "${words[@]}"; do
        n=$((n + 1))
        case "$tok" in -Xms*|-Xmx*) continue ;; esac # handled by the Xms/Xmx code
        if [[ $tok =~ $allowed && ! $tok =~ $refused ]]; then
            flags+=("$tok")
            if [[ $tok == -D*=* ]]; then
                echo "Adding JVM flag: ${tok%%=*}=<value hidden>"
            else
                echo "Adding JVM flag: $tok"
            fi
        else
            echo "WARNING: skipping JAVA_OPTS entry number $n (not an allowed JVM flag)" >&2
        fi
    done
    if [ "${#flags[@]}" -eq 0 ]; then
        return 0
    fi
    if ! grep -q 'PSVN_JServer_opt=' "$CONFIG_FILE"; then
        echo "WARNING: PSVN_JServer_opt not found in $CONFIG_FILE; extra JVM flags not added." >&2
        return 0
    fi
    if [ -n "$(tail -c1 "$CONFIG_FILE")" ]; then
        echo >> "$CONFIG_FILE"
    fi
    IFS=' '
    printf 'export PSVN_JServer_opt="$PSVN_JServer_opt %s" %s\n' "${flags[*]}" "$JVM_MARKER" >> "$CONFIG_FILE"
}

# Polarion's config.sh ships biased-locking flags that JDK 18+ no longer accepts.
# Strip just the flag tokens (not the whole line) so the config's closing
# quote or backslash continuation on the same line survives intact.
sed -i 's/-XX:+UseBiasedLocking//' "$CONFIG_FILE"
sed -i 's/-XX:BiasedLockingStartupDelay=[0-9]*//' "$CONFIG_FILE"

# Configure Memory settings from JAVA_OPTS
if [[ -n "$JAVA_OPTS" ]]; then
    # Extract Xms and Xmx if present
    NEW_XMS=$(echo "$JAVA_OPTS" | grep -o '\-Xms[0-9]*[mMgG]')
    NEW_XMX=$(echo "$JAVA_OPTS" | grep -o '\-Xmx[0-9]*[mMgG]')

    if [[ -n "$NEW_XMS" ]]; then
        sed -i "s/-Xms[0-9]*[mMgG]/$NEW_XMS/g" "$CONFIG_FILE"
        echo "Updated Xms to $NEW_XMS"
    fi
    if [[ -n "$NEW_XMX" ]]; then
        sed -i "s/-Xmx[0-9]*[mMgG]/$NEW_XMX/g" "$CONFIG_FILE"
        echo "Updated Xmx to $NEW_XMX"
    fi
fi

if [[ -z "$JDWP_ENABLED" ]] || [[ "$JDWP_ENABLED" == "true" ]]; then
    # 1. Zuerst alle existierenden jdwp-Zeilen entfernen, um Duplikate zu vermeiden
    sed -i '/-agentlib:jdwp/d' "$CONFIG_FILE"

    # 2. Den Agenten sauber neu einfügen
    sed -i '/export PSVN_JServer_opt="-server \\/a \  -agentlib:jdwp=transport=dt_socket,server=y,suspend=n,address=*:5005 \\' "$CONFIG_FILE"

    echo "JDWP debugging enabled on port 5005 (Duplicates cleaned)"
else
    # Falls JDWP deaktiviert ist, stellen wir sicher, dass es auch aus der Datei verschwindet
    sed -i '/-agentlib:jdwp/d' "$CONFIG_FILE"
    echo "JDWP debugging disabled"
fi

# Appended last, so these flags win over everything above.
append_jvm_flags
unset -f append_jvm_flags
unset JVM_MARKER
