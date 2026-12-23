#!/usr/bin/env bash
#
# Cases of vaadin/flow#28172 (contentSecurityPolicyOverride) and #28173 (the
# contentSecurityPolicy build setting, vaadin.build.content-security-policy on
# Quarkus) for a Quarkus application. Each run builds the application (once
# per build setup), starts it, requests / and records:
#
#   - the CSP-MODE line that ModeLogger logs when the Vaadin service starts:
#     the mode, production mode, the build info value and the override
#   - the policy header of / (none, report-only, enforced)
#   - whether the build made a production bundle (JsView has a @JsDefinition
#     that can be sent as a string, so a build for off needs none)
#   - for the setups that must not run: whether the application stopped, the
#     HTTP status of the first request, and the message
#
# Production mode in the JVM, q-<build>-<override> (build "default" = no
# setting, override "none" = no -Dvaadin.contentSecurityPolicyOverride):
#   q-default-none q-default-off q-default-strict
#   q-warn-none q-warn-off q-warn-strict
#   q-strict-none q-strict-strict q-strict-off q-strict-warn
#   q-old-sysprop   built strict, -Dvaadin.contentSecurityPolicy=strict: the
#                   same value as the build
#   q-old-mismatch  built strict, -Dvaadin.contentSecurityPolicy=off
#   q-old-default   built without the setting (off),
#                   -Dvaadin.contentSecurityPolicy=strict (a 25.4 setup)
#   q-bogus-build   -Dvaadin.build.content-security-policy=bogus
#   q-upper-build   -Dvaadin.build.content-security-policy=Strict
#   q-caps-build    -Dvaadin.build.content-security-policy=STRICT
# A line in application.properties instead (informational, also on 25.4):
#   p-override      built warn, vaadin.contentSecurityPolicyOverride=strict
#   p-old           vaadin.contentSecurityPolicy=strict
#   p-typo          vaadin.build.content-security-polic=strict (a typo)
# Development mode (quarkus:dev):
#   d-default       no property
#   d-override      -Dvaadin.contentSecurityPolicyOverride=strict
#   d-build         vaadin.build.content-security-policy=strict in
#                   application.properties: development mode ignores it
#   d-old           -Dvaadin.contentSecurityPolicy=strict
#   d-old-override  -Dvaadin.contentSecurityPolicy=off and the override strict
# Every run also records the warning that a runtime value of
# vaadin.contentSecurityPolicy has no effect, when there is one.
# Native (needs GraalVM or Mandrel and a C toolchain):
#   n-strict-none n-strict-off n-warn-none n-warn-strict
#
# From the csp-mode folder:
#
#   MAVEN_ARGS="-Dmaven.repo.local=/tmp/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository" \
#       scripts/cases.sh [run...]
#
# V254=1 runs on Vaadin 25.4.1 (profile v254, no JsView): only the p-* runs
# mean something there. Logs are in cases/ (or $LOGS). Port 8080 must be free.

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 2

MVN=${MVN:-mvn}
LOGS=${LOGS:-$ROOT/cases}
PROPS=src/main/resources/application.properties
VERSION_ARGS=()
if [ "${V254:-}" = 1 ]; then
    VERSION_ARGS=(-Pv254 -Dvaadin.version=25.4.1 -Dflow.version=25.4.1)
    # The frontend files of another Vaadin version break the build
    rm -rf node_modules package.json package-lock.json pnpm-lock.yaml \
        src/main/frontend/generated vite.generated.ts vite.config.ts \
        tsconfig.json types.d.ts
fi
B=-Dvaadin.build.content-security-policy
O=-Dvaadin.contentSecurityPolicyOverride

ALL_RUNS=(q-default-none q-default-off q-default-strict
    q-warn-none q-warn-off q-warn-strict
    q-strict-none q-strict-strict q-strict-off q-strict-warn
    q-old-sysprop q-old-mismatch q-old-default
    q-bogus-build q-upper-build q-caps-build
    p-override p-old p-typo
    d-default d-override d-build d-old d-old-override)
