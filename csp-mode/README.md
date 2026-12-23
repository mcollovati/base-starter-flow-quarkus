# The CSP mode on Quarkus (vaadin/flow#28172, #28173)

The `quarkus-3` application (Quarkus 3.40.2, Vaadin 25.5-SNAPSHOT) with:

- `ModeLogger`: logs a `CSP-MODE` line when the Vaadin service starts, with
  the mode the application runs with, production mode, the
  `contentSecurityPolicy` value of the build info file and the
  `contentSecurityPolicyOverride` value.
- `JsView` (`/js`): a `@JsDefinition` whose JavaScript can be sent as a
  string, so that a build for the mode `off` needs no bundle for it. It is
  left out on 25.4 (profile `v254`).

`scripts/cases.sh` builds the application for each setup, starts it,
requests `/` and records the `CSP-MODE` line, the policy header of `/`, and
whether the build made a production bundle. For the setups that must not
run, it records the message. The script header lists the runs.

```
MAVEN_ARGS="-Dmaven.repo.local=/tmp/m2 -Dmaven.repo.local.tail=$HOME/.m2/repository" \
    scripts/cases.sh [run...]
# native runs: GraalVM or Mandrel and a C toolchain on the PATH
scripts/cases.sh n-strict-none n-strict-off n-warn-none n-warn-strict
# the application.properties runs on Vaadin 25.4.1
V254=1 scripts/cases.sh p-override p-old p-typo
```

The build setting is `vaadin.build.content-security-policy` (in
`application.properties` or as `-D` on the build). The override is
`-Dvaadin.contentSecurityPolicyOverride` at runtime.

Notes on the setup:

- A build saves its bundle in `src/main/bundles`, and the next build reuses
  it. The script deletes the folder before every build.
- In development mode, the first pages are a small placeholder without the
  policy header while the frontend is prepared. The script repeats the
  request until the page itself comes.

## Results (2026-12-23, vaadin/flow#28173 b7dd17bdea)

Production mode in the JVM:

| Run | Build | Override | Result |
|---|---|---|---|
| `q-default-none` | not set | none | `off`, build info `off`, no header |
| `q-default-off` | not set | `off` | `off` |
| `q-default-strict` | not set | `strict` | stops: built `off`, allows only `off` |
| `q-warn-none` | `warn` | none | `warn`, report-only |
| `q-warn-off` | `warn` | `off` | `off`, no header |
| `q-warn-strict` | `warn` | `strict` | `strict`, enforced |
| `q-strict-none` | `strict` | none | `strict`, enforced |
| `q-strict-strict` | `strict` | `strict` | `strict`, enforced |
| `q-strict-off`, `q-strict-warn` | `strict` | `off`, `warn` | stop: built `strict`, allows only `strict` |
| `q-old-sysprop` | `strict` | `-Dvaadin.contentSecurityPolicy=strict` | stops; the message names the Quarkus build property and the override |
| `q-bogus-build` | `bogus` | | the build fails, the message lists the permitted values |
| `q-upper-build` | `Strict` | | the build passes, build info `strict`: the setting is a `String` and is parsed in any case |

Native (Mandrel 25.0.2):

| Run | Build | Override | Result |
|---|---|---|---|
| `n-strict-none` | `strict` | none | `strict`, enforced |
| `n-strict-off` | `strict` | `off` | stops |
| `n-warn-none` | `warn` | none | `warn`, report-only |
| `n-warn-strict` | `warn` | `strict` (at runtime) | `strict`, enforced: the override is read when the binary starts |

Development mode (`quarkus:dev`):

| Run | Setup | Result |
|---|---|---|
| `d-default` | nothing | `off`, no header |
| `d-override` | `-Dvaadin.contentSecurityPolicyOverride=strict` | `strict`, report-only |
| `d-build` | `vaadin.build.content-security-policy=strict` in `application.properties` | `off`: development mode ignores the build value |
| `d-old` | `-Dvaadin.contentSecurityPolicy=strict` | stops |

A line in `application.properties`, on #28173 and on 25.4.1:

| Run | Line | #28173 | 25.4.1 |
|---|---|---|---|
| `p-override` | `vaadin.contentSecurityPolicyOverride=strict` (built `warn` on #28173) | ignored, runs `warn`, no message | ignored, runs `off`, no message |
| `p-old` | `vaadin.contentSecurityPolicy=strict` | ignored, runs `off`, no message | ignored, runs `off`, no message |
| `p-typo` | `vaadin.build.content-security-polic=strict` | the build fails: `SRCFG00050 ... does not map to any root` | the same |

The Quarkus runtime does not read `vaadin.*` from `application.properties`
(vaadin/quarkus#309), in 25.4 and now. So the `p-*` runs behave the same:
no regression. A misspelled `vaadin.build.*` key fails the build in both.

Not shown here: whether a build for `off` leaves out the bundle. With these
nightly snapshots, every build rebuilds the bundle because the pre-compiled
bundle lacks `@vaadin/field-base` and `@vaadin/a11y-base`, and the bundle
check stops at that reason. The Maven reproducer shows it
(`js-definition-no-bundle` on `repro/csp-all` of
mcollovati/skeleton-starter-flow-spring), and Quarkus uses the same build
code; the build info shows that the Quarkus property reaches it.

## Results (2026-12-23, vaadin/flow#28173 cfcd2ff181, after the review)

New runs: `q-old-mismatch`, `q-old-default`, `q-caps-build`,
`d-old-override`. All runs give the expected result.

| Run | Result |
|---|---|
| `q-*` with a build setting and an override | the same as on b7dd17bdea |
| `q-old-sysprop` | built `strict`, `-Dvaadin.contentSecurityPolicy=strict`: the same value as the build, runs `strict`, enforced (stopped on b7dd17bdea) |
| `q-old-mismatch` | built `strict`, `-Dvaadin.contentSecurityPolicy=off`: stops; the message names the build value, the build setting and the override |
| `q-old-default` | built without the setting, `-Dvaadin.contentSecurityPolicy=strict`: stops with the same message |
| `q-bogus-build` | the build fails in Quarkus: `SRCFG00049: Cannot convert bogus to enum class com.vaadin.flow.server.ContentSecurityPolicyMode, allowed values: ...` (the setting is now `ContentSecurityPolicyMode`) |
| `q-upper-build`, `q-caps-build` | `Strict` and `STRICT` are accepted: build info `strict` |
| `d-old` | runs `off`; a warning says the value has no effect in development mode and names the override (stopped on b7dd17bdea) |
| `d-old-override` | `-Dvaadin.contentSecurityPolicy=off` and the override `strict`: runs `strict`, report-only, with the warning |
| `n-strict-off`, `n-warn-strict` (native) | the same as on b7dd17bdea |
| `p-*` | the same as on b7dd17bdea |

Builds for `off` now show "A production mode bundle build is not needed",
also on Quarkus.
