"""Run one native program or collect test line coverage. Python 3.10+."""
import ctypes
import json
import os
from pathlib import Path
import shutil
import subprocess as sp
import sys
import tempfile
import time
import xml.etree.ElementTree as ET


def peak_bytes(proc):
    if os.name != "nt":
        import resource

        rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
        return rss if sys.platform == "darwin" else rss * 1024

    class Counters(ctypes.Structure):
        _fields_ = [("cb", ctypes.c_uint32), ("faults", ctypes.c_uint32),
                    ("peak", ctypes.c_size_t), ("other", ctypes.c_size_t * 7)]

    mem = Counters()
    mem.cb = ctypes.sizeof(mem)
    if ctypes.windll.psapi.GetProcessMemoryInfo(
        ctypes.c_void_p(int(proc._handle)), ctypes.byref(mem), mem.cb
    ):
        return mem.peak
    return None


def measure(report, cmd):
    start = time.perf_counter()
    with sp.Popen(cmd) as child:
        status = child.wait()
        elapsed = time.perf_counter() - start
        peak = peak_bytes(child)
    report.write_text(json.dumps({"seconds": elapsed, "bytes": peak}), encoding="utf-8")
    print(f"\n{elapsed:.3f} s", f"peak {peak / 1048576:.2f} MiB" if peak else "")
    return status


def rust_tools():
    info = sp.check_output(["rustc", "-vV"], text=True).splitlines()
    host = next(line.split()[1] for line in info if line.startswith("host:"))
    sysroot = sp.check_output(["rustc", "--print", "sysroot"], text=True).strip()
    directory = Path(sysroot) / "lib" / "rustlib" / host / "bin"
    tools = [shutil.which("llvm-" + t, path=str(directory)) for t in ("profdata", "cov")]
    if not all(tools):
        raise SystemExit("Install coverage tools: rustup component add llvm-tools-preview")
    return tools


def rust_coverage(work, add, options):
    profdata, cov = rust_tools()
    env = dict(os.environ, LLVM_PROFILE_FILE=str(work / "%m-%p.profraw"))
    if "CARGO_ENCODED_RUSTFLAGS" in env:
        env["CARGO_ENCODED_RUSTFLAGS"] += "\x1f-Cinstrument-coverage"
    else:
        env["RUSTFLAGS"] = env.get("RUSTFLAGS", "") + " -C instrument-coverage"
    command = ["cargo", "test", "--workspace", "--message-format=json", *options]
    binaries = set()
    with sp.Popen(command, env=env, stdout=sp.PIPE, encoding="utf-8", errors="replace") as cargo:
        for line in cargo.stdout:
            try:
                event = json.loads(line)
            except ValueError:
                print(line, end="")
                continue
            if not isinstance(event, dict):
                continue
            if event.get("reason") == "compiler-message":
                print(event["message"].get("rendered", ""))
            if (event.get("reason") == "compiler-artifact" and event.get("executable")
                    and event["profile"]["test"]):
                binaries.add(event["executable"])
        if cargo.wait():
            raise SystemExit(cargo.returncode)
    raw = list(work.glob("*.profraw"))
    if not raw or not binaries:
        raise SystemExit("No instrumented Rust tests ran")
    profile = work / "all.profdata"
    inputs = work / "profiles.txt"
    inputs.write_text("".join(str(p) + "\n" for p in raw), encoding="utf-8")
    sp.run([profdata, "merge", "-sparse", "-f", inputs, "-o", profile], check=True)
    args = [cov, "export", "-format=lcov", "-instr-profile=" + str(profile)]
    for binary in sorted(binaries):
        args.extend(["-object", binary])
    with sp.Popen(args, stdout=sp.PIPE, encoding="utf-8", errors="replace") as export:
        name = None
        for line in export.stdout:
            if line.startswith("SF:"):
                name = line[3:].rstrip()
            elif name and line.startswith("DA:"):
                number, count, *_ = line[3:].split(",")
                add(name, int(number), int(count))
        if export.wait():
            raise SystemExit(export.returncode)


def native_coverage(work, add, args):
    console, *cmd = args
    xml = work / "coverage.xml"
    sp.run([console, "collect", "-o", xml, "-f", "cobertura", *cmd], check=True)
    for cls in ET.parse(xml).iter("class"):
        for line in cls.iter("line"):
            add(cls.attrib["filename"], int(line.attrib["number"]), int(line.attrib["hits"]))


def coverage(lang, report, cmd):
    root = Path.cwd().resolve()
    files = {}

    def add(name, number, hits):
        if name not in files:
            path = Path(name).resolve()
            if not path.is_relative_to(root) or not path.is_file():
                files[name] = None
            elif any(part in {"build", "target", "vcpkg_installed", "_deps"}
                     for part in path.relative_to(root).parts):
                files[name] = None
            else:
                files[name] = {}
        lines = files[name]
        if lines is not None and number > 0:
            lines[number] = lines.get(number, False) or hits > 0

    with tempfile.TemporaryDirectory(dir=report.parent) as tmp:
        collect = rust_coverage if lang == "rust" else native_coverage
        collect(Path(tmp), add, cmd)
    entries = []
    for name, lines in sorted(files.items()):
        if lines:
            missed = sorted(n for n, hit in lines.items() if not hit)
            entries.append({"file": str(Path(name).resolve()), "missed": missed,
                            "total": len(lines), "covered": len(lines) - len(missed)})
    if not entries:
        raise SystemExit("No project lines measured. For MSVC use Debug with PDB and /PROFILE")
    report.write_text(json.dumps(entries), encoding="utf-8")
    for item in entries:
        print(f"{item['covered']}/{item['total']}  {item['file']}")
    return 0


if __name__ == "__main__":
    mode, output, *command = sys.argv[1:]
    try:
        if mode == "measure":
            sys.exit(measure(Path(output), command))
        sys.exit(coverage(mode, Path(output), command))
    except (OSError, sp.CalledProcessError) as error:
        sys.exit(str(error))
