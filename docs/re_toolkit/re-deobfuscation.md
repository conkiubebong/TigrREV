# re-deobfuscation.md — Deobfuscate protector + bộ công cụ RE chuyên sâu

> Mở khi cần: dịch ngược app bị bảo vệ (DexProtector / DoverRunner-AppSealing / OLLVM),
> deobfuscate control-flow-flattening (CFF), hoặc chọn công cụ mạnh hơn Ghidra.
> Mục tiêu đang theo: mở được **com.VCB** (DexProtector) và **com.lepor.astellia2** (DoverRunner E20320).
> Liên quan: [spoof.md](spoof.md), [frida-re.md](frida-re.md), [vcb-dexprotector.md](vcb-dexprotector.md), [tools.md](tools.md).

---

## 0. QUY ƯỚC script RE (bắt buộc)

- **Mọi script RE viết bằng Tigr (`.tg`), chạy `daomai run`, KHÔNG viết bằng Python.** Gồm: script
  giải mã (XOR, string-decrypt), parse dump, biến đổi/sinh code, refactor, phân tích log, test.
  Thấy đang định viết `.py` thì dừng, viết `.tg`.
- Ngoại lệ (chỉ các trường hợp này): ① chạy bản gốc `.py` làm oracle khi port; ② công cụ bên thứ ba
  ta chỉ *gọi* chứ không *viết* (xortool, il2cpp dumper, angr/qiling, Ghidra, deobfuscator pcy190);
  ③ frida script phải `.js` (runtime frida); ④ lệnh shell một dòng cho thao tác hệ thống.
- **Engine RE của ta là `E:\github\TigrREV`** (framework RE native Tigr, có CLI `tigrrev` + `daomai run`
  + MCP). Khi cần decompile/disasm/trace-join arm64 obfuscate, ưu tiên TigrREV; Ghidra chỉ để đối
  chiếu ground-truth. Xem [tools.md](tools.md) §TigrREV.

---

## 0.1. TigrREV GIẢI ĐƯỢC libmediapage khi Ghidra OOM (31/12)

**Ghidra headless (heap 24G) OOM** (`java.lang.OutOfMemoryError: Java heap space`) ở pha
auto-analysis trên `libmediapage.so` (9.5MB, CFF) — treo ~7h ở trần 24G, chưa ra gì, phải kill.
**TigrREV decompile targeted xong trong vài giây** (không auto-analysis toàn file → không OOM):
`tigrrev function-starts` (18.663 hàm từ eh_frame_hdr) + `tigrrev decompile <addr>`.

3 site đọc `/proc/self/maps` (từ frida: +0x6dc3f8, +0x4f5700, +0x7134cc) nằm trong **wrapper nhỏ
có stack-canary** (`tpidr_el0`), KHÔNG chứa logic quét maps:
- hàm 0x6dc150 & 0x713228 (216B, gần giống nhau): lấy canary, `x0=arg+7/8/9, x1=2` →
  `call sub_6772504` → `x2=1,x3=4,x4=4` → `call sub_7331780`.
