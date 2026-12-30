# RE toolkit — tài liệu reverse-engineering (tái sử dụng)

Bộ tài liệu + công cụ RE gom tại đây để lần sau dùng lại nhanh, không phải mò lại.
Bản canonical của skill deep-re phải nằm trong .claude/skills/deep-re/ của dự án
đang mở (để Skill tool nạp được); đây là bản sao tham chiếu đi kèm TigrREV (engine RE).

| File | Nội dung |
|---|---|
| re-deobfuscation.md | Clue + phương pháp + phát hiện từng phần (static chain + dynamic trace libmediapage) + Quy trình RE chuẩn TigrREV-first (§0.1) |
| deep-re-SKILL.md | Skill: TigrREV targeted decompile + bẫy Ghidra OOM + recipe frida trace callee |
| trace_callees.js | Script frida trace callee + path-watch (timestamp + backtrace) — mẫu tái dùng |
| CLAUDE-RE-section.md | Mục "Reverse engineering (RE)" trích từ CLAUDE.md global |

TigrREV là engine RE chính: out\tigrrev.exe — unction-starts → decompile 0x<addr> →
đào callee, KHÔNG auto-analysis toàn file (Ghidra OOM ở 24G với lib CFF ~10MB).