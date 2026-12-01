# Security policy

This repository builds step-ca-uid: smallstep's step-ca image with the file
capability removed from its binary, so that it runs without capabilities. A
certificate authority's keys sign every certificate it issues, so a weakness
in this image or its build matters to everything that trusts the CA.

## Reporting a vulnerability

Please report privately, through GitHub: the repository's **Security** tab,
then **Report a vulnerability**. Do not open a public issue or pull request for
a security problem.

Useful details: the file or workflow concerned, what an attacker can do, and
how to reproduce it against the published image or one built from this
repository.

## Scope

- In scope: the `Dockerfile`, CI and the published images
  (`ghcr.io/patrickh298/step-ca-uid`).
- Out of scope: vulnerabilities in step-ca or smallstep's base image
  themselves; report those to smallstep. New step-ca versions arrive here
  through Renovate.
