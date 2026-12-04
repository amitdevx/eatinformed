# Final verification notes

- Full supported mobile suite: **56 passed, 1 failed**. Failure: Passport avatar and cover do not follow an account switch. See supported.log.
- Targeted mobile suite: **37 passed, 1 failed**, same regression. See mobile.log.
- Analyzer: **0 errors, 29 warnings, 185 infos** (214 diagnostics). Existing warning baseline gate passes; infos are not gated. Actual output parsing matched all 29 warnings.
- **Environment limitation:** local Flutter is 3.50.0, Dart 3.14.0; workflow pins Flutter 3.41.9. These local results are not certification under the CI SDK. Re-run using the pinned SDK during execution. Some deprecation infos are SDK-specific.
- Web typecheck/lint/build passed; unit tests 13/13; Firebase integration 23/23; browser public-layout tests 3/3.
- Historical Android compiler failure confirmed: MainActivity.kt:340 nullable Intent receiver; compileReleaseKotlin failed. Subsequent history includes 8e786f8 safe-call repair and latest Actions run passed.
- All 186 IDs appear exactly once as task headings and exactly once in reconciliation rows.
- No source changes, commits, pushes or deployments performed. Audit/plan files and verification artifacts created only.

Logs in this directory preserve verification output. Browser tests cover public layout only. Device, signed upgrade, deployed rules/TTL and production end-to-end checks remain open.
