# AgentLink

[简体中文](README.zh-CN.md) · [Build and release](release/README.md)

AgentLink is an iOS and Android client for talking to agent CLIs on SSH hosts you control. It displays the conversation while the agent runs on your computer or server. Install and authenticate the CLI on that host first. An existing LAN or private network is enough; a mesh VPN such as Tailscale is optional.

## Features

- Add and switch SSH hosts and conversations, stream replies, and discover or configure ACP, Codex JSONL and Claude Code backends. Features vary by CLI and version.
- Search local chat history, read Markdown and code blocks, and open a remote workspace browser or terminal.
- Connect with a password or private key. Credential storage is opt-in and uses the operating system's credential store.

## First connection

1. Make sure the phone can reach the SSH host and the desired agent CLI is installed on it.
2. In **Settings → Hosts**, enter the address, SSH user and port. Verify the host fingerprint against another trusted source before authenticating. Prefer a dedicated, low-privilege SSH account.
3. Test the connection, choose a discovered agent, and start in a non-sensitive workspace. Review requested actions before approving them.

Agent commands and attachments run or are staged on the selected host. The selected CLI may in turn send prompts and files to its model provider. Never enter secrets into a conversation or paste them into an issue report. Configure mobile access over a private network; AgentLink does not provide a public SSH relay.

Host and Agent environment-value fields are configuration, not a credential vault. Keep API keys on the host or in the dedicated Model Channels key field. Direct Model Channels require HTTPS and do not follow redirects.

## Development

Use Flutter with the Dart version required by `pubspec.yaml`, an Android SDK and JDK, and macOS with Xcode for iOS.

```sh
flutter pub get
flutter analyze
flutter test
```

See [local build and release instructions](release/README.md) for testing, coverage, Android preview APKs and unsigned iOS IPAs.

[Quality checks and gaps](docs/quality.md) records the measured baseline and what's not yet covered. Source is publicly visible; this project does not currently grant a general open-source license.
