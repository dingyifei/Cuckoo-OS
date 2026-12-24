# Set up Cuckoo OS with Claude Code or Codex

There is one route: the iOS addon in the [ios-addon folder](../ios-addon/README.md), built into RayNeo AI 1.0.37 (557). Prepare your own lawful, unencrypted copy of that app. The glasses firmware is a separate step, which you do yourself with the [flashing guide](../ios-addon/OTA.md). Never edit a version allowlist to fake compatibility.

The goal is to hand the repetitive work (environment checks, builds, merging and troubleshooting) to a coding assistant, so the developer mainly handles accounts, signing, device confirmation and real-device testing. **This is not a promise that one prompt gets past every install restriction, and it is not a finished-app install service.** For non-commercial study and research only.

## Give the assistant three things first

1. This repository: <https://github.com/dingyifei/Cuckoo-OS>. It is forked from the upstream project [Turbo1123/Turbo-IO](https://github.com/Turbo1123/Turbo-IO); for builds and flashing, this repository is the reference.
2. **A decrypted copy of RayNeo AI 1.0.37 (557) that you prepare yourself and have the right to use.** The build accepts no other version, and this repository doesn't provide one. You merge the addon into it and sign it yourself. An App Store install doesn't give you an unencrypted Runner.app, and it can't skip the version and hash checks.
3. The [full prompt on the front page](../README.md#use-a-coding-assistant), ready to copy. Do not ask the assistant to set up every component at once.

Open your own working folder in a desktop coding assistant and let it read files and run build commands within the scope of the task. For using Codex on a local project, see the [official quickstart](https://learn.chatgpt.com/docs/quickstart). Claude Code works with the same plain-language prompt in the project folder and does not need any cloud account specific to this project. If the assistant can only chat remotely, have it produce a checklist first, then continue in an environment that can reach your development computer; the cloud cannot see your phone on USB.

**Do not send API keys, signing passwords or login verification codes in the prompt as a "third thing".** Enter these only in your own app settings, the local credential store or the interactive signing tool.

## The route

| Goal | Assistant does first | User provides / confirms | Current bar |
| --- | --- | --- | --- |
| iOS official addon | [Addon guide](../ios-addon/README.md): tests and the zero-key preview first, then a local merge when the conditions are met | A lawful, compatible, unencrypted `Runner.app`, a personal certificate and provisioning profile, and device authorization | 1.0.37 (557); must pass the packager's exact input check. A normal encrypted App Store IPA cannot be merged directly |

The iOS official addon **is not a second, independent Bluetooth client**; it reuses the host app's pairing and recognition. Do not automatically uninstall the official app you are using. A signing conflict may need a separate test device or a recovery plan.

## Recommended setup flow

### 1. Environment and version precheck

The assistant first reports the current source commit, missing tools and the target device. In an existing project it first checks for uncommitted changes and does not overwrite or reset them.

When stock input is needed, iOS uses a lawful, compatible, unencrypted copy that the user prepares separately; keep the original and record its checksums. **Do not treat the "最新版" (latest version) shown on a download page as the version this project supports.** For an unknown version, report the actual version and the reason it was rejected, and wait for a compatible package or a new port. Do not change a SHA/UUID allowlist to fake compatibility, and do not provide or run a decryption bypass.

### 2. Verify first without touching the phone

- You can build the preview app first (`ios-addon/preview/build.sh`). It runs in the iOS simulator and needs no account and no key.
- If a build is missing an SDK or tool, see what the build needs in the [addon guide](../ios-addon/README.md#inputs), and install it or list what is missing. You do not need to reset the glasses first.
- You do not need to embed any key in the source to run this project. Merged outputs go in an ignored local folder and must not be uploaded to GitHub.

### 3. Signing, install and connection

The assistant can prepare commands and check outputs; the user picks their own certificate, unlocks the device and confirms trust or debugging authorization. Before any real install, restart, uninstall or rebinding, confirm the device and the current task, and keep the recoverable originals and personal data.

On iOS, keeping the Bundle ID does not mean you have the stock push or keychain entitlements. What the app was signed with is in `signing-entitlements.plist` in the [package folder](../ios-addon/README.md#package-a-release).

### 4. Fill in your own services and start with a minimal test

The official addon keeps the stock ASR. Test first without a model: Cuckoo › Settings › Developer › Test replies answers with a test text. Then set the address, the model name and your own key under Settings › Custom model. Turn on Web search (it uses TinyFish and needs its key) and Knowledge & agents only if you need them.

Once the model answers, test speaking into an answer that is read aloud, the voice exit phrases and Export archive. Test navigation separately; it uses Apple Maps. The user confirms the glasses display in person; a success receipt does not replace checking the lens. Do not turn on every paid service or upload long recordings at the start.

## Tasks you can add for the assistant

These goals are appended after the full prompt above. They do not widen the authorization for signing, credentials or device actions:

**Connect the glasses to your own knowledge base**

```text
After the basic phone conversation works, connect my own Codex knowledge base to Cuckoo › Settings › Knowledge & agents. This repository has only the phone side (ios-addon/KnowledgeClient.m): read there what the page asks a server, then build that server on my own computer.
First ask me which workspace and which data sources you may read. Default to read-only, keep authentication on, and do not expose a bare service.
Use a query with no sensitive content to verify task creation, completion, retrieval on the phone and display on the lens. Do not turn on auto-approve.
```

"Have Claude Code/Codex set it up for me" and "the glasses call a computer agent through Tools" are two different things. The second needs a server of your own: the address `https://<server>/api/turbo-knowledge`, with exactly that path, and a token of 32 to 128 letters, digits, `-` and `_`. This repository has no such server. The page can use Codex only; the other agents in its list, Claude Code among them, read "Not connected".

## What you should end up with

The assistant should give you: the source folder and version, reproducible commands, the outputs or the preview address, the test results, the settings the user must fill in, what was not tested, and how to clean up the processes it started. When it stops at a certificate, a compatible input or a physical confirmation, it should say so exactly, and not claim "all done". It may continue with local steps it is able to do, but it does not confirm the lens, signing or logins on the user's behalf.
