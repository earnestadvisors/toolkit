# Earnest Advisors Toolkit

Reusable scripts and operational tools from Earnest Advisors for Windows,
Microsoft Intune, Microsoft 365, and related administration tasks.

## Available tools

[Windows Debloating Toolkit](windows/debloating/README.md) (v0.3.1):

1. [Dell cleanup](windows/debloating/02-Remove-DellSoftware.ps1) — removes selected
   Dell software while retaining the documented DCU, Core Services and Optimizer exclusions.
2. [Office cleanup](windows/debloating/03-Remove-OemMicrosoft365.ps1) — removes OEM
   Microsoft 365 entries and excludes Apps for Enterprise and Business.
3. [OneNote cleanup](windows/debloating/04-Remove-OemOneNote.ps1) — removes matching
   OEM OneNote entries independently.

The toolkit guide follows this script order and includes Audit/WhatIf support
and silent Intune deployment instructions. Office was tested by the owner;
OneNote live and Intune validation remain pending.

## Releases

Each published tool will identify its supported environment and operational
scope. Use a tagged release when deploying to managed devices. Read the tool's
documentation and use its preview mode, when available, before making changes.

The `windows-debloating-v0.3.1` release includes a complete toolkit snapshot and
`publication-receipts/windows-debloating.json` with file hashes. This receipt
supersedes the overlapping shared files in the earlier Dell v0.1.2 receipt;
the earlier receipt remains historical evidence for that tagged release.

Starting with v0.3.1, public tool paths begin at the platform: `windows/debloating/`.
The redundant `toolkits/` directory is removed. Update saved download URLs and
checkout paths from `toolkits/windows/debloating/` to `windows/debloating/`.
Earlier release tags retain their original layout; cleanup behavior is unchanged.

## Contributions

Issues and pull requests are welcome. Use synthetic examples and remove sensitive
information from logs or sample data. Report the tool version and relevant
environment details when describing a problem.

## License

This project is licensed under the [MIT License](LICENSE). Preserve applicable
copyright and license notices when reusing or distributing the content.
