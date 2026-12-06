# PrintPilotProxy assistant entry point

Read `PROJECT_CONTEXT.md`, `docs/AGENT_CONTEXT.md`, `docs/SECURITY.md` and `CLAUDE.md`. Target `PrintPilotProxy.sln` explicitly in restore/build/test commands. Make behavior documentation changes in this repository; do not copy desktop/Server guides without comparing.

This product is an optional LAN transport (TCP 3128, discovery UDP 37421), not an alacam.it backend or an OldOS enrollment server. Never add TLS interception. A new configuration starts with `AllowAll` client access and destination port restrictions disabled (`DestinationPortRestrictionsEnabled = false`); damaged files omitting `clientAccess.mode` still fail closed to `AllowList` (PX-03). An existing configuration, management console privileges and the shared protocol HMAC have different security boundaries; see the agent context.

## External API documentation

Use Context7 by default before changing code that uses an external library, framework, or SDK API, and when changing dependency versions. Resolve the official library and query the specific API against the version used by this repository. Read package versions from the relevant `.csproj` or shared MSBuild properties. Confirm APIs and behavior against upstream documentation, the installed dependency, and the relevant project checks. If Context7 is unavailable or lacks docs for that version, use the upstream docs or tagged source and continue.
