# Permissions

Log of permissions requested and why.

| Date | Permission asked | Why | Result |
|------|------------------|-----|--------|
| 2026-12-02 | Run `bash -n scan.sh` (git bash) to syntax-check the script | Verify the bash script parses before handing it off / running it | Denied |
| 2026-12-03 | Run an end-to-end scratch test of `scan.sh` + `report.js` against temp fake repos in `/tmp` | Verify the progress indicators, JSON output, and markdown report before handing off | Denied |
