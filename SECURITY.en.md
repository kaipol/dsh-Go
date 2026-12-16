# Reporting security issues

[中文](SECURITY.md)

Keep exploit details, credentials, private keys, real user data and complete diagnostic archives out of public issues, comments and pull requests.

## Report privately

Open this repository’s [Security Advisories](https://github.com/ccch1mneyyy/dsh-go/security/advisories) page.

- If **Report a vulnerability** is available, use it to submit a private report.
- Otherwise, open an issue asking only how to contact the maintainer privately. Wait for a private contact route. Do not describe the vulnerability, attach reproduction data or identify an affected deployment in that public issue.

A `SECURITY.md` file does not enable GitHub’s private vulnerability reporting feature. Confirm that you are using a private reporting form before submitting details.

## What to include

- App version, build number and relevant engine or plugin versions. Include the commit for source-level reports.
- Android version, device ABI and the connection in use, such as the local engine, SSH, DSH Remote or a ZCode Remote workspace.
- Impact, preconditions and minimal steps to reproduce the issue.
- A reproduction using fictional content, test accounts or synthetic fixtures, plus only the necessary redacted logs.
- What you have and have not verified, including results from other versions if available.

Keep real API keys, SSH private keys, login tokens, workspace links and QR codes out of reports. Manually review logs, recordings and diagnostic exports before sending them. If your credentials have been exposed, revoke or replace them with the relevant service first.

## Scope and testing boundaries

Reports may cover the Android app, Dart communication packages, bundled bridge, runtime patches and services maintained in this repository. Examples include credential exposure, unauthorized file access, missing approvals, unintended phone actions or text transfers. For third-party dependency issues, identify the component and pinned version.

Only reproduce issues using your own devices, accounts and data or in environments where you have authorization. Do not access other people’s content, perform destructive actions or disrupt live services. This policy grants no permission to test third-party services.

- The local engine can run tools and load plugins. Model requests and screen content needed for phone control may reach the configured provider. See [What the app sends](docs/guide/en/11-faq.md#what-the-app-sends).
- [Root Shell](docs/guide/en/04-phone-control.md#root-shell) is off by default. Each command requires a separate prompt on the phone, including in FULL mode. Root commands can change system state. Stopping a command cannot reverse changes already made.
- [ZCode Remote](docs/guide/en/14-all-features.md#zcode-remote) transfers text only when the user confirms. Reviewed DSH text goes to the focused ZCode editor, and selected workspace text returns as an unsent DSH draft. The apps do not automatically sync conversations or share session IDs. Treat connection links and QR codes as credentials.

## Handling and disclosure

Use the private channel to discuss reproduction, impact and fix verification, then coordinate public disclosure with the maintainer. Identify affected versions in the report. This policy makes no fixed response-time, repair-deadline, bounty or long-term version-support commitment.
