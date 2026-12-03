# Committed-source secret scan review

## Subsequent release-candidate CI gate

`deployment/check_secrets.py` now checks the committed tree offline against the
immutable, reviewed `f9508b8` baseline. Provider/private-key detector findings
are never inherited as allowed. New keyword/entropy findings must either match
the same reviewed path/fingerprint or stop the job. Only two exact non-secret
exceptions are present: the scanner's synthetic self-test and the public Git
baseline revision metadata in that checker. There is no wildcard test-file
allowance. The detector self-check must pass and networking is blocked.

The Linux CI detector additionally matched two AWS-shaped substrings in the
vendored html2canvas minified data tables. The complete committed file was
verified byte-for-byte against the public upstream 1.4.1 release at
`https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js`.
Its SHA-256 is `e87e550794322e574a1fda0c1549a3c70dae5a93d9113417a429016838eab8cb`.
The sole provider-pattern exception requires that exact file/path/hash and the
AWS detector type; changed bytes or private-key findings remain blocked. This
does not allow arbitrary vendor files or inherited provider credentials.

The staged candidate gate passed with 46 path/fingerprints matching those exact
reviewed cases and no new provider/private-key findings. The older complete-tree
scan below remains historical evidence of how the baseline was reviewed. Final
committed SHA checks are reported in the handoff, not assumed from this policy.

Date: 2026-12-03. No secret values or source excerpts are reproduced here.

## Tool, scope and reproducibility

`detect-secrets==1.5.0` was installed into the approved temporary tools folder,
not added to application dependencies. `deployment/scan_commits.py` scanned
complete committed text blobs, rather than only a small regular-expression diff:

| Revision | Text blobs | Binary blobs excluded | Candidate occurrences |
|---|---:|---:|---:|
| `39f837e8d77b68dd22bec317329ea025572063b6` | 309 | 16 | 74 |
| `270a72460dd8896b1fb9bc730aeeb93b80787f7f` | 314 | 16 | 75 |
| `f9508b80736cc9d9efac208483359c12bab71b4d` | 315 | 16 | 75 |

Total: **224 occurrences**, **44 unique path/fingerprint pairs**. Multiple
occurrences refer to the same unchanged fixture in successive snapshots.
The scanner's synthetic self-check passed. Network verification was disabled
and Python socket connections were blocked while scanning. No candidate was
sent to a provider. Local `.env` contents were not scanned or printed.

The raw scanner correctly returned a non-clean exit status because it found
candidates. That is not a report of 224 production credential leaks and must
not be silently presented as an automated zero-finding pass.

## Contextual review

| Candidate group | Occurrences | Reviewed context / disposition |
|---|---:|---|
| Hex high entropy | 3 | Flutter SDK revision in `flutter_app/.metadata`; source-control metadata, not a credential |
| Offline-demo keyword matches | 27 | Existing demonstration password constants in `flutter_app/lib/local_database.dart` and `flutter_app/lib/login_screen.dart`; intentionally fixed demo data, not newly introduced Azure credentials |
| Test keyword / Basic Auth matches | 194 | Test-only passwords, mocked session/CSRF/secret fixtures, and a deliberately invalid example Basic Auth URL in Python/Flutter tests |

No high-confidence Azure/MySQL connection password, live provider token, or
private-key material was identified in the reviewed committed text. The scanner
reported no provider-key/private-key detector matches. A separate Git-tree
filename check found no committed `.env`, PEM/key, PFX/P12, JKS/keystore, or
Android `key.properties` files in the three snapshots.

This is a scoped source review, not proof that a fixed demo/test password has
never been reused on a real account. The owner must confirm that production
accounts do not use public fixture credentials. Keep `DEBUG=false`; never run
seed scripts or SQL dumps against the live database. Sixteen binary blobs per
snapshot were outside this text scanner's scope. Unreachable older history,
GitHub/Azure secret stores and the developer's untracked `.env` were not audited.

## Redacted evidence

The local JSON evidence contains only commit/path/line/detector/fingerprint and
triage hints, not secret values:

`C:\Users\ASIANC~1\AppData\Local\Temp\opencode\schoolsync-secret-scan.json`

Reproduce from the repository root (verify the temporary parent exists first):

```powershell
.\.venv\Scripts\python.exe -m pip install --target "C:\Users\ASIANC~1\AppData\Local\Temp\opencode\schoolsync-secret-tools" "detect-secrets==1.5.0"
.\.venv\Scripts\python.exe deployment/scan_commits.py --tools-path "C:\Users\ASIANC~1\AppData\Local\Temp\opencode\schoolsync-secret-tools" --report "C:\Users\ASIANC~1\AppData\Local\Temp\opencode\schoolsync-secret-scan.json"
.\.venv\Scripts\python.exe deployment/scan_commits.py --summarize-report "C:\Users\ASIANC~1\AppData\Local\Temp\opencode\schoolsync-secret-scan.json"
```

Review every new candidate on future revisions. Do not introduce a blanket
allowlist for all test files or dump candidate values into CI logs.
