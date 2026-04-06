# Run Now: Identity Normalization (Safe)

This normalizes user identity naming so `SamAccountName` aligns with each user's UPN/name.

## Why this exists

Earlier lab seeds used mixed naming (for example, person name did not match `SamAccountName`).
The bridge and account tickets are now aligned to normalized identities.

## Safety model

- Preview mode is default (no changes).
- Apply mode is explicit with `-Apply`.
- Group memberships are preserved because account objects are updated in place.

## Run from DC01 (or CLIENT01 with RSAT)

1. Preview proposed changes:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ad-config\sync-ad-users-from-csv.ps1

2. Apply changes:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ad-config\sync-ad-users-from-csv.ps1 -Apply

3. Optional verification:

powershell -ExecutionPolicy Bypass -File C:\SysAdminArena\ad-config\check-samname-alignment.ps1

## Notes

- If `ActiveDirectory` module is missing, run from DC01.
- If you are mid-scenario, finish active tickets first, then apply normalization.
- The bridge template file uses normalized account names after this update.
