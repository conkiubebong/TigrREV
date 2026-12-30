/*
 * trace_callees.js — reusable frida template: trace a list of located native
 * functions (wrappers + CFF callees) in an obfuscated .so at runtime.
 *
 * Use after TigrREV static recon has given function offsets (function-starts →
 * decompile). CFF spreads logic across tiny functions, so static chasing yields
 * state-machine plumbing; trace the located functions live to see the real
 * args (pointers → C strings), bytes read, and return values.
 *
 * Run (on device, as root — frida 17, qjs):
 *   daomai -c 'daomaij -n <proc-name-or-pkg> -s /data/local/tmp/trace_callees.js -R qjs'
 * Prefer fast-attach to a running pid (spawn -f dies in ART init); watch the
 * observer-effect (hooking can perturb/throttle an anti-tamper detector).
 *
 * EDIT: MODULE + TARGETS for the lib under study. Offsets are module-relative
 * (same numbers TigrREV uses). ARG_STR marks which integer args are pointers to
 * log as a NUL-terminated string.
 */

var MODULE = "libmediapage.so";

// name: label; off: module-relative offset (hex); args: how many x-regs to log;
// strArgs: indices (0=x0..) to also render as a C string if it looks like a ptr.
var TARGETS = [
  { name: "wrap_maps_a", off: 0x6dc150, args: 3, strArgs: [0] },
  { name: "wrap_maps_b", off: 0x713228, args: 3, strArgs: [0] },
  { name: "wrap_len",    off: 0x4f36b4, args: 2, strArgs: [0, 1] },
  { name: "len_cascade", off: 0x6fdfc4, args: 5, strArgs: [1] },
  { name: "state_remap", off: 0x486c00, args: 1, strArgs: [] },
  // flag_read (0x675718) removed: it is a hot poll-gate (~30k calls/20s, ret=1),
  // pure noise. Re-add only to study the gate itself.
];

// Also watch libc path opens to TIMESTAMP the real /proc/self/maps scan and get
// the caller (which TigrREV can then decompile). Matches any watched substring.
var PATH_WATCH = ["/proc/self/maps", "/maps", "/proc/self/task", "/status"];
var T0 = Date.now();
function armPathWatch() {
  ["fopen", "open", "openat"].forEach(function (fn) {
    var p = Module.getGlobalExportByName(fn);
    if (p === null) return;
    Interceptor.attach(p, {
      onEnter: function (a) {
        // fopen: path=a0; open: path=a0; openat: path=a1
        var pathArg = (fn === "openat") ? a[1] : a[0];
        var s = readCStr(pathArg);
        if (s === null) return;
        for (var i = 0; i < PATH_WATCH.length; i++) {
          if (s.indexOf(PATH_WATCH[i]) >= 0) {
            var mod = Process.findModuleByName(MODULE);
            var bt = Thread.backtrace(this.context, Backtracer.FUZZY)
              .slice(0, 6)
              .map(function (x) {
                var m2 = Process.findModuleByAddress(x);
                return (m2 && m2.name === MODULE)
                  ? (MODULE + "+0x" + x.sub(mod.base).toString(16))
                  : x.toString();
              });
            console.log("[OPEN +" + (Date.now() - T0) + "ms] " + fn + ' "' + s
              + '"\n    ' + bt.join("\n    "));
            break;
          }
        }
      },
    });
  });
}

function readCStr(p) {
  try {
    if (p === null || p.isNull()) return null;
    var s = p.readUtf8String(160);
    if (s === null) return null;
    // keep only if it looks like printable text (avoid garbage from non-ptrs)
    if (/[\x00-\x08\x0e-\x1f]/.test(s)) return null;
    return s;
  } catch (e) { return null; }
}

function hook(mod) {
  TARGETS.forEach(function (t) {
    var addr = mod.base.add(t.off);
    try {
      Interceptor.attach(addr, {
        onEnter: function (a) {
          this.label = t.name;
          var parts = [];
          for (var i = 0; i < t.args; i++) {
            var v = this.context["x" + i];
            var line = "x" + i + "=" + v;
            if (t.strArgs.indexOf(i) >= 0) {
              var s = readCStr(v);
              if (s !== null) line += ' "' + s + '"';
            }
            parts.push(line);
          }
          console.log("[>] " + t.name + "  " + parts.join("  "));
        },
        onLeave: function (ret) {
          console.log("[<] " + this.label + "  ret=" + ret);
        },
      });
      console.log("hooked " + t.name + " @ " + addr);
    } catch (e) {
      console.log("FAIL hook " + t.name + ": " + e);
    }
  });
}

var m = Process.findModuleByName(MODULE);
if (m === null) {
  // not mapped yet: arm on dlopen
  var dlopen = Module.getGlobalExportByName("dlopen") || Module.getGlobalExportByName("android_dlopen_ext");
  Interceptor.attach(dlopen, {
    onLeave: function () {
      var mod = Process.findModuleByName(MODULE);
      if (mod !== null && !this._done) { this._done = true; hook(mod); }
    },
  });
  console.log(MODULE + " not mapped; armed on dlopen");
} else {
  hook(m);
}

armPathWatch();  // timestamp + backtrace the real /proc/self/maps opens
