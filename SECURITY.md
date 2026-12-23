# Security policy

## Reporting a vulnerability

Report vulnerabilities privately through GitHub security advisories. Open the Security tab of this repository, choose "Report a vulnerability", and describe the problem. Do not open a public issue for a vulnerability.

The maintainer reads advisories and replies as time allows. There is no response-time commitment.

## What this repository holds

This repository holds compose files, documentation and a validation script. It holds no secrets. The real configuration lives in `stack.env`, which `.gitignore` excludes, and in files on your own host, such as the Recyclarr password file.

If you find a credential, a private address or a personal hostname in any file here, report it through the same channel.

## Scope

In scope:

- A compose setting or a documented step that exposes a service, leaks a credential or weakens the VPN isolation of qBittorrent.
- A documented command that is unsafe to run as written.

Out of scope:

- Vulnerabilities in the upstream images and applications. Report those to the projects that publish them.
- Your own deployment choices, such as forwarding a service port to the internet.

Read [docs/security.md](docs/security.md) before you expose any part of the stack.
