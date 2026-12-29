# Lumora port R3 evidence

All logs are from 2026-12-29 local runs of the MAZHA Flutter checkout.

- `lumora_final_regress1.log`: 16-file broad regression, `+154: All tests passed!` (Home, Search, Details, HUD, glass, adaptive, shell, smoke).
- `p15fr3_test1.log`: four HUD/glass test files, `+88: All tests passed!`.
- `p15fr3_test2.log`: formal `PlayerPlaybackGroup` SDF control integration test, `+3: All tests passed!`.
- `lumora_adaptive_test2.log`: Home adaptive + smoke + compact adaptive, `+17: All tests passed!`.
- `lumora_final_analyze_lib.log`: full `flutter analyze --no-pub lib`, 366 existing warnings/infos, 0 errors.
- `p15fr3_analyze.log`: changed glass/HUD files, 1 existing test info, 0 errors.
- `lumora_final_format.log`: final `dart format` over the six changed Dart files.
- `build_2599.txt` + `build_2599.log`: release split-per-abi build 2599, exit 0; arm64 APK 19,910,495 bytes, SHA-256 `01AAEDB9DC4BF8F1969AC63E57FC98E21BDAFF49224C256C6C3BA8A01D54235A`. It was not installed.
- `lumora_device_state.txt`: fresh `adb devices -l` (empty) and `adb get-state` (`no devices/emulators found`).
- `lumora_home_test6.log`, `lumora_search_test.log`, `lumora_detail_test.log`: focused stage test logs retained for traceability.

No upstream runtime, Fold6 screenshots, recordings, or frame-time/temperature measurements exist in this directory because no device/emulator was connected. See `docs/migration/MAZHA_LUMORA_PORT_R3.md` for the explicit BLOCKED status.
