#!/bin/bash
# Configure JDWP debugging by modifying config.sh before service start
CONFIG_FILE="/opt/polarion/etc/config.sh"

if [ ! -f "$CONFIG_FILE" ]; then
    echo "WARNING: $CONFIG_FILE not found; skipping Java/JDWP configuration." >&2
    return 1
fi

# Extra JVM flags are applied on top of a pristine copy of config.sh ("jvm-pristine"). The hash of
# config.sh as left by the last start is kept in "jvm-applied". If config.sh still matches that hash,
# it is rebuilt from the pristine copy (removed flags disappear); if someone edited it by hand, it is
# kept as is. Without extra flags and without these side files nothing is created or changed.
JVM_PRISTINE_FILE="$CONFIG_FILE.jvm-pristine"
JVM_APPLIED_FILE="$CONFIG_FILE.jvm-applied"
if [ -f "$JVM_PRISTINE_FILE" ] && [ -f "$JVM_APPLIED_FILE" ]; then
    if [ "$(sha256sum "$CONFIG_FILE" | cut -d' ' -f1)" = "$(cat "$JVM_APPLIED_FILE")" ]; then
        cp "$JVM_PRISTINE_FILE" "$CONFIG_FILE"
    else
        echo "WARNING: $CONFIG_FILE was edited since JVM flags were applied; keeping it as is (earlier JAVA_OPTS flags stay)." >&2
    fi
fi
rm -f "$JVM_PRISTINE_FILE" "$JVM_APPLIED_FILE"

# Passthrough of further JVM flags from JAVA_OPTS. Only -XX:, -Xss, -Xlog: and -D tokens made of
# [A-Za-z0-9_.:+=,/@%-] pass, because config.sh is sourced by a shell.
JVM_TOKEN_RE='^(-XX:|-Xss|-Xlog:|-D)[A-Za-z0-9_.:+=,/@%-]+$'
JVM_ANCHOR='export PSVN_JServer_opt="-server \'

# Flags with the same key replace each other: -XX name (ignoring +/- and value), -Xss, -D property.
# -Xlog entries are only deduplicated by exact text.
jvm_flag_key() {
    case "$1" in
        -XX:*) local n=${1#-XX:}; n=${n#[+-]}; printf 'XX:%s' "${n%%=*}" ;;
        -Xss*) printf 'Xss' ;;
        -Xlog:*) printf 'Xlog:%s' "$1" ;;
        -D*) local p=${1#-D}; printf 'D:%s' "${p%%=*}" ;;
        *) printf '' ;;
    esac
}

# $1 = config line, $2 = key: true if one of the line's tokens carries that key.
jvm_line_has_key() {
    local -a fields
    local f
    read -ra fields <<< "$1"
    for f in "${fields[@]}"; do
        [ "$(jvm_flag_key "${f%\\}")" = "$2" ] && return 0
    done
    return 1
}

apply_jvm_flags() {
    local -
    set -f # JAVA_OPTS tokens must never be glob-expanded
    local IFS=$' \t'
    local -a words cfg next adds=() order=()
    local -A chosen=()
    local tok key shown line new anchored found replaced
    # shellcheck disable=SC2206
    words=($JAVA_OPTS)
    for tok in "${words[@]}"; do
        case "$tok" in -Xms*|-Xmx*) continue ;; esac # handled by the Xms/Xmx code above
        if [[ $tok =~ $JVM_TOKEN_RE ]]; then
            key=$(jvm_flag_key "$tok")
            [[ -n ${chosen[$key]+x} ]] || order+=("$key")
            chosen[$key]=$tok
        else
            shown=$tok
            if [[ $tok == -D*=* ]]; then shown="${tok%%=*}=<value hidden>"; fi
            printf 'WARNING: skipping JAVA_OPTS entry %s (not an allowed JVM flag)\n' "$shown" >&2
        fi
    done
    if [ "${#order[@]}" -eq 0 ]; then
        return 0
    fi

    cp -p "$CONFIG_FILE" "$JVM_PRISTINE_FILE"
    mapfile -t cfg < "$CONFIG_FILE"
    for key in "${order[@]}"; do
        tok=${chosen[$key]}
        new="  $tok \\"
        found=0
        for line in "${cfg[@]}"; do
            if [[ $line == [[:space:]]*-* ]] && jvm_line_has_key "$line" "$key"; then found=1; break; fi
        done
        if [ "$found" -eq 1 ]; then
            next=()
            replaced=0
            for line in "${cfg[@]}"; do
                if [[ $line == [[:space:]]*-* ]] && jvm_line_has_key "$line" "$key"; then
                    if [ "$replaced" -eq 0 ]; then next+=("$new"); fi
                    replaced=1
                    continue
                fi
                next+=("$line")
            done
            cfg=("${next[@]}")
        else
            adds+=("$new")
        fi
        shown=$tok
        if [[ $tok == -D*=* ]]; then shown="${tok%%=*}=<value hidden>"; fi
        echo "Applying JVM flag: $shown"
    done

    if [ "${#adds[@]}" -gt 0 ]; then
        next=()
        anchored=0
        for line in "${cfg[@]}"; do
            next+=("$line")
            if [ "$anchored" -eq 0 ] && [[ $line == *"$JVM_ANCHOR"* ]]; then
                next+=("${adds[@]}")
                anchored=1
            fi
        done
        if [ "$anchored" -eq 1 ]; then
            cfg=("${next[@]}")
        else
            echo "WARNING: PSVN_JServer_opt block not found in $CONFIG_FILE; extra JVM flags not added." >&2
        fi
    fi
    printf '%s\n' "${cfg[@]}" > "$CONFIG_FILE"
}

# Polarion 2506 still ships biased-locking flags that were removed in modern JDKs.
# Strip them from the installed config so the service can start on Temurin 21.
sed -i '/UseBiasedLocking/d' "$CONFIG_FILE"
sed -i '/BiasedLockingStartupDelay/d' "$CONFIG_FILE"

# Configure Memory settings from JAVA_OPTS
if [[ -n "$JAVA_OPTS" ]]; then
    # -D values may hold secrets, so they are never printed
    REDACTED_JAVA_OPTS=$(printf '%s' "$JAVA_OPTS" | sed -E 's/(^|[[:space:]])-D([^=[:space:]]+)=[^[:space:]]*/\1-D\2=<value hidden>/g')
    echo "Applying JAVA_OPTS: $REDACTED_JAVA_OPTS"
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

    apply_jvm_flags
fi
unset REDACTED_JAVA_OPTS
unset -f apply_jvm_flags jvm_flag_key jvm_line_has_key
unset JVM_TOKEN_RE JVM_ANCHOR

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

# Record what this start left in config.sh, so the next start can tell whether it was edited by hand.
if [ -f "$JVM_PRISTINE_FILE" ]; then
    sha256sum "$CONFIG_FILE" | cut -d' ' -f1 > "$JVM_APPLIED_FILE"
fi
