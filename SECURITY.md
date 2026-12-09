# Security policy

## Scope

This is an educational reference application, not a hosted service or a
production-ready product. It has no authentication or authorization. Run it
on a trusted network or behind an appropriate access-control boundary.
Do not expose the counter endpoints to unrestricted public traffic.

Security reports concerning this repository's application, container image,
dependencies or release workflow are welcome. Deployment-specific issues
belong in the companion infrastructure repository.

## Supported versions

The latest published release is the target for security fixes, on a
best-effort basis. Earlier releases are retained for the educational upgrade
and rollback demonstration and are not maintained as separate security
branches. Review the current release's scan results before deployment.

## Reporting a vulnerability

Use GitHub's [private vulnerability reporting page](https://github.com/ugns/example-app/security/advisories/new)
when private reporting is enabled. If it is unavailable, contact a
repository maintainer privately through an established contact channel.
Do not publish vulnerability details, credentials, or exploit material in
public issues or pull requests. If you cannot reach a maintainer privately,
a public issue requesting a private contact channel without sensitive
details is appropriate.

Include the affected release or commit, image digest and architecture if
applicable, reproduction steps, and expected security impact. Remove
secrets and personal information from any supporting material. Test only
against systems you own or have permission to test.

Reports will be reviewed on a best-effort basis; no response-time or
remediation SLA is promised.

## Release security

Native AMD64 and ARM64 release images are scanned for vulnerabilities.
High or critical findings with available fixes block releases. A successful
scan is not a guarantee that an image has no vulnerabilities. Review the
attached SPDX SBOMs, scan reports and checksums, and deploy using the
verified OCI index digest. Releases built before public visibility do not
include GitHub-native signed provenance attestations.

See the [README](README.md) for runtime isolation and deployment guidance.
