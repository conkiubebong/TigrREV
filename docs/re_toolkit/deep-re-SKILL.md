---
name: deep-re
description: >-
  Dịch ngược / deobfuscate app Android bị bảo vệ (DexProtector, DoverRunner/AppSealing, OLLVM
  control-flow-flattening) trên máy này. Dùng khi cần: unpack packer, decompile lib native
  arm64 bị obfuscate, deflatten CFF, trace tell động bằng frida, hoặc chọn công cụ mạnh hơn
  Ghidra. Đóng gói đường dẫn công cụ thực tế + cú pháp đúng (Ghidra 24G heap, Codex recon,
  frida on-device, pcy190/deobfuscator, angr/Triton) + các bẫy đã gặp. Target hiện tại:
  mở com.VCB và com.lepor.astellia2.
---

# deep-re — RE / deobfuscate protector trên máy này

**ĐỌC `e:\github\AOSP_16_R2\docs\re-deobfuscation.md` TRƯỚC** — đó là tài liệu đầy đủ (clues, cách tìm,
bản đồ công cụ, phương pháp). Skill này là bản tra nhanh đường dẫn + cú pháp.

## Nguyên tắc cốt lõi
Packer thương mại (DexProtector/AppSealing) **mã hoá payload + string** và chống static (angr/IDA).
→ **DYNAMIC-FIRST**: để nó tự giải mã lúc chạy rồi frida quan sát/lật verdict. Static chỉ để lấy bản đồ
+ deflatten hàm cô lập. Nhóm công cụ MBA (msynth/GAMBA/MSiMBA/gooMBA) KHÔNG hợp (obfuscation ta là
flattening+packing, không phải MBA toán học).

## Công cụ + đường dẫn (có sẵn, không cần cài)
- **LLVM binutils** (recon ELF/string): `F:\Android_Build\android-ndk-r27\toolchains\llvm\prebuilt\windows-x86_64\bin\{llvm-readelf,llvm-objdump,llvm-nm,llvm-strings}.exe`
- **strings GNU**: `F:\Android_Build\mingw64\bin\strings.exe`. ripgrep: dùng `rg.exe` trong codex-path.
  ⚠ PortableGit `grep.exe` LỖI "signal pipe Win32 error 5" — đừng dùng.
- **TigrREV** (ƯU TIÊN cho decompile/disasm arm64 targeted — engine RE Tigr thuần của ta):
  CLI `F:\test_git\TigrREV\out\tigrrev.exe` (build: `daomai build --release cli\main.tg --path . -o out\tigrrev.exe`).
  Decompile **targeted, KHÔNG auto-analysis toàn file → KHÔNG OOM** trên lib obfuscate lớn (chỗ Ghidra chết).
  Lệnh lõi: `tigrrev inspect LIB` · `tigrrev function-starts LIB` (lấy biên hàm từ eh_frame_hdr) ·
  `tigrrev decompile LIB 0x<addr>` (1 hàm) · `decompile-region LIB OFF COUNT OUT [ADDR]` · `analyze-section LIB .text` ·
  `disasm-raw/analyze-raw/decompile-raw arm64 LIB ADDR COUNT` (snapshot runtime) · `symbols/strings/jni/relocations LIB`.
  Map offset-runtime (từ frida) → hàm: `function-starts` rồi tìm FDE có `address ≤ off < coverage_end`, decompile `address`.
  ✅ ĐÃ dùng 31/12: giải 3 hàm maps của libmediapage (9.5MB CFF) trong VÀI GIÂY khi Ghidra OOM 7h. Xem docs §0.1.
- **Ghidra headless** (chỉ khi cần đối chiếu): `E:\REA_APP\tools\ghidra\support\analyzeHeadless.bat`, JDK `E:\REA_APP\tools\jdk`.
  ⚠ `$env:GHIDRA_HEADLESS_MAXMEM="24G"`. **BẪY: auto-analysis OOM ngay ở 24G với lib ~10MB CFF** (treo hàng giờ,
  chết `OutOfMemoryError`). Nếu buộc dùng: heap 64G + `-noanalysis` (hoặc tắt Decompiler Parameter ID) rồi
  decompile hàm đích theo yêu cầu — ĐỪNG full auto-analysis. Thường TigrREV targeted ở trên nhanh+chắc hơn nhiều.
  Decompile list hàm: Jython postScript kiểu `...\native\ghidra_scripts\DecompTargets.py` (vaddr list → .c).
- **Codex CLI** (điều tra song song, việc NHỎ): `codex exec --sandbox workspace-write --skip-git-repo-check -C <dir> "<task_khong_co_dau_ngoac_kep>"`.
  ⚠ KHÔNG `--full-auto`; KHÔNG `--dangerously-bypass-*` (classifier chặn); KHÔNG dấu `"` trong prompt.
