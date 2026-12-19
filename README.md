# AgentLink

[简体中文](README.zh-CN.md)

AgentLink is a Flutter client for working with AI models and computer-hosted agents from your phone. Start with your own model provider, or connect to a trusted computer over SSH to continue work with an agent such as Codex.

- Chat with a configured model provider and choose which context and tools to share.
- Connect to a computer for remote agent sessions, terminal access and file browsing.
- Reopen supported host-backed sessions after a disconnect and check the original task before sending again.

iOS is the current validation focus. The interactive demo is available inside the app and requires neither a host nor a provider key.

[Get started](docs/getting-started.md) · [Architecture](docs/architecture.md) · [Documentation](docs/index.md) · [Support](docs/public/support.md) · [Privacy](docs/public/privacy.md)

[简体中文](README.zh-CN.md) · [Build and release](release/README.md)

## Features

- Resume persistent Codex sessions on compatible hosts and read previously synced messages offline. Reconnect to verify the latest task status.
- Try the offline demo, use the adaptive chat controls, or connect a model channel directly.

- Add and switch SSH hosts and conversations, stream replies, and discover or configure ACP, Codex JSONL and Claude Code backends. Features vary by CLI and version.
- Search local chat history, read Markdown and code blocks, and open a remote workspace browser or terminal.
- Connect with a password or private key. Credential storage is opt-in and uses the operating system's credential store.

## First connection

1. Make sure the phone can reach the SSH host and the desired agent CLI is installed on it.
2. In **Settings → Hosts**, enter the address, SSH user and port. Verify the host fingerprint against another trusted source before authenticating. Prefer a dedicated, low-privilege SSH account.
3. Test the connection, choose a discovered agent, and start in a non-sensitive workspace. Review requested actions before approving them.

Agent commands and attachments run or are staged on the selected host. The selected CLI may in turn send prompts and files to its model provider. Never enter secrets into a conversation or paste them into an issue report. Configure mobile access over a private network; AgentLink does not provide a public SSH relay.

Host and Agent environment-value fields are configuration, not a credential vault. Keep API keys on the host or in the dedicated Model Channels key field. Use HTTPS for direct model channels. Local HTTP endpoints without keys can expose prompts and responses on the network. Requests do not follow redirects. Review the active permission policy before running tools.

## Development

Use Flutter with the Dart version required by `pubspec.yaml`, an Android SDK and JDK, and macOS with Xcode for iOS.

```sh
flutter pub get
flutter analyze
flutter test
```

See [local build and release instructions](release/README.md) for testing, coverage, Android preview APKs and unsigned iOS IPAs.

[Quality checks and gaps](docs/quality.md) records the measured baseline and what's not yet covered. Source is publicly visible; this project does not currently grant a general open-source license.
