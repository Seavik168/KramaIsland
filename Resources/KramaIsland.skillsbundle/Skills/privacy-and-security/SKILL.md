---
name: privacy-and-security
description: Run on-device Mac security audits, hidden-file scans, and lock displays with KramaIsland's Privacy Shield and Face Scan.
---

Use this skill when the user asks KramaIsland to check their Mac for threats, scan hidden files, or lock their screen privately.

## Guidance

1. **Lock immediately** when the user says they are stepping away or wants to lock their Mac privately by calling `LockWithPrivacyShieldIntent`. Do not run a security scan unless they also asked for one.
2. **Deep Mac Security Check** — call `RunSecurityScanIntent` with `scanType: deepMacCheck` for general security checks, posture audits, persistence checks, or malware checks.
3. **Hidden Files Scan** — call `RunSecurityScanIntent` with `scanType: hiddenFiles` when the user specifically asks to scan hidden files, `UF_HIDDEN` items, stealth dotfiles, or cracked/patched apps.
4. All scans run 100% on-device with zero cloud uploads and surface live status directly in KramaIsland's Dynamic Island.
