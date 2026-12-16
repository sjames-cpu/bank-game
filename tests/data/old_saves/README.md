# Sample old saves

Saves in older formats, for `tests/old_saves_test.gd`. Each holds a real career captured by `SaveGame.capture()` and is written the way its version wrote it. Version 1 has no `day_flow` section; version 2 has one. They were generated once. Don't edit them by hand. To change one, capture a new career the same way.

| File | Version | Saved when |
|---|---|---|
| `v1_mid_day.json` | 1 | At a clock-out part-way through Day 3 (2:15 PM): a Loan Officer, today's counters non-zero, staff net cash $412.50 |
| `v1_end_of_day.json` | 1 | At the End of Day summary, Day 4 (5 PM), with the vault's and loans' day closed |
| `v1_onboarding.json` | 1 | During onboarding, at the contract (Day 1, 8:30 AM) |
| `v1_promotion.json` | 1 | At the promotion to Branch Manager at a clock-out (Day 9, 1 PM) |
| `v2_switch_off_mid_day.json` | 2 | Part-way through Day 2 (11 AM), with the time-slot switch off (while the slot system was being built) |
| `v2_start_of_day.json` | 2 | A Loan Officer at the start of Day 6 (8:30 AM), made just before version 3 (the saved role) |
| `v2_end_of_day.json` | 2 | A Teller at the End of Day 4 summary, with the vault's and loans' day closed |
| `v2_onboarding.json` | 2 | A new career during onboarding, at the contract (Day 1, 8:30 AM) |
| `v2_branch_manager_end_of_day.json` | 2 | A Branch Manager at the End of Day 12 summary |