- **Frida on-device**: `daomaij -p <pid> -s <script.js>` (spawn `-f` lỗi → fast-attach). Xem docs/frida-re.md.
  **Trace callee tái dùng**: `assets/trace_callees.js` — sau khi TigrREV định vị offset hàm, hook list
  {name,off,args} để log arg (ptr→C-string), bytes, return lúc chạy. Dùng khi static đụng CFF plumbing
  (hàm tí hon/remap-state) → xem hành vi THẬT. Lưu ý observer-effect (hook có thể làm detector chết sớm).
- **Deobfuscator CFF**: `E:\REA_APP\tools\deobf\deobfuscator\` (pcy190, arm64 deflat, qiling+angr) —
  sửa `main.py`: filename + `analysis_flatten_blocks(0x<start>)` + `search_path(strategy=0/1)`.
  `E:\REA_APP\tools\deobf\AntiOllvm\` cần IDA (tham khảo). venv: `E:\REA_APP\tools\deobf\venv`.

## Quy trình (chi tiết §5 trong docs)
1. ELF recon: `.text` vs filesize lệch lớn = packer; segment RW lớn = payload mã hoá.
2. String recon (`-e s/l/b` + rg). Rỗng ⇒ string mã hoá ⇒ chuyển động.
3. **TigrREV decompile targeted** hàm nghi (verdict chain / decryptor / JNI_OnLoad): `function-starts` → map offset → `decompile 0x<addr>`, đào tiếp callee. KHÔNG OOM. (Ghidra chỉ khi cần đối chiếu, xem bẫy OOM.)
4. CFF cản đọc → deflatten hàm cô lập (pcy190/angr).
5. Frida trace tells + hook verdict onLeave — CHỈ sau khi biết return value đúng (hook mù → SEGV).
6. Dump payload sau khi giải mã (packer).

## Workspace RE
`E:\REA_APP\workspace\com.VCB\` · `E:\REA_APP\workspace\com.lepor.astellia2\`.
Target: mở 2 app. Không `twrp format data` khi flash (xem docs/rule.md).

## Tool giải mã nâng cao (E:\REA_APP\tools\re_decode, tải 2026-11-26 — memory re-decode-toolkit)
- **Unity il2cpp** (astellia2 Unity 6000.3.23): dump C# ra để đọc logic verdict/AppSecurity.
  - e_decode\frida-il2cpp-bridge — RUNTIME dump, KHÔNG cần global-metadata.dat (né mã hoá): `npm exec frida-il2cpp-bridge -- -f <pkg> dump --out-dir dumps`. ⚠ AppSealing anti-debug → frida dễ bị chặn.
  - e_decode\Il2CppInspectorRedux (LukeFZ) — STATIC Unity 6 + C# stub + auto-XOR plugin (`dotnet publish`).
  - e_decode\Il2CppDumper (Perfare) — STATIC cơ bản (metadata mã hoá cần giải trước).
  - cargo install il2cpp_dumper (Rust) — auto-XOR metadata (1/4/8-byte/rolling/position), Unity 6 v39.
- **Multi-byte XOR** (log AppSecurity `W AppSecurity: 5160796E...` — KHÔNG phải 1-byte): **xortool** (ĐÃ pip vào `E:\REA_APP\tools\python`, v1.1.0) — đoán key-length rồi recover. 1-byte XOR brute: script PS/py tự.
- **String-deobf arm64**: unicorn/qiling (`E:\REA_APP\tools\python` + deobf) emulate hàm giải chuỗi (cần chạy INIT trước để có key). FLOSS chủ yếu x86 PE.

## Kỹ thuật ĐỘT PHÁ đã dùng (VCB — SOLVED v1.0.43)
- **Probe app-context** (`E:\REA_APP\workspace\probe_env`, jni/probe.c mục 28/29): tái hiện ĐÚNG hàm check của protector (dlopen libc→dlsym `__system_property_find`→find) + smoking-gun (open prop-area file). Chạy uid app thật → thấy chính xác cái protector thấy. **Hiệu quả hơn static** khi protector né hook.
- **read_rtld.c** (scratchpad): đọc byte tại vaddr của process bất kỳ qua `/proc/pid/mem` (64-bit pread64; mksh Android số học 32-bit KHÔNG dùng được cho địa chỉ >4GB). Đo sạch KHÔNG frida (frida-gum hook rtld_db_dlactivity → ARTIFACT, bác giả thuyết sai).
- **SHADOW prop_info**: protector đọc `pi+4`/`pi+0x60` TRỰC TIẾP (né hook get/read) → `__system_property_find` trả con trỏ vào struct giả {serial@0,value[92]@4,name[64]@0x60} điền value=FAKE → direct-reader thấy fake mà KHÔNG đổi prop_area thật. (bionic/libc/bionic/system_property_api.cpp v1.0.43.)