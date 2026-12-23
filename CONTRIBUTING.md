# Contributing

This repository is a generated mirror. The compose files and the example configuration are copied from a source repository that is not public. The documentation, the validation script and the CI workflow are maintained alongside them there.

## Issues

Issues are welcome. Use the bug or question template. Before you post logs, remove API keys, passwords, public IP addresses and domain names.

## Pull requests

You can open a pull request. Nothing merges here directly. The maintainer reviews the change and ports it by hand into the source repository, and the next generated copy brings it back. A change you propose can land under a different commit, with a different message and author line, and the pull request then closes with a link to the result.

To make a review quick:

- Run `bash scripts/validate.sh` and include the result.
- Keep one topic per pull request.
- Change a compose file only when you can show the problem with `docker compose config` output or a container log.
- Do not add real hostnames, domains, IP addresses or credentials. Use `example.com` and the documentation ranges `192.0.2.0/24`, `198.51.100.0/24` and `203.0.113.0/24`.

## Style for documentation

- Write plain, active sentences and use sentence-case headings.
- State only what you checked against the compose files or the upstream documentation, and name the upstream page when a claim depends on it.
- Show a command that checks the claim next to the claim.

## License

By contributing, you agree that your contribution is released under the MIT license in [LICENSE](LICENSE).