RUNS=("$@")
[ ${#RUNS[@]} -eq 0 ] && RUNS=("${ALL_RUNS[@]}")

mkdir -p "$LOGS"
cp "$PROPS" "$LOGS/application.properties.orig"
trap 'cp "$LOGS/application.properties.orig" "$PROPS"' EXIT
BUILT=-none-
declare -A RESULT

# Adds a line to application.properties until the next restore_props
add_prop() {
    cp "$LOGS/application.properties.orig" "$PROPS"
    printf '\n%s\n' "$1" >>"$PROPS"
}
restore_props() {
    cp "$LOGS/application.properties.orig" "$PROPS"
}

# Builds once per name. $1 name, rest Maven arguments
build() {
    local name=$1
    shift
    [ "$BUILT" = "$name" ] && return 0
    echo "== build $name"
    BUILT=-none-
    # A build saves its bundle in src/main/bundles, and the next build
    # reuses it: then no build shows whether it needs a bundle
    rm -rf src/main/bundles
    $MVN -B -nsu clean package -DskipTests "${VERSION_ARGS[@]}" "$@" \
        >"$LOGS/build-$name.log" 2>&1
    local status=$?
    [ $status -eq 0 ] && BUILT=$name
    return $status
}

bundle_line() {
    grep -hoE "A production mode bundle build is (not )?needed" "$1" | head -1
}

# The contentSecurityPolicy value of the build info in the application
build_info() {
    local file value
    file=$(find target/quarkus-app -name '*.jar' -print0 2>/dev/null \
        | xargs -0 -I{} sh -c 'unzip -l "{}" 2>/dev/null | grep -q "META-INF/VAADIN/config/flow-build-info.json" && echo "{}"' | head -1)
    [ -z "$file" ] && { echo "no-build-info"; return; }
    value=$(unzip -p "$file" META-INF/VAADIN/config/flow-build-info.json \
        | grep -oE '"contentSecurityPolicy" *: *"[^"]*"' | sed -E 's/.*: *"([^"]*)"/\1/')
    echo "${value:-none}"
}

# Starts the application, requests / and stops it. $1 run, $2 how (jar,
# dev, native), rest JVM or application arguments. Sets RESULT
start_and_check() {
    local run=$1 how=$2
    shift 2
    local log="$LOGS/$run-server.log"
    rm -f "$log"
    case $how in
        jar) setsid java "$@" -jar target/quarkus-app/quarkus-run.jar >"$log" 2>&1 & ;;
        native) setsid ./target/*-runner "$@" >"$log" 2>&1 & ;;
        dev) setsid $MVN -B -nsu quarkus:dev "${VERSION_ARGS[@]}" \
                -Dquarkus.console.enabled=false "$@" >"$log" 2>&1 & ;;
    esac
    local pid=$! up=no
    for _ in $(seq 1 300); do
        kill -0 $pid 2>/dev/null || break
        if grep -qE "Listening on: http" "$log"; then
            up=yes
            break
        fi
        sleep 1
    done
    local status=- header=none headers
    if [ $up = yes ]; then
        # The first request starts the Vaadin service in the JVM. In
        # development mode the first pages are a small placeholder without
        # the policy header while the frontend is prepared: repeat until the
        # page itself comes
        local body="$LOGS/$run-page.html" size
        for _ in $(seq 1 12); do
            headers=$(curl -s -m 120 -D - -o "$body" http://localhost:8080/)
            size=$(wc -c <"$body" 2>/dev/null || echo 0)
            [ "$size" -ge 4000 ] && break
            sleep 10
        done
        status=$(echo "$headers" | head -1 | awk '{print $2}')
        echo "$headers" | grep -qi '^content-security-policy-report-only:' && header=report-only
        echo "$headers" | grep -qi '^content-security-policy:' && header=enforced
        sleep 2
    fi
    kill -- -$pid 2>/dev/null
    wait $pid 2>/dev/null
    local mode message
    mode=$(grep -ho "CSP-MODE .*" "$log" | head -1 | sed 's/CSP-MODE //')
    message=$(grep -hoE "(IllegalStateException|IllegalArgumentException|ConfigurationException|SRCFG[0-9]+)[^\"]{0,300}" "$log" | head -1)
    local unknown
    unknown=$(grep -hoE "Unrecognized configuration key[^\"]{0,120}" "$log" | head -1)
    if [ $up = no ]; then
        RESULT[$run]="did not start: ${message:-no message, see $log}"
    else
        RESULT[$run]="started, HTTP $status, header=$header${mode:+, $mode}${message:+; error: $message}"
    fi
    [ -n "$unknown" ] && RESULT[$run]="${RESULT[$run]}; warning: $unknown"
    local copy
    copy=$(grep -hoE "The 'contentSecurityPolicy' property is set to [^\"]{0,160}" "$log" | head -1)
    [ -n "$copy" ] && [[ "$message" != *"$copy"* ]] \
        && RESULT[$run]="${RESULT[$run]}; warning: $copy"
}

for run in "${RUNS[@]}"; do
    echo "== $run"
    case $run in
        q-old-sysprop)
            build strict "$B=strict" || { RESULT[$run]="build failed"; continue; }
            start_and_check "$run" jar -Dvaadin.contentSecurityPolicy=strict
            ;;
        q-old-mismatch)
            build strict "$B=strict" || { RESULT[$run]="build failed"; continue; }
            start_and_check "$run" jar -Dvaadin.contentSecurityPolicy=off
            ;;
        q-old-default)
            build default || { RESULT[$run]="build failed"; continue; }
            start_and_check "$run" jar -Dvaadin.contentSecurityPolicy=strict
            ;;
        q-bogus-build | q-upper-build | q-caps-build)
            value=bogus
            [ $run = q-upper-build ] && value=Strict
            [ $run = q-caps-build ] && value=STRICT
            if build "$run" "$B=$value"; then
                RESULT[$run]="build passed: build info $(build_info) [$(bundle_line "$LOGS/build-$run.log")]"
            else
                RESULT[$run]="build failed: $(grep -hoE "(build setting|SRCFG[0-9]+|contentSecurityPolicy)[^\"]{0,200}" "$LOGS/build-$run.log" | head -1)"
            fi
            ;;
        q-*)
            rest=${run#q-}
            built=${rest%%-*}
            override=${rest#*-}
            args=()
            [ "$built" != default ] && args=("$B=$built")
            build "$built" "${args[@]}" || { RESULT[$run]="build failed"; continue; }
            info=$(build_info)
            bline=$(bundle_line "$LOGS/build-$built.log")
            jvm=()
            [ "$override" != none ] && jvm=("$O=$override")
            start_and_check "$run" jar "${jvm[@]}"
            RESULT[$run]="${RESULT[$run]} [build info: $info; $bline]"
            ;;
        p-override | p-old | p-typo)
            case $run in
                p-override) line=vaadin.contentSecurityPolicyOverride=strict; args=("$B=warn") ;;
                p-old) line=vaadin.contentSecurityPolicy=strict; args=() ;;
                p-typo) line=vaadin.build.content-security-polic=strict; args=() ;;
            esac
            [ "${V254:-}" = 1 ] && args=()
            add_prop "$line"
            if build "$run" "${args[@]}"; then
                start_and_check "$run" jar
                build_warn=$(grep -hoE "Unrecognized configuration key[^\"]{0,120}" "$LOGS/build-$run.log" | head -1)
                RESULT[$run]="${RESULT[$run]} [build info: $(build_info)${build_warn:+; build warning: $build_warn}]"
            else
                RESULT[$run]="build failed: $(grep -hE "ERROR" "$LOGS/build-$run.log" | head -1 | cut -c1-200)"
            fi
            restore_props
            ;;
        d-*)
            # No build info of a production build may be left in target
            if [ "$BUILT" != dev ]; then
                rm -rf src/main/bundles
                $MVN -B -q -nsu clean "${VERSION_ARGS[@]}" >"$LOGS/clean.log" 2>&1
                BUILT=dev
            fi
            ;;&
        d-default)
            start_and_check "$run" dev
            ;;
        d-override)
            start_and_check "$run" dev "$O=strict"
            ;;
        d-old)
            start_and_check "$run" dev -Dvaadin.contentSecurityPolicy=strict
            ;;
        d-old-override)
            start_and_check "$run" dev -Dvaadin.contentSecurityPolicy=off "$O=strict"
            ;;
        d-build)
            add_prop "vaadin.build.content-security-policy=strict"
            start_and_check "$run" dev
            restore_props
            ;;
        n-*)
            rest=${run#n-}
            built=${rest%%-*}
            override=${rest#*-}
            build "native-$built" -Dnative "$B=$built" \
                || { RESULT[$run]="native build failed, see $LOGS/build-native-$built.log"; continue; }
            args=()
            [ "$override" != none ] && args=("$O=$override")
            start_and_check "$run" native "${args[@]}"
            RESULT[$run]="${RESULT[$run]} [$(bundle_line "$LOGS/build-native-$built.log")]"
            ;;
        *)
            echo "unknown run: $run"
            exit 2
            ;;
    esac
done

echo
echo "Summary"
for run in "${RUNS[@]}"; do
    printf '  %-16s %s\n' "$run" "${RESULT[$run]:-not run}"
done
