# AgentLink architecture

[Documentation](index.md) · [Getting started](getting-started.md)

AgentLink supports phone-orchestrated model conversations and sessions run by an agent on a computer.

| Workflow | Request path | Where work runs |
| --- | --- | --- |
| Model conversation | Flutter chat → local session orchestration → configured model endpoint | The phone assembles context and manages tool requests. The model service performs inference. Approved SSH tools use the selected computer. |
| Remote agent | Flutter chat → backend adapter → remote connection → agent runtime | The agent runs under the configured host account. The adapter maps backend events and capabilities into the app's session model. |

## Flutter client

The UI in [lib/ui](../lib/ui) presents chat, connection and approval state. [lib/state](../lib/state) coordinates conversations and local projections. [lib/runtime](../lib/runtime) contains phone-side orchestration and tools. [lib/backends](../lib/backends) adapts agent protocols. [lib/transport](../lib/transport) contains connection primitives.

## Persistence and recovery

The client keeps local conversation records and can show cached content while reconnecting. A supported host-backed session retains execution state on the computer. On reconnect, AgentLink uses the original session identity and reads backend state or history to reconcile its local view. Host sleep, restart or backend failure can interrupt work. Recovery capabilities depend on the backend and runtime mode. See [persistent sessions](persistent-sessions.md).

## Data and permissions

A phone-orchestrated request sends selected conversation context, attachments and permitted tool results to the configured model endpoint. SSH uses the selected host account and its OS permissions. For remote agents, the app can act on approval requests exposed by the backend. Configure host-side access controls for operations performed directly by the runtime. See [privacy](public/privacy.md) and the [model and SSH guide](local-ai.md).
