# Earnest Advisors Toolkit

Reusable scripts and operational tools from Earnest Advisors for Windows,
Microsoft Intune, Microsoft 365, and related administration tasks.

## Available tools

- [Windows Debloating Toolkit](toolkits/windows/debloating/README.md) (v0.3.0)
  includes separate Dell, OEM Microsoft 365 and OneNote cleanup scripts.
  Office cleanup excludes Microsoft 365 Apps for Enterprise and Business.
  Includes Audit/WhatIf support and silent Intune deployment instructions.
  Office was tested by the owner; OneNote live and Intune validation remain pending.

## Releases

Each published tool will identify its supported environment and operational
scope. Use a tagged release when deploying to managed devices. Read the tool's
documentation and use its preview mode, when available, before making changes.

The `windows-debloating-v0.3.0` release includes a complete toolkit snapshot and
`publication-receipts/windows-debloating.json` with file hashes. This receipt
supersedes the overlapping shared files in the earlier Dell v0.1.2 receipt;
the earlier receipt remains historical evidence for that tagged release.

## Contributions

Issues and pull requests are welcome. Use synthetic examples and remove sensitive
information from logs or sample data. Report the tool version and relevant
environment details when describing a problem.

## License

This project is licensed under the [MIT License](LICENSE). Preserve applicable
copyright and license notices when reusing or distributing the content.