- `sub_6772504` (0x675718, 52B): đọc 1 byte `[x0]` (atomic/thường) trả `byte & 1` = accessor cờ.
- `sub_7331780` (0x6fdfc4, 337 dòng): chuỗi so độ dài (#3/#4/#5) → gọi `sub_4746240`.
- hàm 0x4f36b4 (80B): tính `arg_x0-arg_x1` so #8 (kiểm độ dài), đuôi có `data_word`/phi x86 =
  artifact lifter vùng obfuscate.

⇒ Logic phát hiện **trải mỏng qua nhiều hàm tí hon** (CFF). Chuỗi đã đào:
- `sub_7331780` (337 dòng): cascade so độ dài (#3/#4/#5) → gọi `sub_4746240`.
- `sub_4746240` (24B): remap state (arg==4→2, arg==3→0, else→arg) = **bookkeeping CFF state-machine**, KHÔNG phải check ngữ nghĩa.

**KẾT LUẬN phương pháp:** chain tĩnh dẫn vào plumbing flattening, không ra verdict ngữ nghĩa →
**DYNAMIC-FIRST** là đúng cho CFF kiểu này (đào tĩnh để lấy bản đồ + địa chỉ hook, rồi frida trace
callee lúc chạy xem path/bytes/return THẬT). Output tĩnh: scratchpad `mediapage_fn_*.c`, `mediapage_callee_*.c`.

### Quy trình RE chuẩn (TigrREV-first, tái dùng)
1. `tigrrev inspect LIB` → format/arch/sections. `tigrrev function-starts LIB` → biên hàm (eh_frame).
2. Map offset-runtime (từ frida) → hàm: tìm FDE `address ≤ off < coverage_end`, rồi `tigrrev decompile LIB 0x<address>`.
3. Đào callee theo `call sub_*`; hàm tí hon + remap-state + `data_word` = CFF plumbing → DỪNG đào tĩnh sâu.
4. Chuyển dynamic: frida hook các hàm đã định vị (wrapper + callee), log arg (con trỏ→đọc chuỗi), bytes đọc, return.
   Dùng fast-attach + stealth (quan sát observer-effect). Script mẫu: skill deep-re `assets/trace_callees.js`.
TigrREV = engine RE chính (xem [tools.md](tools.md)); Ghidra chỉ đối chiếu (bẫy OOM, xem §0.1 trên).

### Dynamic trace 31/12 (frida fast-attach, `assets/trace_callees.js`) — kết quả + bài học
- Game **sống ~20-40s dưới fast-attach** (khác lần trước chết 3-5s) — đủ để trace.
- `sub_6772504` (flag_read): **poll ~30k lần/20s, ret=1** = spinlock/gate nóng (nhiễu, đã bỏ khỏi hook).
- `sub_7331780` (len_cascade) + `sub_4746240` (state_remap): fire hàng trăm lần = **helper CFF-dispatch nóng**, không riêng maps.
- 3 "wrapper maps" (0x6dc150/0x713228/0x4f36b4): **KHÔNG fire** cả 2 lần (60s). Và path-watch libc
  `open/openat/fopen` **KHÔNG thấy `/proc/self/maps`** mở suốt 40s.
- ⇒ **maps đọc qua RAW syscall `svc` (né hook libc open)**. Muốn bắt scan thật: hook tầng `read()`/`fgets()`
  trên fd của maps (như `stealth_report.js` cũ) hoặc tầng syscall (MemoryAccessMonitor / ptrace), KHÔNG phải open().
  Quy kết tĩnh "3 offset = hàm đọc maps" cần xét lại — detection thiết kế **chống hook** (raw svc + CFF + poll-gate).
- Template `trace_callees.js` nay có PATH_WATCH (timestamp + backtrace FUZZY về `libmediapage+off` → map ra caller thật bằng TigrREV).

---

## 1. Hai target + bản chất bảo vệ

| App | Lib bảo vệ | Loại | Triệu chứng |
|---|---|---|---|
| com.VCB | `libdexprotector.so` (443KB) | **DexProtector** — packer/stub loader | SIGSEGV 0x0 lúc launch |
| com.lepor.astellia2 | `libmediapage.so` (9.52MB) | **DoverRunner/AppSealing** — CFF + packer | verdict **E20320** "Internal Error" → self-kill |

Workspace RE: `E:\REA_APP\workspace\com.VCB\` và `E:\REA_APP\workspace\com.lepor.astellia2\`.

---

## 2. CÁC MANH MỐI (clues) + CÁCH TÌM RA

### Clue 1 — VCB `libdexprotector.so` là STUB LOADER mã hoá, không phải logic trần
**Phát hiện:** File 443KB nhưng `.text` chỉ **9KB** (0x2344), **chỉ 1 symbol động** `JNI_OnLoad @0x448`,
và **1 segment RW 428KB** (`0x68d39`) ở vaddr `0xf638` = **payload mã hoá**. KHÔNG có plaintext
`ro.boot.*` / `verifiedbootstate` / `attest` / `keystore` / `TEE` / `StrongBox` / OID `1.3.6.1.4.1.11129.2.1.17`.
`.rodata` nhỏ (0xd0 byte) chứa 1 bảng tra ~ key-schedule/substitution của bộ giải mã.

**Hệ quả:** Mọi check firmware/bootloader/attestation nằm TRONG payload mã hoá, chỉ hiện khi
`JNI_OnLoad` **giải mã lúc chạy** vào memory. ⇒ Static trên file = vô ích. Hai đường:
(a) **dump memory động** sau khi JNI_OnLoad giải mã; (b) reverse chính stub `JNI_OnLoad` 9KB (bộ giải mã nhỏ, khả thi).

**Cách tìm:** Codex CLI chạy `llvm-readelf -lSW --dyn-syms` + `llvm-objdump -s -j .rodata -j .dynstr` +
`llvm-strings` (NDK r27) trên `libdexprotector.so`. Xem `E:\REA_APP\workspace\com.VCB\codex_dp_recon.log`.

### Clue 2 — astellia2 `libmediapage.so` MÃ HOÁ cả string (verdict không ở dạng trần)
**Phát hiện:** Quét `strings` (ASCII + UTF16-LE/BE) toàn 9 lib của app → **KHÔNG** có `E20320`,
`Internal Error`, `verdict`, hay mã `E\d{5}` trong `libmediapage.so`/`libmain.so`. Chuỗi "Internal error"
chỉ xuất hiện ở libunity/libFirebase (vô can). Vùng `0xe00000+` của libmediapage toàn **chuỗi rác** (dữ liệu mã hoá).

**Hệ quả:** Chuỗi verdict "E20320" là **decrypt/sinh lúc runtime**. Static string search CHẾT.
Phải: (a) frida bắt lúc runtime; (b) Ghidra decompile hàm giải mã/verdict.

**Cách tìm:** Codex CLI `strings -e {s,l,b}` + ripgrep regex `E20320|Internal Error|verdict|\bE[0-9]{5}\b`
trên tất cả `*.so`. Xem `E:\REA_APP\workspace\com.lepor.astellia2\codex_e20320_recon.log`.

### Clue 3 — Verdict chain của astellia2 (từ RE trước, rizin/frida)
Thread verify `0x7da7fc` → orchestrator `0x5bfed0` → verdict `0x5e0da4` (x0=1) → khi FAIL rẽ `err_477310`
(tại `0x5e105c`). Hàm đọc-tell: integrity `0x64dc24`, exynos-check `0x631cd0`, decrypt `0x8029b4`,
GOT-snapshot `0x7bbfe0`, antidebug `0x8093b4`, threadscan `0x76af1c`. Chi tiết: [frida-re.md](frida-re.md).
⚠ Hook mù các hàm này → SEGV vì chúng "integrated" (caller cần return value).

### Clue 4 — Raw-syscall tells lộ phần cứng S8 thật (không spoof được từ userspace)
DoverRunner/DexProtector đọc raw: `uname(160)` (kernel 4.4.302), `getauxval(HWCAP)` (0xff ARMv8.0),
`sched_getaffinity` (8 core), `sysinfo`, `faccessat`. Những cái này phản ánh **Exynos8895 S8 thật** ≠ A54 spoof.
Fake HWCAP → SIGILL. ⇒ đây là lý do spoof đơn giản không đủ. Chi tiết: [spoof.md](spoof.md) §raw-syscall.

### Clue 5 — Nguyên tắc rút ra: packer thương mại ⇒ DYNAMIC-FIRST
Cả 2 đều mã hoá payload + string và chống static (angr/IDA). Deflatten tĩnh chỉ ăn khi 1 hàm cô lập
là OLLVM-CFF thuần. Vũ khí mạnh nhất = để protector **tự giải mã lúc chạy** rồi frida quan sát/lật verdict —
lúc runtime luồng thật chạy tuyến tính, CFF tan biến.

---

## 3. BỘ CÔNG CỤ (đường dẫn thực tế trên máy)

### 3.1 Binutils/LLVM (recon tĩnh nhanh — KHÔNG cần cài gì)
NDK r27 có sẵn, dùng trực tiếp:
```
F:\Android_Build\android-ndk-r27\toolchains\llvm\prebuilt\windows-x86_64\bin\
  llvm-readelf.exe  llvm-objdump.exe  llvm-nm.exe  llvm-strings.exe
```
`strings` GNU: `F:\Android_Build\mingw64\bin\strings.exe`. ⚠ Git PortableGit `grep.exe` BỊ LỖI
"couldn't create signal pipe Win32 error 5" → dùng **ripgrep** của codex thay thế:
`C:\Users\Admin\.codex\packages\standalone\releases\0.170.0-x86_64-pc-windows-msvc\codex-path\rg.exe`.

### 3.2 Ghidra headless (decompile — mạnh, miễn phí)
`E:\REA_APP\tools\ghidra\support\analyzeHeadless.bat`. JDK: `E:\REA_APP\tools\jdk`.
⚠ **Heap mặc định 2G → OOM trên lib >5MB.** PHẢI đặt `GHIDRA_HEADLESS_MAXMEM=24G` (máy 128GB RAM).
Pattern decompile hàng loạt bằng Jython postScript: xem `E:\REA_APP\workspace\com.lepor.astellia2\native\ghidra_scripts\DecompTargets.py`
(nhận list vaddr → ghi pseudocode ra `.c`). Lệnh:
```powershell
$env:JAVA_HOME="E:\REA_APP\tools\jdk"; $env:GHIDRA_HEADLESS_MAXMEM="24G"
& "...\analyzeHeadless.bat" <proj> <name> -import <lib.so> -scriptPath <dir> -postScript DecompTargets.py -deleteProject
```

### 3.3 Codex CLI (recon/điều tra song song — việc nhỏ, prompt ngắn)
`C:\Users\Admin\AppData\Local\Programs\OpenAI\Codex\bin\codex.exe` (v0.170, login ChatGPT).
**Cú pháp ĐÚNG** (đã sai nhiều lần):
```powershell
codex exec --sandbox workspace-write --skip-git-repo-check -C <dir> "<task>"
```
- KHÔNG có `--full-auto` (lỗi unexpected argument). KHÔNG dùng `--dangerously-bypass-*` (bị classifier chặn).
- **KHÔNG để dấu `"` trong prompt** → PowerShell tách nhầm argument. Viết liền không ngoặc kép.
- Giao việc NHỎ, cụ thể (1 file, 1 mục tiêu). Nó tự tìm được llvm-tools/ripgrep.

### 3.4 Frida động (mũi chính — on-device)
`daomaij` = frida-inject trên máy: `daomaij -p <pid> -s <script.js>` (spawn `-f` lỗi → fast-attach).
Client Windows enumerate: `F:\Android_Build\python_3.11\python.exe` (frida 17.6.2). Chi tiết: [frida-re.md](frida-re.md).
Script trace tell: `E:\REA_APP\workspace\com.lepor.astellia2\native\trace_tells.js`.

### 3.5 Deobfuscator CFF đã tải về (`E:\REA_APP\tools\deobf\`)
- **`deobfuscator\`** (pcy190) — deflat **arm64 ✅** (qiling+angr+capstone+keystone). Sửa `main.py`:
  `filename` + `analyzer.analysis_flatten_blocks(0x<func_start>)`, rồi `emulator.search_path(strategy=0 hoặc 1)`.
  → xuất binary đã deflatten. Ví dụ repo chính là `libVPhoneGaGaLib.so` (lib spoof phone — rất hợp).
- **`AntiOllvm\`** — arm64 nhưng **cần IDA Pro export CFG** (`ida_get_cfg.py`). Ta chưa có IDA → tham khảo.
- **`pylibs\`** — deps cài bằng `pip install --target` (capstone/keystone/unicorn/qiling OK; angr lỗi bitstring).
- **Python RE self-contained**: `E:\REA_APP\tools\python\python.exe` (copy từ build python) — `python311._pth`
  đã trỏ `E:\REA_APP\tools\deobf\pylibs` nên `import unicorn,qiling,capstone,keystone` chạy thẳng, KHÔNG cần
  sys.path/PYTHONPATH. ⚠ Khi sửa `._pth` PHẢI ghi **không BOM** (PS `Set-Content -Encoding utf8` thêm BOM →
  hỏng dòng `python311.zip` → fatal "Python path configuration"). Dùng `[IO.File]::WriteAllText(path,txt,UTF8($false))`.
  (Emulate stub: unicorn 2.1.4 + qiling 1.4.6 đã sẵn.)

---

## 4. BẢN ĐỒ CÔNG NGHỆ DEOBFUSCATION (mạnh hơn Ghidra, theo khía cạnh)

Không có 1 công cụ thắng mọi dạng. Chọn theo loại obfuscation:

| Công cụ | Công nghệ | Mạnh ở | arm64 | Cần IDA? | Hợp ca ta? |
|---|---|---|---|---|---|
| **Ghidra** | decompiler | map tổng quát, miễn phí | ✅ | ✗ | ✅ nền tảng |
| **IDA Pro + Hex-Rays** | microcode | decompiler mạnh nhất TT | ✅ | — | cần license |
| **D-810 / D-810 NG** | microcode + Z3 | **OLLVM CFF, opaque, MBA** | ✅ | ✅ | gold nếu có IDA |
| **gooMBA** | microcode | MBA (biểu thức toán rối) | ✅ | ✅ | ta ít MBA |
| **Triton** | Dynamic Symbolic Exec | ngữ nghĩa mã máy, DSE, Z3/Bitwuzla | ✅ AArch64 | ✗ | ✅ **nên thêm** |
| **angr** | symbolic + VEX IR | đường thực thi, deflat | ✅ | ✗ | ✅ (pcy190 dùng) |
| **Miasm** | IR + symbolic | build deobfuscator riêng | một phần | ✗ | khá |
| **Binary Ninja** | LLIL/MLIL/HLIL | đa tầng IR | ✅ | ✗ | cần license |
| **msynth** | program synthesis | tái tạo biểu thức ~ Miasm | — | ✗ | MBA — ít hợp |
| **MSiMBA / GAMBA** | algebraic simplify | MBA bán/phi tuyến | — | ✗ | MBA — ít hợp |
| **Remill + LLVM** | binary→LLVM bitcode | lift để tối ưu LLVM | ✅ | ✗ | nặng, tham khảo |
| **SATURN** | LLVM IR | khôi phục/tối ưu logic | thiên x86-64 | ✗ | ⚠ không auto arm64 |
| **XSmir** (CCS 2025) | program synthesis mới | vượt Syntia/Xyntia, không bám mẫu | — | ✗ | nghiên cứu |

**Chốt cho 2 app của ta** (CFF + packer, *không* phải MBA toán học):
mạnh nhất thực dụng = **Frida (động)** + **Ghidra (map)** + **angr/pcy190-deobfuscator** (deflat hàm cô lập)
+ **Triton** (DSE nếu cần verify ngữ nghĩa). Nhóm MBA (msynth/GAMBA/MSiMBA/gooMBA) KHÔNG hợp vì obfuscation
của ta là flattening + packing, không phải biểu thức số học rối.

---

## 5. PHƯƠNG PHÁP (quy trình chuẩn khi gặp lib bảo vệ mới)

1. **ELF recon (phút đầu):** `readelf -lSW --dyn-syms` + `objdump -s -j .rodata/.dynstr` →
   kích thước `.text` vs file (lệch lớn = packer), đếm symbol, tìm segment RW lớn (= payload mã hoá).
2. **String recon:** `strings -e {s,l,b}` + ripgrep tìm verdict/property/path. Rỗng = string bị mã hoá
   ⇒ chuyển sang động.
3. **Decompile có định hướng:** Ghidra headless (24G heap) + Jython postScript decompile list hàm nghi
   (verdict chain, decryptor, JNI_OnLoad) ra `.c`.
4. **Nếu CFF cản đọc:** deflatten hàm cô lập bằng pcy190/deobfuscator (arm64) hoặc angr; chỉ làm hàm nhỏ.
5. **Động (mũi chính):** frida trace tells (openat/faccessat/__system_property_get/uname/getauxval/syscall)
   + hook verdict chain onLeave — nhưng CHỈ sau khi §3 cho biết return value đúng (tránh hook mù → SEGV).
6. **Dump payload packer:** sau khi JNI_OnLoad giải mã, dump vùng memory đã decrypt → phân tích như ELF thường.

---

## 6. VIỆC TIẾP THEO
- [ ] Ghidra 24G decompile `libmediapage.so` verdict chain (đang chạy) → đọc `decomp_targets.c`.
- [ ] Ghidra decompile stub `JNI_OnLoad@0x448` của `libdexprotector.so` (chỉ 9KB) → hiểu bộ giải mã VCB.
- [ ] Cài lại venv + angr/qiling/triton; thử pcy190/deobfuscator deflat 1 hàm verdict cô lập.
- [ ] Frida dump payload đã decrypt của cả 2 (static đã bế tắc do mã hoá).

---

## 6b. ASTELLIA2 — TRẠNG THÁI 2026-11-26 (sau sync profile A245N)
**Xác nhận bằng test on-device:** sync đủ profile A245N (cpuinfo/gpu/dromite/screen/kernel_release nhất
quán Helio-G99) + CLEAR_RAM + relaunch → **VẪN crash ~35-40s qua activity `yb.b`** (AppSealing exit).
⇒ Crash do **AppSecurity E20320 self-kill** (kiểm tra môi trường), KHÔNG do tell profile device.

**❌ FRIDA LÀ NGÕ CỤT (5 lần thử đều "Process terminated"):** `native/bypass_v{4,5}.js`+`bypass_kill.js`
chặn kill/tgkill/exit/abort/syscall-kill + Java killProcess/System.exit/Runtime.exit + no-op err_477310 +
hook `com.doverunner.appsecurity.AppSecurityPreDrawListener.onPreDraw` → **đều chết**. Lý do: AppSealing có
**IAT/GOT-snapshot anti-hook `0x7bbfe0`** (chụp GOT fork/socket/uname/inotify XOR-xorshift) phát hiện
frida-gum → tự kết liễu đường khác. ⇒ **Đường đúng = KHỬ TELL ở ROM** để verdict PASS tự nhiên (như VCB),
KHÔNG hook.

**Tập tell (EnvProbe 2026-11-20, `RE_REPORT_Astellia2_AppSecurity.md` + `aosp_daomai_audit/RAW_SYSCALL_SURFACE.md`):**
| Tell | Nguồn | Fix ở tầng | Trạng thái 2026-11-26 |
|---|---|---|---|
| uname.release = kernel S8 thật | syscall 160 | seccomp uname-trap (SIGSYS fill utsname) | ✅ **ĐÃ FIX** (trap trả A245N `6.12.38-...A245NKSSBFZH6-4k`) |
| /proc/version (file) vs uname | VFS bind-mount | daomai bind-mount /proc/version | ⚠️ shell=4.4.302; app-uid phải khớp uname A245N — **cần verify + update banner** |
| artifact file EXISTS | faccessat/stat | `fake_open_stat_access.cpp is_blocked_path` (như VCB) | ❌ `/system/bin/daomais`, `/system/etc/daomai_km/default_keybox.xml`, `/data/daomai_boot_logcat.txt` còn lộ → **thêm vào hide-list (gate app-uid)** |
| CPU: sysconf=1 vs cpuinfo=8 | sched_getaffinity/sysconf | seccomp-trap sched_getaffinity hoặc fix sysconf | ❌ (8 core HỢP A24 Helio-G99; bug là sysconf=**1** mâu thuẫn — tìm nguồn) |
| /proc/cpuinfo part = Exynos8895 | VFS | bind-mount /proc/cpuinfo theo cpuinfo_cpu_part prop | ❌ cần verify app-uid |
| AT_HWCAP = 0xff | getauxval (execve set) | **kernel/ptrace** (userspace không được; fake cao → SIGILL) | ❌ KHÓ |
| ptrace(TRACEME) = -1 traced | ptrace 117 | hiểu injection daomai (sao app bị trace) | ❌ KHÓ |
| maps deleted=12/memfd=5 | /proc/self/maps | cơ chế inject in-memory của daomai | ❌ KHÓ |

**Ưu tiên fix (dễ×impact, 1 chu kỳ rebuild+reflash gộp):**
1. **Artifact hiding** (DỄ, như VCB): thêm 3 path daomai vào `is_blocked_path` gate app-uid → access/stat ENOENT.
2. **/proc/version** app-uid khớp uname A245N (update banner bind-mount).
3. **/proc/cpuinfo** app-uid fake theo cpuinfo prop (part/Hardware = Helio-G99).
4. **sysconf/sched_getaffinity** = 8 nhất quán.
Tell KHÓ (HWCAP/ptrace/maps-memfd) = kernel/injection-level → cần đánh giá riêng; có thể là rào cuối khiến
game không pass được nếu không làm sâu.

### 6b.1 ĐO LẠI tell surface 2026-11-26 (EnvProbe, sau mọi fix gần đây) — CHỈ CÒN 3 tell thật
⚠ EnvProbe abort NGAY khi mở do **`egl=meow` phá HWUI**: RenderThread "couldn't find OpenGL ES implementation"
(HWUI loader đọc `ro.hardware.egl`=meow + `ro.board.platform`=mt6789 + `chipname`='' → không có driver khớp;
chỉ có `libGLES_mali.so`). Game Unity sống vì load EGL đường riêng; app HWUI thường CHẾT. **Fix: `egl=mali`**
(`setprop persist.daomai.0.egl mali` tạm; seed A245N `egl` ĐÃ sửa meow→mali). Sau đó probe chạy, verdict:

**8/12 tell 2026-11-20 ĐÃ HẾT** (fix cùng uname-trap + file-hide + profile sync):
- ✅ artifact ẩn khỏi app (`daomais`/`default_keybox.xml`/`daomai_boot_logcat.txt` = visible=0 ở app-uid, dù shell thấy)
- ✅ uname = A245N `6.12.38-...A245NKSSBFZH6-4k`; **/proc/version file == uname** (hết mismatch §8.1)
- ✅ CPU nhất quán 8 (affinity=sysconf=cpuinfo=online=8; hết "sysconf=1 vs 8"); raw-svc uname==libc (không hook libc)

**3 tell còn (verdict vẫn WOULD TERMINATE):**
| Tell | Thật? | Fix |
|---|---|---|
| `[parent] ppid=5316 exe=<unreadable>` | ❌ **FALSE-POSITIVE** — pid 5316 = **zygote64**; mọi app hợp lệ đều không đọc được exe zygote (hidepid) | bỏ qua |
| `[auxval] AT_HWCAP=0xff` | ✅ **PHẦN CỨNG** — S8 Exynos8895=**ARMv8.0** (bit 0-7: fp/asimd/aes/pmull/sha/crc32); A24 Helio-G99=**ARMv8.2** (thêm atomics 0x100, fp16, dotprod…). CPU thật KHÔNG có lệnh v8.2 → fake HWCAP cao → **SIGILL** khi app chạy lệnh đó | ❌ chỉ spoof-thành-ARMv8.0, hoặc kernel-fake (rủi ro SIGILL) |
| `[maps] deleted=12 memfd=5` | ✅ **chữ ký inject daomai** (hook load qua memfd/anon) | ⚠️ daomai **scrub dòng `(deleted)`/`memfd:` khi app đọc /proc/self/maps** (read-hook sẵn có) — FIX ĐƯỢC |
| `[buildprop] /system/build.prop không đọc được` | ⚠️ mơ hồ (app thường đọc được system_file; ở đây block) | mở block thì app đọc GSI≠A245N → tell khác; chưa rõ AppSecurity có dùng |

**KẾT LUẬN CHIẾN LƯỢC:** Tell DỄ đã fix hết. Rào còn lại:
1. **HWCAP (v8.0 vs v8.2)** = mismatch phần cứng nền tảng — **lý do sâu nhất game khó pass** khi claim A24 trên S8.
   Hướng khả dĩ: (a) spoof thành máy **Exynos8895/ARMv8.0** (S8/Note8 — seed khác, kernel/fp khớp thật) để HWCAP
   trùng; (b) kernel-fake HWCAP (rủi ro SIGILL nếu app thực thi lệnh v8.2); (c) chấp nhận không pass.
2. **maps memfd/deleted** = fix được bằng scrub read-hook (ROM).
3. Chưa chắc AppSecurity dùng tell NÀO (probe là mô phỏng). Ground-truth duy nhất = game. Thử: fix maps-scrub +
   egl seed + (build.prop), rebuild+reflash, re-test; nếu vẫn crash ⇒ HWCAP là rào thật ⇒ cân nhắc đổi spoof-target
   sang ARMv8.0.

**Công cụ:** EnvProbe log `/sdcard/Android/data/com.rea.envprobe/files/envprobe_log.txt` (pull về đọc verdict);
cần `egl=mali` để probe không abort HWUI.

### 6b.2 ĐO ĐỘNG game thật 2026-11-26 — verdict code + offline test (QUYẾT ĐỊNH)
Chạy game thật + bắt logcat tag `AppSecurity` + poll `ss -tn`:
- **Verdict HIỆN TẠI = `[Report] Kill Process [D10001] [1000106]`** → launch activity `yb.b` → tự chết. (E20320
  ở report 2026-11-20 là code CŨ; tell được fix dần ⇒ detection đổi sang **D10001**. AppSecurity BUILD 3.3.0.0 —
  code 3.x renew từ 3.0.0.0, khác bảng 2.x 5-digit.)
- **OFFLINE (airplane, 0 kết nối ngoài) VẪN crash** cùng code `D10001[1000106]`, chỉ chậm hơn (~47s vs ~37s
  online = chờ network timeout). ⇒ **CRASH LÀ VERDICT LOCAL, KHÔNG phải thuần server-side.** (Tin tốt: khử tell
  local vẫn cứu được; không bị chặn cứng bởi attestation server.)
- Network: game CÓ gọi **AWS Tokyo ap-northeast-1** (18.183.37.28/60, 13.197.118.140) — cùng vùng
  `api.appsealing.com`/`api.doverunner.com` (đều AWS Tokyo) ⇒ SDK có phone-home, nhưng offline test chứng minh
  kill KHÔNG phụ thuộc nó. libmediapage.so mã hoá string nên **không có URL trần** (static chết).
- **D10001 = AppSealing detection code 3.x** (category; `1000106` = detailed 7-digit). Bảng nghĩa ở
  **support.doverunner.com/hc/en-us/articles/47891997835545** (403 với fetch tự động — **user mở browser đọc giúp**,
  hoặc helpcenter.appsealing.com). iOS tương đương = integrity/hash (`DETECTED_HASH_MODIFIED`) ⇒ **nghi D10001 =
  code-integrity** (hash code mã hoá bị sai trong RAM/đọc file). Nếu đúng: liên quan daomai hook file/maps làm
  AppSealing đọc chính nó khác baseline — CÙNG HỌ bug với VCB find() (daomai can thiệp I/O của protector).

**NEXT (để crack game):** (1) lấy nghĩa **D10001 + 1000106** (user mở trang DoverRunner / hỏi support) →
biết chính xác detector; (2) nếu integrity: kiểm daomai có can thiệp AppSealing đọc file/maps chính nó không
(giống VCB find-block); (3) nếu HWCAP/hardware: cân nhắc đổi spoof-target ARMv8.0. **Frida = ngõ cụt (anti-hook).**

## 7. CƠ CHẾ STUB-LOADER CỦA VCB (từ decompile Ghidra `decomp_vcb.c`, 29 hàm)

`libdexprotector.so` = stub tự-giải-mã. Luồng:

1. **`_INIT_0`** (init_array @0x380, chạy khi `dlopen`): `CallSupervisor(0)` (SVC) → parse program headers
   của CHÍNH nó → tìm **PT_LOAD thứ 4** (payload mã hoá 428KB @0xf638) → gọi `FUN_0010243c(vaddr,size)`
   → lưu con trỏ trả về vào `DAT_0010b238`, set error-code `DAT_0010b230` (0x194/500/0).
2. **`JNI_OnLoad`** (@0x448): nếu `DAT_0010b230 != 0` → `return -error` (fail sạch); nếu OK →
   gọi `(*DAT_0010b238)(vm,0)` = **nhảy vào payload đã giải mã**.
3. **`FUN_0010243c` (bộ nạp):**
   - `FUN_00102228()`/`FUN_001025c0()` — **ĐÍNH CHÍNH** (Agent port cipher xác minh): KHÔNG phải sinh key,
     mà là **bộ giải chuỗi obfuscated** (anti-debug, giải ra `/proc/self/stat`) bằng chính mixer cipher.
   - `FUN_00102360()` → đọc **auxv** (`FUN_00102334` lookup **3=AT_PHDR, 5=AT_PHNUM**) → DYNAMIC lấy
     **0x15=DT_DEBUG** = **r_debug** ⇒ lấy `r_brk` (hàm `rtld_db_dlactivity` trong **LINKER**) làm relocation base + input key.
   - `FUN_00101298` parse container → `FUN_00101684`/`FUN_00100db4` = **GIẢI MÃ**: **CTR-mode + LZ4**, key 256-bit.
     Container: payload LOAD4 (@file 0x3638, 0x68d39): `[0:4]`=blockctr, `[4:+0x24]`=header mã hoá
     (SEGCNT@+0x20 ∈[1..4]), rồi 1-4 segment {subheader 0x18B: declen/flags/checksum(ror16)/complen} → CTR → LZ4.
   - ELF nhúng: **0x19=DT_INIT_ARRAY, 0x1a=DT_FINI_ARRAY, 0x1b/0x1c=sizes**. Chạy INIT_ARRAY;
     **entry = FINI_ARRAY cuối** → `DAT_0010b238`.
4. **`FUN_00100490`=memmove, `FUN_00100644`=memset** (copy riêng, không gọi libc — chống hook).
5. **KEY 256-bit do `FUN_00100920`@0x920 sinh — KHÔNG tái lập offline được:** đọc `r_debug->r_brk`
   (lệnh arm64 trong LINKER) XOR vào IV const 32B (@file 0x27c0); thân hàm là **VM bytecode + self-modifying**,
   đọc bytecode tại vaddr **0x7ce2 = vùng KHÔNG PT_LOAD** ⇒ opaque với static. (Agent brute 65536 lệnh + >80 giả thuyết đều trượt.)

**Root-cause SIGSEGV 0x0 (xác nhận):** key buộc vào **bytes LINKER** (lệnh trong `rtld_db_dlactivity`).
Payload gốc mã hoá với key suy từ linker **stock**. ROM này **đã sửa bionic/linker** → lệnh khác → key sai →
`FUN_00100db4` decrypt **rác** → INIT_ARRAY rác → nhảy ~0 → **SIGSEGV 0x0**. ⚠ `persist.daomai.exclude`
(tắt hook runtime) KHÔNG cứu vì key đọc **bytes linker trên đĩa đã sửa**, không phụ thuộc gate runtime.

**Decryptor offline ĐÃ XONG** (`E:\REA_APP\workspace\com.VCB\decrypt_port\decrypt_dexprotector.py`: CTR+LZ4+parser
đúng), chỉ thiếu **32 byte key thật** → route DYNAMIC: frida dump `ctx+0x18` ngay trước `FUN_00100db4`
(base+0xdb4) → cắm key → ra ELF. Hoặc dump thẳng ELF trong memory sau JNI_OnLoad.

### 7b. GIẢI MÃ XONG — emulation Unicorn (Agent A) ✅ + CÔNG THỨC KEY + HƯỚNG FIX
Harness: `E:\REA_APP\workspace\com.VCB\decrypt_emu\emu_decrypt.py` (map .so, stub SVC mmap/mprotect/prctl,
dựng fake auxv+phdr+DYNAMIC+r_debug). Output: **`decrypted_payload_emu.elf`** (704KB, ELF64 AArch64 DYN hợp lệ).

**CÔNG THỨC KEY (chốt):** key 256-bit = **`FUN_00100920` (VM bytecode self-modifying) biến đổi sâu** từ
2 input: IV const `.data@0xa7c0[0..32]` + **4 byte lệnh tại `r_debug->r_brk`** (= `rtld_db_dlactivity` linker64,
thân rỗng `BTI c; RET` ⇒ 4 byte post-BTI = **`C0 03 5F D6`**, hằng của mọi bionic aarch64 BTI, KHÔNG cần trích
linker64 GSI). ⚠ KHÔNG phải XOR trực tiếp (IV⊕4byte cho giá trị SAI) — phải chạy qua VM. **Ground-truth key**
(khi r_brk=stock RET, hook `FUN_00100db4` đọc `ctx+0x18`):
```
CTR key   = 2f2b30c70df0afbd389e3b404768cb13cb605e3373c8ef08cd0dac3c7fdd4b3e
base IV   = 92bc783e2399ee834d9478a7162958e11292149ece372d474dd59b744a02840e  (.data@0xa7c0)
r_brk mix = c0 03 5f d6
```
`FUN_00101298` trả 1 (checksum+LZ4 khớp) khi key đúng. `FUN_00102228` thực ra giải tên `/proc/self/stat` →
field 28 (startstack) → duyệt tới **auxv** (KHÔNG phải key-gen — Ghidra sai do "unreachable block removed").

**ROOT-CAUSE (chốt):** DaoMaiRom sửa linker ⇒ 4 byte tại `rtld_db_dlactivity` khác `C0 03 5F D6` ⇒ key sai ⇒
`FUN_00100db4` decrypt **rác** ⇒ INIT_ARRAY rác ⇒ **SIGSEGV 0x0**. ⚠ exclude/gate runtime KHÔNG cứu.

**HƯỚNG FIX (cần xác nhận on-device):** đo 4 byte tại `r_debug->r_brk` trên DaoMaiRom.
- Nếu **≠ `C0 03 5F D6`** → patch linker64 cho `rtld_db_dlactivity` về stock (`ret`) ⇒ key đúng ⇒ VCB decrypt OK.
- Nếu **= `C0 03 5F D6`** (đã stock) → key đúng, crash đến từ **tầng-trong**: payload = `libdp.so` có
  **INIT_ARRAY 5 hàm** (INIT[1]@0x18230 = **unpack XOR #0x5a tầng-2**), nhúng **BoringSSL** (AES-KW/KWP, ECDSA,
  X.509 basicConstraints/authorityKeyId → **key-attestation**) + **2 DEX bootstrap**, import `AAssetManager_*`
  (đọc DEX từ assets). Lúc đó check firmware/attestation ở tầng-2 mới là rào — khó hơn nhiều.

Payload DYNAMIC @0x9d700 (18 entry): INIT_ARRAY@0x99660 (5), FINI_ARRAY@0x9d668 (1), SYMTAB/STRTAB/GNU_HASH/JMPREL.
ELF header bị **zero-out chống dump** (Agent A tái dựng lại từ layout vaddr==offset).

### 7c. XÁC NHẬN ON-DEVICE (Agent C frida, DaoMaiRom ce05171543727a3603) ✅
Dump trên máy thật, **chốt nguyên nhân bằng số**:
- **Key runtime** (`ctx+0x18` khi vào `FUN_00100db4`, dump 2 lần giống nhau): `f4153c78cf622f757499ce7a1c0a6b00bd7cfc4a3ae823ef655b3814ed3e3669`
  ≠ ground-truth stock `2f2b30c7...7fdd4b3e` ⇒ **KEY LỆCH**.
- **4 byte `rtld_db_dlactivity`** (r_debug->r_brk) trên DaoMaiRom = **`a7 28 b7 17` (lệnh B/branch)** ≠ stock `c0 03 5f d6` (RET).
  Byte[1..2] đổi theo ASLR mỗi process ⇒ **inline-hook tới trampoline** (branch ghi đè lệnh đầu). 16 byte: `a7 28 b7 17 | 40 0a 00 f0 | 00 20 14 91 | c0 03 5f d6` (3 lệnh sau = ADRP/ADD/RET gốc còn nguyên).
- Dump ELF từ RAM máy này **bất khả thi về bản chất**: ROM giải mã SAI → vùng anon chỉ có rác (không có magic ELF).
  Payload thật chỉ lấy được qua decryptor offline + ground-truth key (Agent A).

**Cách dump key chắc ăn (tư liệu):** self-dlopen `libdexprotector.so` đổi tên trong host sh chạy root, **gọi tay**
`FUN_0010243c(base+0xf638, 0x68d39)` sau khi hook `FUN_00100db4/920/2360` → key host == key app (cùng linker) →
không cần đua với app crash. (`Module.load` đặt tên module theo FILE nên `findModuleByName('libdexprotector.so')`=null.)
Files: `E:\REA_APP\workspace\com.VCB\decrypt_frida\{host_key.js, vcb_key_runtime.txt, README.md}`.

**FIX (chốt, cần nguồn hook):** `rtld_db_dlactivity` bị inline-hook runtime (KHÔNG ở source tracked — `bionic/linker`
vắng; nghi **module-hiding `dm_hiden`** hoặc injector zygisk ẩn module khỏi link_map). Để VCB hết SIGSEGV:
giữ **4 byte đầu `rtld_db_dlactivity` = `c0 03 5f d6`** (dùng trampoline không đổi lệnh đầu / loại hàm này khỏi
danh sách hook / gate theo `persist.daomai.exclude` cho VCB). ⚠ Sau fix tầng-1, còn **tầng-2**: libdp.so chạy
5 INIT_ARRAY (INIT[1] unpack XOR 0x5a) + BoringSSL **key-attestation** check firmware → có thể vẫn chặn spoof.

**App mô phỏng + chẩn đoán:** `E:\REA_APP\workspace\dexprotector_sim\` (build OK, aarch64) — chạy on-device đọc
4 byte `rtld_db_dlactivity` thật → báo lệch key + hướng fix.

**App mô phỏng cơ chế:** `E:\REA_APP\workspace\dexprotector_sim\` — demo native arm64 tái hiện: auxv→DT_DEBUG→
link_map enumerate, seed-key expand, decrypt payload, dispatch INIT_ARRAY→FINI_ARRAY entry (xem README của nó).

### 7d. ĐÍNH CHÍNH 2026-11-26 — GIẢ THUYẾT LINKER-HOOK (§7b/§7c) BỊ BÁC ❌→✅
**Đo lại SẠCH (không frida) bác bỏ root-cause linker:**
- Helper C `read_rtld` (scratchpad\read_rtld.c) đọc 4 byte `__dl_rtld_db_dlactivity` (vaddr **0x4d064**) qua
  `/proc/<pid>/mem` trên **42/42 process app đang chạy** (gồm bank khác OK: mbmobile, momotransfer, shopee) →
  **tất cả = `c0035fd6` STOCK RET**. On-disk `linker64` (pull từ máy) cũng = RET stock.
- ⇒ Số `a7 28 b7 17` ở §7c là **ARTIFACT CỦA FRIDA-GUM**: frida tự inline-hook `rtld_db_dlactivity` (r_brk) để
  nhận sự kiện module load/unload. Route frida đo trong môi trường đã bị chính frida sửa → key `f4153c78` là
  key-dưới-frida, KHÔNG phải key production.
- **KẾT LUẬN:** linker trên DaoMaiRom **STOCK**. DexProtector suy đúng key (`2f2b30c7`, khớp Agent A offline) →
  **tầng-1 giải mã ĐÚNG trên ROM ta**. **KHÔNG patch linker** (vô ích, nó đã stock sẵn cả disk lẫn RAM).

**CRASH THẬT = TẦNG-2 (tombstone_07, launch com.VCB uid 10132, v1.0.42 — tombstone KHÔNG còn hỏng):**
- signal 11 SIGSEGV, `fault addr 0x0`, null-pointer-deref, **main thread**. Backtrace 1 frame:
  `#00 pc 0x47fc4 [anon:16f9]` — vùng **anon r-x 608KB** (0x715c95c000–0x715c9f3fff) = libdp.so đã giải chạy
  trong RAM. ⇒ code DexProtector tầng-2 ĐANG CHẠY (tầng-1 xong) rồi mới chết.
- Disassemble `decrypted_payload_emu.elf` tại **0x47fc0** (khớp byte tombstone):
  `adr x9,#0xdf50` (bảng tolower) ; `ldrb w10,[x0]` ← **FAULT x0=NULL** ; `ldrb w8,[x1]` ; `ldrb w11,[x9,x10]`
  ; `subs/b.ne/cbnz` = **`strcasecmp(x0, x1)` qua bảng**. Register: **x1 → chuỗi `"google"`** (dựng trên stack),
  x0 = NULL.
- ⇒ DexProtector chạy **check GSI/emulator: `strcasecmp(<brand/mfr value>, "google")`** nhưng value = **NULL** → deref 0.
- daomai CÓ fake `.brand`→`samsung` qua hook `__system_property_get` cho app (uid≥10000, activated); RAW
  (uid<10000) brand=`Android` mfr=`unknown`. x0=NULL ⇒ DexProtector đọc prop bằng **đường NÉ HOOK** (tự mmap
  `/dev/__properties__` / `__system_property_find`) và nhận **NULL** cho 1 prop vắng mặt, rồi strcasecmp(NULL,…).

**NEXT (chưa xong):** xref caller của `0x47fc0` trong `decrypted_payload_emu.elf` → xác định **prop nào trả NULL**
và danh sách prop DexProtector enumerate cho GSI-detection. Fix dự kiến: bảo đảm prop đó có giá trị non-empty
NHẤT QUÁN khi app đọc trực tiếp prop_area (không chỉ qua `__system_property_get`) — hoặc làm value nhất quán
với profile Samsung (tránh leak `Android`/`google`/`unknown`). Đây là **bài toán khác hẳn** so với patch linker.

**Công cụ tái dùng:** scratchpad\read_rtld.c (đọc byte vaddr của process bất kỳ qua /proc/pid/mem, 64-bit;
mksh Android làm số học 32-bit nên KHÔNG dùng shell arithmetic cho địa chỉ >4GB — phải pread64 trong C).
### 7e. ROOT CAUSE CHỐT 2026-11-26 — find() bị daomai chặn file prop-area (probe xác nhận) ✅✅
**Probe app-context (com.rea.envprobe, E:\REA_APP\workspace\probe_env) tái hiện đúng hàm check DexProtector:**
- Mục 28 jni/probe.c: dlopen("libc.so")+dlsym("__system_property_find")→find(prop). Kết quả in logcat:
  `[dpx] ro.product.brand find=0x0(lnk=0x0) get='samsung'` — **find=NULL cho MỌI prop**, get=fake OK.
- Mục 29 (smoking-gun): `[gun] open(/dev/__properties__/u:object_r:build_prop:s0)=ENOENT` cho app,
  nhưng **shell (uid<10000) mở OK** → chỉ app bị chặn. `properties_serial`/`property_info` không bị chặn.

**BUG chính xác:** `bionic/libc/daomai/fake_open_stat_access.cpp` → `is_blocked_path()` dòng 422–433:
`if (strstr(path,"u:object_r:build_prop:s0")) return true;` (+ default_prop/fingerprint_prop/bootloader_prop/
build_vendor_prop/...). Ý định chặn app đọc **chuỗi context SELinux**, nhưng `strstr` khớp LUÔN **file prop-area
thật** `/dev/__properties__/u:object_r:build_prop:s0`. Khi bionic `SystemProperties::Find("ro.product.brand")`
mở file area context build_prop → `open()` hook (`open.cpp:88` → `dm_should_block_path` → `is_blocked_path`)
chặn ENOENT → `contexts_->GetPropAreaForName()`=NULL → **Find trả NULL cho mọi prop trong các context đó**.
`__system_property_get` thoát vì daomai trả fake TRƯỚC khi gọi Find (`system_property_api.cpp:352`). ⇒ app
thường (SystemProperties.get Java → get) chạy OK; app dùng `find` (DexProtector/AppSealing anti-tamper) → NULL → crash.

**Chuỗi DexProtector (libdp.so decrypted @0x81d5c→0x47fc4):** find("ro.product.brand")→NULL →
`strcasecmp(NULL,"google")` (check GSI/emulator) → `ldrb [x0=NULL]` → SIGSEGV 0x0.

**FIX (rebuild+reflash, 2 phần):**
1. `is_blocked_path`: nếu `dm_starts_with(path,"/dev/__properties__/")` thì **KHÔNG áp các strstr context
   (422–433)**, chỉ giữ selective block (450–458, firstboot/aac_drc/...). → `__system_property_find` hoạt động lại.
2. Ghi giá trị Samsung vào **prop-area THẬT** (resetprop lúc boot qua daomai init, hoặc build.prop) cho các prop
   identity — vì `find` bypass hook get nên đọc RAW; nếu không fix thì hết crash NULL nhưng find đọc "Android"/
   "unknown"/gsi → DexProtector thấy GSI (có thể reject thay vì crash). Test tay `daomais ro.product.brand samsung`.

⚠ Còn RASP tầng khác: loại VCB khỏi daomai (persist.daomai.exclude) → crash DỜI từ 0x47fc4 sang **0x37154 =
strlen(x0=NULL)** (prop/env khác NULL khi hết spoof). Layered protection → fix tầng find là tầng đầu + mở 1 class
app lớn (mọi app dùng __system_property_find). Helper đọc byte vaddr: scratchpad\read_rtld.c.

---

## 8. ASTELLIA2 D10001 — đào tiếp 2026-12-28 (sau khi đổi tên folder workspace → `comx`)

> Tiếp nối §6b/§6b.1/§6b.2. Kết luận cũ (spoof.md §8.9/§8.11, 28/11): verdict thu thập ở tầng Java,
> không fix được bằng spoof ROM. Phiên này đào thêm theo 2 hướng mới, cả 2 đều ra kết quả cụ thể
> nhưng không đảo được kết luận cũ.

### 8a. Memfd injection `dm_proc` lộ trong `/proc/self/maps` — fix nhưng KHÔNG cứu được D10001
`dm_create_memfd_from_buf()` (`bionic/libc/daomai/fake_open_stat_access.cpp`) tạo memfd tên
`"dm_proc"` để redirect `/proc/{maps,cpuinfo,...}` — comment sẵn trong code từ 27/11 đã ghi rõ đây
là tell xác nhận cho D10001/D60005 (maps-scanner @0x68294c đọc maps 41x/verdict). Fix cũ
(`dm_proc_memfd_readlink`/`dm_proc_memfd_fake_stat`) chỉ che đường `readlinkat`/`fstat`, KHÔNG che
dòng text thật trong `/proc/self/maps` khi app đọc thẳng bằng open+read (đa số scanner dùng đường
này). Đo lại bằng frida fast-attach đọc `/proc/self/maps` của CHÍNH process game đang chạy (không
phải probe mô phỏng) → xác nhận `/memfd:dm_proc (deleted)` lộ thật.

**Fix (v1.0.94, đã build+flash+test):** đổi tên memfd lúc tạo từ `"dm_proc"` → `"jit-cache"` (trùng
tên memfd JIT thật của ART, vốn đã có sẵn nhiều dòng trong mọi process) để hoà lẫn thay vì có tên
riêng nhận dạng được.

**Kết quả test S8:** build/flash OK, nhưng game **vẫn chết đúng `D10001[1000106]` sau ~27s** — y hệt
thời gian/mã lỗi như trước fix. ⇒ tell `dm_proc` KHÔNG phải nguyên nhân duy nhất/thật của D10001 cho
game này. Vẫn giữ fix vì là hardening hợp lệ chung cho mọi app, không có side effect.

### 8b. Đính chính: SDK AppSealing CÓ tồn tại tĩnh trong DEX (không phải mã hoá runtime)
Kết luận cũ (§8.9 spoof.md) nói "class Java của AppSealing không tồn tại tĩnh, phải là DEX mã hoá
runtime" — SAI. Grep tìm chuỗi `AppSealing`/`AppSecurity`/`doverunner` trong `jadx_out` ra 0 kết quả
vì **ProGuard/R8 đã đổi tên package/class thành chữ ngắn** (`ec.m`, `ec.r`...), không phải vì DEX bị
mã hoá. Decompile tĩnh bằng jadx ra bình thường, đọc được 100%:
- `ec.m` (package `ec` = AppSealing): subclass `Application`, `System.loadLibrary("mediapage")` trong
  static initializer, bridge sang native qua `ec.r` (lớp JNI thuần, ~25 `native` method:
  `w()`, `x()`, `y()` trả bool/String — nghi là verdict/report; không có logic thật trong Java).
- ⇒ **Logic thật 100% nằm trong `libmediapage.so`** (native, CFF-obfuscate — đúng như §4.7 đã ghi từ
  trước). Dump DEX runtime (hướng dự định ban đầu) là KHÔNG CẦN THIẾT — DEX tĩnh đã đủ, và nó chỉ là
  JNI shim rỗng.

### 8c. Call chain verdict đo lại bằng frida (CHỈ quan sát, không hook/neuter) — khớp §4.4 cũ
Backtrace ACCURATE (không FUZZY) lúc `check` (`0x5e0da4`) fire, x0=1:
```
0x5d950c → 0x5e40d4 → 0x66a5d8 → 0x47ff68 → 0x4b57d0 → 0x5e0da4 (check,x0=1) → 0x477310 (err)
```
`check` KHÔNG BAO GIỜ `onLeave` (gọi thẳng vào `err` cùng thanh ghi `x1=x2=<ptr>`, `x3=<ptr2>`) → xác
nhận lại phát hiện cũ "err_477310 là hàm TÍCH HỢP trong luồng, không phải kill/report thuần". Đọc
memory tại con trỏ `x1`/`x3` lúc vào `check`: 60 byte đầu =0, rồi 2 word nhỏ (`0x10`, `0x1a`), tiếp
theo 1 mảng ~13 word nhỏ dạng offset (`0x2580,0x25b8,0x2568,...`) — có vẻ là bảng kết quả nhiều
check con, nhưng không đọc được ngữ nghĩa nếu không decompile.

### 8d. Ghidra headless OOM 2 lần — nguyên nhân thật: full auto-analysis, không phải thiếu heap
Chạy `analyzeHeadless` decompile 8 hàm trong chain trên (script `DecompTargets.py`, có sẵn từ phiên
trước) → **OOM liên tục ở `ConstantPropagationAnalyzer`** dù đã `GHIDRA_HEADLESS_MAXMEM=24G`, chạy
~2.5 tiếng rồi chết, không tới được postScript. Nguyên nhân: lib 9.98MB với CFF nặng khiến bước
**auto-analysis mặc định quét TOÀN BỘ hàm** (kể cả hàm không liên quan) bị nổ heap vì CFF tạo ra số
lượng basic-block/indirect-branch khổng lồ cho `ConstantPropagationAnalyzer`.

**Fix:** chạy với cờ `-noanalysis` (bỏ hẳn bước quét toàn cục) + trong script tự
`DisassembleCommand`+`CreateFunctionCmd` tại từng địa chỉ mục tiêu rồi mới `decompileFunction` — chỉ
tốn tài nguyên cho đúng 8 hàm cần, không đụng tới phần còn lại của binary. Chạy xong trong vài giây.

**Bug thứ 2 phát hiện (quan trọng hơn):** `analyzeHeadless` của Ghidra 12.1.2 coi file `.py` là
**PyGhidra** (CPython qua jpype) theo mặc định, KHÔNG phải Jython cũ — máy này chưa cài PyGhidra nên
mọi lần chạy `-postScript DecompTargets.py` trước đó (kể cả lần full-analysis 2.5 tiếng) đều báo lỗi
`Ghidra was not started with PyGhidra. Python is not available` và **script không bao giờ chạy**,
dù log có vẻ "đang làm việc" (đó là log của auto-analysis, không phải script). ⇒ Viết lại bằng
**Java** (`DecompTargetsFast.java`, subclass `GhidraScript`, API y hệt bản Jython, chỉ khác cú pháp)
để né hẳn PyGhidra. Script mẫu: `E:\REA_APP\workspace\comx\native\ghidra_scripts\DecompTargetsFast.java`.

### 8e. KẾT LUẬN CUỐI (sau khi đọc được code decompile thật) — CFF jump-table là bức tường thật
Decompile ra `FUN_005e105c` (chứa cả `0x5e0da4` lẫn `0x5e105c` — Ghidra gộp thành 1 hàm khi không có
auto-analysis xác định ranh giới đúng, nên biên hàm KHÔNG đáng tin 100%). Nội dung đọc được:
- Toàn bộ thân hàm là chuỗi khối **"decrypt-once"**: cờ toàn cục `bRam...&1` gác 1 lần duy nhất
  (qua wrapper kiểu `pthread_once`, `func_0x0096fa70(0,1,addr)`), giải mã bằng XOR hằng số
  (`^0x7d`, `^0xa7`, `^0x9b`, `^0x37`, `^0xd9`, `^0x79`...) cho bảng dữ liệu/chuỗi tĩnh — cách
  AppSealing giấu chuỗi report/telemetry (khớp §clue 2: string mã hoá).
- Đoạn cuối hàm (so `*(long*)(unaff_x24+0x28) != *(long*)(unaff_x29-0x28)` rồi nhảy tới
  `0x5e11f8`) là **stack-canary epilogue chuẩn của compiler** (TLS `tpidr_el0`), KHÔNG phải verdict
  logic — dễ nhầm nếu không biết pattern này.
- **Điểm dispatch thật của CFF** (`chain_7150cc @0x7150cc`, `chain_590670 @0x590670`): lời gọi gián
  tiếp qua bảng nhảy TÍNH TOÁN LÚC CHẠY, vd `(**(code**)(x9+0x550+zr*8))()` — Ghidra tự báo
  `"Could not recover jumptable at ... Too many branches"`. Đây chính là **control-flow flattening**:
  địa chỉ đích thật chỉ xác định được lúc runtime (giá trị `x9`/điều kiện nhánh từ state máy ảo CFF),
  static decompiler không tự giải được.
- Vài địa chỉ khác (`4b57d0`, `47ff68`, `477310`, `494c88`) ra `halt_baddata` vì disassemble "mù"
  (không qua auto-analysis) rơi giữa instruction — không phải code thật ở offset đó, cần
  auto-analysis đầy đủ (và né được OOM) mới đọc đúng, nằm ngoài phạm vi phiên này.

**CHỐT:** đã sửa được 2 bug công cụ thật (OOM do full-analysis, PyGhidra vs Jython) và đọc được code
decompile thật lần đầu tiên cho case này — nhưng điều kiện PASS/FAIL thật sự nằm sau bảng dispatch
CFF tính toán lúc chạy mà Ghidra không tự giải được. Muốn đi tiếp phải viết thêm công cụ deobfuscate
CFF chuyên biệt (mô phỏng/giải từng bảng dispatch — xem §4 bảng công nghệ, hướng Triton/angr) — khối
lượng công việc lớn, ngoài phạm vi 1 phiên. **Giữ nguyên kết luận §8.9 spoof.md:** game
`com.lepor.astellia2` không mở được bằng ROM/daomai trong phạm vi hợp lý; cần RE chuyên sâu CFF nếu
muốn theo đuổi tiếp.

---

## 9. ASTELLIA2 D10001 — đào tiếp 2026-12-30 (verdict LOCAL + rà tell thật)

> Tiếp nối §8. Phiên này KHÔNG đảo kết luận cũ (chưa mở được game) nhưng thu được nhiều dữ kiện mới,
> cụ thể hơn hẳn: xác định verdict là LOCAL, giải được định dạng report, loại 1 tell thật (/data/adb),
> và khoanh vùng cơ chế dò còn lại.

### 9a. Verdict là LOCAL (không phải server-side) — test tắt mạng
Tắt mạng HOÀN TOÀN (`cmd connectivity airplane-mode enable`, `Active default network: none`) rồi chạy
game → **vẫn chết đúng `D10001[1000106]` sau ~26s**, ghi report ra
`/data/user/0/com.lepor.astellia2/.appsecurity_reports/com_lepor_astellia2/hacking/<ts>.dat` +
`last_report_time.txt`. ⇒ okhttp nạp ngay trước verdict chỉ để **queue report gửi sau**, không phải
server quyết định. Verdict tính 100% on-device ⇒ về nguyên tắc CÓ THỂ fix nếu tìm ra signal.

### 9b. Giải được định dạng report AppSecurity (XOR 4-byte)
Dòng `W AppSecurity: 5160796E7171...` (hex) giải bằng **XOR key lặp `03 05 09 01`** (dò bằng xortool →
keylen bội số 4, rồi suy key từ crib "Report: hacking,"):
```
Report: hacking, ReportId: <uuid>, MessageId: <uuid>
```
⇒ chỉ là nhãn verdict chung ("hacking") + 2 UUID đối chiếu server, **KHÔNG nêu artifact cụ thể**. Mỗi
lần chạy UUID khác nhau. (Tool: `F:\...\scratchpad` PowerShell columnar-XOR; xortool ở `E:\REA_APP\tools\python\Scripts\xortool.exe`.)

### 9c. /data/adb (TrickyStore loader bridge) = tell THẬT nhưng KHÔNG phải trigger D10001
- `device/daomai/TEESimulator/daomai_km.rc` tạo `/data/adb/modules/tricky_store/` + symlink
  `libcertgen.so` CHỈ để làm cầu nạp .so (loader `NativeCertGen` trong `classes.dex` hardcode nạp từ
  `/data/adb/modules/tricky_store/libcertgen.so`). **Keybox thật ở `/data/system/daomai_km/`**, không
  liên quan /data/adb. `libcertgen.so` = native lib TrickyStore (TEESimulator, `keyboxPrivateKey`).
- Chỉ cần `/data/adb` tồn tại (mode 700) → app **raw-syscall** `faccessat(/data/adb/*)` nhận **EACCES**
  = dấu hiệu "có Magisk/KSU". Máy chưa root KHÔNG có /data/adb. Chặn bằng libc hook còn hại hơn (tạo
  canary libc≠raw).
- **Pre-test:** `rm -rf /data/adb` (runtime) → envprobe xác nhận mọi rawscan /data/adb/* + canary
  `libc≠raw` biến mất (EACCES→ENOENT). **NHƯNG game vẫn chết D10001** ⇒ /data/adb không phải trigger.
- **FIX đã vá sẵn vào source (chưa build v1.0.97):** đổi loader path trong `classes.dex`
  `/data/adb/modules/tricky_store/libcertgen.so` → `/data/system/daomai_km/certgen/libcertgen.so`
  (cùng 44 byte, vá tại chỗ + ký lại dex: Adler32@[8..12] + SHA1@[12..32]), và `daomai_km.rc` tạo
  symlink dưới `/data/system/daomai_km/certgen/` thay vì /data/adb. Backup gốc: `classes.dex.daomai-orig`.
  → /data/adb không còn được tạo ⇒ hết tell này. Hardening hợp lệ, giữ.

### 9d. AppSealing (libmediapage.so) bypass lớp ẩn-file libc của daomai
- `libmediapage.so` 9.98MB, `AppSecurity BUILD VERSION 3.3.0.0`. Hook native (frida 17, Interceptor
  trên openat/access/stat/`syscall`, lọc caller ∈ libmediapage) attach ở +3..4s → **0 call libc** từ
  range của nó. Disasm: chỉ ~2–3 `svc #0` inline (+0x6c1218, +0x73080c) + 28 `bl` tới wrapper libc.
  ⇒ scan dò-root chạy **lúc init (~0.3s, trước attach)** hoặc qua svc inline ⇒ **hook ẩn-file libc của
  daomai phần lớn KHÔNG giấu được khỏi scan native này** (nó thấy FS/memory thật).
- Backtrace lúc log verdict (hook `__android_log_print` tag=`AppSecurity`) xác nhận hàm verdict ≈
  **`libmediapage+0x5e1040`** (= `FUN_005e105c` §8e) và chain report `+0x5e0da4 ← +0x628524 ← +0x64fa70
  ← +0x59b980`. Tự kill bằng `kill(pid, 9)` (SIGKILL).

### 9e. libc.so lộ plaintext keyword root — chính string literal của code chống-root daomai (NGHI, chưa chốt)
- `strings /system/lib64/libc.so` có plaintext: `magisk`, `Magisk`, `MAGISK`, `/data/adb/magisk`,
  `/data/adb/ksud`, `/ksu`, `kernelsu`, `KernelSU`, `/lsposed`, `ro.magisk.hide`,
  `init.svc.magisk_daemon`, `init.svc.magisk_service`... Nguồn = chính code daomai:
  - `fake_open_stat_access.cpp` is_blocked_path (dòng 432, 530–542) + `kCmdlineRemovePatterns` (737)
  - `fake_properties.cpp` 631–633 (props magisk bị hide)
  - `fake_uname.cpp` 14–18 (list token scrub uname)
- Hook report builder `+0x59b980` dump memory thấy record `{16-byte hash, count=1, "magisk\0"}` ⇒
  protector CÓ xử lý keyword "magisk". **Chưa phân biệt được "magisk" là NEEDLE (thứ nó tìm) hay MATCH
  (thứ nó thấy)**: nếu nó scan content toàn bộ memory thì libmediapage.so của CHÍNH nó cũng chứa
  "magisk" → tự match → vô lý; nên nhiều khả năng scan vùng/đường dẫn cụ thể. ⇒ GIẢ THUYẾT: daomai
  không nên để plaintext các keyword này trong libc.so (hygiene), nhưng CHƯA xác nhận đây là trigger.
  Muốn chốt: catch init-scan (attach lúc spawn qua `wrap.<pkg>`/frida-gadget) để thấy chính xác nó đọc
  vùng nào và match gì.

### 9f. Tell phần cứng phụ: codec Exynos
Log media khi game chạy: `OMXNodeInstance: ...Exynos.AVC.Encoder` ⇒ MediaCodec lộ SoC **Exynos**
(S8 thật = Exynos 8895), mâu thuẫn profile fake A245N/MediaTek mt6789. App enum `MediaCodecList` sẽ
thấy `OMX.Exynos.*` thay vì `OMX.MTK.*`. Chưa rõ có phải trigger D10001 không (D10001 nhãn "hacking"),
nhưng là tell danh tính phần cứng cần xử lý riêng.

### 9g. Hướng đào tiếp (đều là native RE sâu, ngoài 1 phiên)
1. **Attach lúc spawn** (`wrap.com.lepor.astellia2` / frida-gadget) để hook TRƯỚC init-scan → thấy
   chính xác scan đọc gì (file/maps/memory region) và match gì. Đây là bước quyết định còn thiếu.
2. Hook 2 site `svc #0` inline (+0x6c1218, +0x73080c) đọc x8+args → syscall protector gọi trực tiếp.
3. Nếu xác nhận memory-scan: obfuscate/encode các literal keyword root trong daomai libc (build runtime
   XOR thay vì static string) + scrub chúng khỏi maps content.
4. CFF deobfuscate `FUN_005e105c`/`chain_7150cc`/`chain_590670` (Triton/angr) — §8e đã chốt là tường thật.

### 9h. SPAWN/FAST-ATTACH + STEALTH — bắt được detector thật (30/12, chiều)
Công cụ: `daomaij` = **frida-inject** (có `-f` spawn auto-resume, `-s`, `-R v8`, `-e`). Chạy root qua
`daomai -c 'daomaij -p <pid> -s script.js'`. Script: `F:\...\scratchpad\{spawn_scan,stealth_report}.js`.

**Timing cốt lõi — D10001 TRỄ ~25s, KHÔNG phải init-scan:** launch sạch (monkey, KHÔNG frida) →
game vào tới `Unity ApplicationInfo Version 0.0.97` + `Displayed AstelUnityPlayerActivity`, chạy ngon
~25s, RỒI MỚI `E AppSecurity: [Report] Kill Process ...[D10001] [1000106]`. Trước đây tưởng frida gây
ra là SAI — frida chỉ làm **chết SỚM** (~3-5s) vì TracerPid≠0. Verdict thật là **scan trễ ~25s**.

**Verdict LOCAL (chốt lại, nghiêm):** tắt hẳn mạng (`svc wifi/data disable`, verify OFFLINE), KHÔNG
frida → D10001 VẪN nổ sau ~25s. ⇒ quyết tại máy, không phải server.

**Init-scan (frida spawn, bắt trọn ~0-7s):** detector `libmediapage.so+0x77fxxx` quét **hàng trăm path
su/magisk** (`/system/bin/su`, `/sbin/magisk`, `/data/adb/magisk*`, `proca_magisk`, supersu, suhide…)
qua `access/stat/lstat/open/fopen` → **TẤT CẢ ENOENT, sạch 100%**. Đọc `/proc/self/mounts`,
`/proc/self/maps`. Đọc prop `service.adb.tcp.port` (chính libmediapage+0x7166bc).

**Đã LOẠI TRỪ (test sạch, không frida):**
- `service.adb.tcp.port=5555` → xoá rỗng, relaunch → **VẪN D10001**. Không phải trigger.
- `/data/adb` → (phiên trước đã rm) không phải trigger.
- **Device-identity KHÔNG phải nguyên nhân D10001:** set `persist.daomai.fake.deny_pkgs=com.lepor.astellia2`
  (tắt Java Build-fake) → lỗi **ĐỔI sang D13002 [1300201]** (mismatch: Java thấy SM-G950N thật, native
  vẫn A245N). Tức D10001 "hacking" ≠ device mismatch; D13002 mới là mismatch. Revert ngay.
- `/proc/self/mounts` nội dung **sạch**: SYSTEM=ext4 **ro**, VENDOR=erofs ro, không overlay/bind/magisk
  mount. Tamper của daomai baked vào image, không lộ qua mounts.

**Hành vi detector (fast-attach + STEALTH, sống tới verdict):** kỹ thuật stealth = hook `read/fgets/fread`
trên fd các file `/proc/*/status|maps|task|comm`, **scrub cù-độ-dài** `TracerPid:\t<n>`→`0` và tên thread
`frida/gum/gmain/...` → giữ offset, app sống qua cửa frida-detection tới verdict thật. Khi đó:
- `libmediapage` **fopen `/proc/self/maps` ĐỊNH KỲ mỗi ~4-6s** (22s,28s,32s,36s,42s…) từ nhiều site
  (+0x6dc3f8,+0x4f5700,+0x7134cc) → **quét memory map lặp** = vòng kiểm chính.
- Re-scan su/magisk định kỳ (41s) — vẫn sạch.
- access `/dev/__properties__/u:object_r:verity_status_prop:s0` (libmediapage+0x58c044) → ENOENT.
- ~48.5s: `W AppSecurity:` (hex report) rồi process terminated. **Self-kill KHÔNG qua kill()/tgkill()
  libc** (hook không bắt) → dùng cơ chế khác (_exit/raise/syscall trực tiếp).
- **Không probe nào của libmediapage trả positive bất ngờ** (su/verity đều ENOENT; maps/mounts đọc OK).
  ⇒ verdict suy từ **PHÂN TÍCH NỘI DUNG** maps (hoặc maps+mounts), không phải tồn-tại-file boolean.

**Giải mã report (XOR key `03 05 09 01`):** `Report: launch,...` (telemetry lúc mở) vs
`Report: hacking,...` (verdict). Nhãn chung, không nêu artifact.

**Phát hiện phụ — DaoMai tự lộ trên shared storage (bad practice, fix được):** code Java daomai inject
trong game (`libopenjdk java.io.File.stat`) đọc **`/sdcard/daomai/package.txt` (TỒN TẠI, ret 0)** +
`/data/media/0/daomai/appinfo/apps.json` **hàng trăm lần/giây**. `/sdcard/daomai/` chứa `config.json`,
`device.prop` (128KB), `package.txt`, `sensors.json`, `contacts.txt`, `appinfo/` (root:everybody rw).
Đây là **signature DaoMai world-readable** (app có quyền storage `new File("/sdcard/daomai/...").exists()`
= phát hiện DaoMai) + daomai code chạy I/O trong process app. Trong log, chính daomai đọc (không phải
game), nhưng thư mục tồn tại là tell. **Nên chuyển config về path riêng (app-private/hidden), bỏ
/sdcard.** Và flood stat hàng trăm lần/giây là lỗi hiệu năng cần sửa.

**BỨC TƯỜNG:** trigger D10001 nằm trong **logic phân tích nội dung `/proc/self/maps` của libmediapage**
(vòng định kỳ). frida có **observer-effect** (hook libc perturb/throttle; stealth có lúc che được, có lúc
không) → không đọc chính xác được bằng frida. Bước kế: **RE TĨNH libmediapage.so** (Ghidra 24G) — hàm
đọc maps định kỳ (+0x6dc3f8/+0x4f5700) phân tích gì: tên module lạ? trang RWX bất thường? lib map từ path
lạ? checksum vùng .text libc (daomai sửa libc.so)? — HOẶC viết **EnvProbe** tái hiện vòng đọc-maps đó chạy
uid app, KHÔNG frida (né observer-effect), để xem pattern nào bị flag.

**CHỐT phiên 30/12:** D10001 = verdict LOCAL, **trễ ~25s**, từ **vòng quét `/proc/self/maps` định kỳ**
của libmediapage. Đã loại: /data/adb, adb.tcp.port, device-identity (→D13002), mounts-content, su/magisk
files (sạch). Còn lại = **phân tích nội dung maps** — cần RE tĩnh libmediapage hoặc EnvProbe không-frida.
Phụ: DaoMai lộ `/sdcard/daomai/*` world-readable + flood stat (nên fix). /data/adb fix vẫn chờ build
v1.0.97. Thiết bị: đã dọn frida, game stop, v1.0.96; `service.adb.tcp.port` để trống (non-persist, reboot
tự phục hồi, USB không ảnh hưởng).