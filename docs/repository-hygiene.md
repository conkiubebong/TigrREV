# Repository hygiene for reverse-engineering work

Input binaries and generated analysis are local work products. They must not
be committed or pushed to the TigrRev repository.

Keep them under the ignored directories `work/`, `analysis/`, `artifacts/`,
or `fixtures-local/`. Shared documentation may record a fixture path and
SHA-256, but the binary itself stays outside the repository. Binary extensions
such as `.so`, `.dylib`, `.a`, `.elf`, `.apk`, `.ipa`, `.core`, `.dump`, `.mem`,
`.hex`, `.i64`, and `.idb` are ignored globally by `.gitignore`.

Before committing, run:

```powershell
.\scripts\verify-repository-hygiene.ps1
git status --short
git diff --check
git ls-files --others --exclude-standard
```

Only source, tests, documentation, and intentionally reviewed project metadata
should appear in the staged change. Never use `git add -f` for a reverse-
engineering input or generated result.

The regular test gate runs the same hygiene check before compiling. This check
examines tracked paths, so local ignored files in `work/` remain available for
analysis without becoming repository content.
