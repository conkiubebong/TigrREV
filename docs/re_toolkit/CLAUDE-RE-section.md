## Reverse engineering (RE)

- Trước khi RE/deobfuscate app Android bị bảo vệ: nạp skill `deep-re` và đọc `E:\github\AOSP_16_R2\docs\re-deobfuscation.md` (clue, phương pháp, phát hiện ghi từng phần).
- **Engine RE chính là TigrREV** (`F:\test_git\TigrREV\out\tigrrev.exe`): decompile/disasm arm64 **targeted** (`function-starts` → map offset → `decompile 0x<addr>` → đào callee), KHÔNG auto-analysis toàn file. **Ghidra auto-analysis OOM ngay ở heap 24G với lib ~10MB CFF** — chỉ dùng Ghidra đối chiếu (heap 64G + `-noanalysis`).
- CFF (control-flow-flattening) trải logic qua nhiều hàm tí hon → đào tĩnh để lấy bản đồ + địa chỉ hook, rồi **dynamic-first** (frida trace callee lúc chạy; mẫu tái dùng `.claude/skills/deep-re/assets/trace_callees.js`; lưu ý observer-effect).
- Mỗi lần đào được phần mới: GHI ngay vào `docs/re-deobfuscation.md` + cập nhật skill `deep-re` để tái dùng, đừng để quên.
