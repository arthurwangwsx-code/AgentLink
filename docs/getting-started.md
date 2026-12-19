# Getting started

[Documentation](index.md) · [中文功能指南](local-ai.md)

## Try the interactive demo

In an installed iOS build, open the interactive demo from the welcome screen or from **Settings → Help & About → New user guide & demo**. You can explore the interface without a host or model provider account.

## Chat with your own model

1. Choose **Use your own model** on the home screen, or open model channels under **Settings → AI & Agent**.
2. Choose a provider preset, verify its endpoint, and add its API key if required.
3. Select a model from the returned list or enter its model ID. Use the chat header to select an assistant and send a short message.

The phone orchestrates the conversation. The selected provider receives the context used for inference. See [model channels and data handling](local-ai.md) for details.

## Connect to an agent on your computer

1. On a trusted computer reachable from your phone, verify that SSH is available and that the intended agent CLI starts under the account you will use.
2. Add the computer in AgentLink and compare its SSH fingerprint with a trusted value from the computer before accepting it.
3. Select the verified host and its agent configuration. Check the executable, account and workspace, then open a new conversation and send a short read-only request.
4. If you need work to continue after disconnecting, check whether the configured agent supports host-backed sessions and enable that mode where available.

After a disconnect, check the original session before resending a request. A missing response can mean the message reached the host but the phone lost the connection. See [session recovery](persistent-sessions.md) and [connection troubleshooting](public/support.md).
