# Vaadin 25.5 on Quarkus 3 and Quarkus 4

Checks if the Vaadin 25.5 Quarkus extension, which is built against Quarkus
3.40.2, works without changes in applications on Quarkus 3 and on Quarkus 4.

| Folder                   | Vaadin          | Quarkus |
|--------------------------|-----------------|---------|
| [`quarkus-3`](quarkus-3) | `25.5-SNAPSHOT` | 3.40.2  |
| [`quarkus-4`](quarkus-4) | `25.5-SNAPSHOT` | 4.0.2   |

The [`csp-mode`](csp-mode) folder has the cases of the Content Security
Policy mode (vaadin/flow#28172, #28173) on Quarkus 3.

The two applications are the same except for the Quarkus version. They come
from `vaadin/base-starter-flow-quarkus` (branch `v25`):

- `MainView` (`/`): uses an injected CDI bean (`GreetService`).
- `PushView` (`/push`): `@Push` over WebSocket; a background thread updates a
  counter every second.

The `flow.version` property imports `flow-bom` before `vaadin-bom`, so you can
run an application with a local Flow build without changing the Vaadin
version, for example `-Dflow.version=25.5.pr28017-SNAPSHOT`.

The previous check of Vaadin 25.4.0-beta3 on Quarkus 4.0.1 is commit 165b189.

## What to check

On every mode:

1. Open http://localhost:8080/, type a name, click "Say hello".
   A "Hello <name>" paragraph appears.
2. Open http://localhost:8080/push. The counter goes up every second and the
   transport is `WEBSOCKET_XHR`. The Network tab of the browser dev tools
   shows an open WebSocket to `/VAADIN/push`.
3. No errors in the browser console or in the server log.

Run the commands in `quarkus-3` or `quarkus-4`:

```
# Dev mode, prebuilt dev bundle
mvn quarkus:dev
# Dev mode with the Vite dev server
mvn quarkus:dev -Dvaadin.frontend.hotdeploy=true
# Production JVM
mvn clean package && java -jar target/quarkus-app/quarkus-run.jar
# Native
mvn clean package -Pnative && ./target/*-runner
```

Quarkus 4 native builds need GraalVM / Mandrel **25.0.4** or newer. With
25.0.2 the build stops with
`Out of date version of GraalVM or Mandrel detected: 25.0.2.0. Quarkus currently supports 25.0.4.`

Hot reload: while dev mode runs, change the text in `GreetService`, then click
"Say hello" again. Quarkus restarts and shows the new text.

### Check the `shouldRun` hook

The extension has a Quarkus code generation hook (`WorkspaceInfoCollector`).
Its `shouldRun` method decides if it runs. Add one of these lines to
`application.properties`, run `mvn clean compile` and read the log:

| Property                                     | Expected log                                                                                   |
|----------------------------------------------|------------------------------------------------------------------------------------------------|
| (none)                                       | `Collecting workspace information for Vaadin plugin`                                           |
| `vaadin.build.enabled=false`                 | `Workspace information for Vaadin embedded plugin not collected because Vaadin embedded plugin is disabled` |
| `quarkus.bootstrap.workspace-discovery=true` | no workspace message                                                                           |

## Results (2026-12-14)

JDK 21 (Temurin 21.0.12) for JVM modes, Mandrel 25.0.4.1 for native. All page
checks ran in headless Chromium.

Builds tested:

- **Nightly, before the fix**: `25.5-20261214.094540-34`, without
  vaadin/flow#28017 (Quarkus 4 only).
- **Nightly**: `25.5-20261214.163555-1`, with vaadin/flow#28017. The first
  snapshot with the fix is `25.5-20261214.161723-1`.
- **PR build**: nightly Vaadin with Flow built from vaadin/flow#28017 at
  `461f9c0ac1`, installed as `25.5.pr28017-SNAPSHOT`.

| Mode                           | Quarkus 4, nightly before the fix | Quarkus 4, nightly | Quarkus 4, PR build | Quarkus 3, nightly | Quarkus 3, PR build |
|--------------------------------|------------------|----|----|----|----|
| Dev mode (prebuilt dev bundle) | OK               | OK | OK | OK | OK |
| Dev mode, hot reload           | OK               | OK | OK | OK | OK |
| Dev mode with Vite             | OK               | OK | OK | OK | OK |
| Production JVM                 | OK               | OK | OK | OK | OK |
| Native                         | OK               | OK | OK | OK | OK |
| `shouldRun` honors `vaadin.build.enabled=false` and `quarkus.bootstrap.workspace-discovery=true` | **no** | OK | OK | OK | OK |

"OK" for a mode means: the CDI greeting works, push over WebSocket works
(in Vite mode also the Vite HMR WebSocket through `/VAADIN/`), there are no
browser console errors, and the server log has no warnings or errors from
Vaadin. Native applications start in about 0.017s.

## Findings

1. Vaadin 25.5 works without changes on Quarkus 3.40.2 and on Quarkus 4.0.2,
   in every mode.
2. Before vaadin/flow#28017, Quarkus 4 never called
   `WorkspaceInfoCollector.shouldRun`. Quarkus 4 changed the parameter of
   `CodeGenProvider.shouldRun(Path, Config)` from the MicroProfile `Config` to
   the SmallRye `Config`. The old method was no longer an override, so
   Quarkus silently used the interface default,
   `Files.isDirectory(sourceDir)`. The extension has an empty input
   directory, so `sourceDir` is `src/main` and the default returns `true`.
   The workspace information was always collected, also with
   `vaadin.build.enabled=false` or `quarkus.bootstrap.workspace-discovery=true`.
   Nothing broke: the step only wrote a file that is not needed in those
   cases. vaadin/flow#28017 adds an overload for each `Config` type; it is
   merged and the nightly has it. On Quarkus 3 the fixed code also works.
3. Quarkus 4 native builds need GraalVM / Mandrel 25.0.4 or newer (a
   Quarkus requirement).
4. Warnings only on Quarkus 3, none of them breaks anything:
   - Build: `ReflectiveHierarchyStep` cannot register
     `tools.jackson.databind.JsonNode` for reflection, because it is not in
     the Jandex index (`source: ... > com.vaadin.flow.signals.SignalCommand$ValueCondition > tools.jackson.databind.JsonNode`).
     Quarkus 4 does not log it.
   - Native: `Option 'DynamicProxyConfigurationResources' is deprecated`.
     No dependency has a `proxy-config.json`; it comes from the Quarkus 3
     build itself.
5. Warning only on Quarkus 4 native, from Quarkus itself:
   `Unknown module: io.vertx.core specified to --add-exports`.
