#!/usr/bin/env python3
"""Measures Token Meter at rest, window closed, every minute (ticket 09, chapter 7).

  tools/measure-rest.py start --out FILE [--hours 24] [--app PATH] [--store PATH] [--logs DIR]
  tools/measure-rest.py read FILE
  tools/measure-rest.py stop FILE

start launches the app with --fond (no window, no Dock icon), detaches from the
terminal and keeps going after the session that started it ends. Every minute it
writes one line to FILE: the app's memory (physical footprint, as Activity Monitor
shows it, and resident size) and its share of one processor since the line before.
A Mac asleep leaves a hole in the times: it is written as a gap. If the app stops
(a crash, someone quitting it), the measure writes it and ends. After --hours it
quits the app and ends. Nothing is installed: no login item, no launch agent.

It refuses to start when Token Meter already runs (two apps would share the
database), and an app built before test windows were hidden (no APP_SHOW_WINDOWS).

--store and --logs are for a trial: APP_STORE (a copy of the database in /tmp)
and APP_LOGS. Without them, the app uses its own database and the agents' real
folders, as in everyday use.

read judges the thresholds of chapter 7: memory under 150 MB at rest, processor
under 1 % on average. "At rest" starts 10 minutes after the launch: the first
minutes read every journal the app has not read yet.
"""
import argparse
import ctypes
import ctypes.util
import os
import signal
import statistics
import subprocess
import sys
import time
from datetime import datetime, timedelta

MAIN_APP = os.path.expanduser("~/Applications/Token Meter.app")
MEMORY_LIMIT_MB = 150
CPU_LIMIT_PERCENT = 1.0
WARM_UP_MINUTES = 10
# A measure where the Mac slept most of the time says little about the app at rest.
MIN_AWAKE_HOURS = 8
INTERVAL = 60


def awake_clock():
    """Seconds of awake time: this clock stands still while the Mac sleeps."""
    return time.clock_gettime(time.CLOCK_UPTIME_RAW)


# --- the app's figures, from the kernel -----------------------------------

class RusageInfoV2(ctypes.Structure):
    _fields_ = [
        ("ri_uuid", ctypes.c_uint8 * 16),
        ("ri_user_time", ctypes.c_uint64),
        ("ri_system_time", ctypes.c_uint64),
        ("ri_pkg_idle_wkups", ctypes.c_uint64),
        ("ri_interrupt_wkups", ctypes.c_uint64),
        ("ri_pageins", ctypes.c_uint64),
        ("ri_wired_size", ctypes.c_uint64),
        ("ri_resident_size", ctypes.c_uint64),
        ("ri_phys_footprint", ctypes.c_uint64),
        ("ri_proc_start_abstime", ctypes.c_uint64),
        ("ri_proc_exit_abstime", ctypes.c_uint64),
        ("ri_child_user_time", ctypes.c_uint64),
        ("ri_child_system_time", ctypes.c_uint64),
        ("ri_child_pkg_idle_wkups", ctypes.c_uint64),
        ("ri_child_interrupt_wkups", ctypes.c_uint64),
        ("ri_child_pageins", ctypes.c_uint64),
        ("ri_child_elapsed_abstime", ctypes.c_uint64),
        ("ri_diskio_bytesread", ctypes.c_uint64),
        ("ri_diskio_byteswritten", ctypes.c_uint64),
    ]


class Timebase(ctypes.Structure):
    _fields_ = [("numer", ctypes.c_uint32), ("denom", ctypes.c_uint32)]


_libc = ctypes.CDLL(ctypes.util.find_library("c"))
_libproc = ctypes.CDLL("/usr/lib/libproc.dylib")
_timebase = Timebase()
_libc.mach_timebase_info(ctypes.byref(_timebase))


def sample(pid):
    """(footprint bytes, resident bytes, processor seconds), or None when the process is gone."""
    info = RusageInfoV2()
    if _libproc.proc_pid_rusage(pid, 2, ctypes.byref(info)) != 0:
        return None
    ticks = info.ri_user_time + info.ri_system_time
    return info.ri_phys_footprint, info.ri_resident_size, ticks * _timebase.numer / _timebase.denom / 1e9


def is_measure(pid):
    """True when the process is this measure: a number can be reused after a restart."""
    out = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True, text=True).stdout
    return "measure-rest.py" in out


def measure_pid(header):
    for line in header:
        if "measure pid" in line:
            return int(line.rsplit("measure pid", 1)[1].strip())
    return None


def running_token_meters():
    out = subprocess.run(["pgrep", "-x", "TokenMeter"], capture_output=True, text=True).stdout
    return [int(p) for p in out.split()]


# --- start ----------------------------------------------------------------

def start(args):
    app = os.path.abspath(os.path.expanduser(args.app))
    program = os.path.join(app, "Contents/MacOS/TokenMeter")
    if not os.path.exists(program):
        sys.exit(f"refused: {program} is missing")
    with open(program, "rb") as f:
        if b"APP_SHOW_WINDOWS" not in f.read():
            sys.exit(f"refused: {app} is older than the hidden test windows; build it again")
    others = running_token_meters()
    if others:
        sys.exit(f"refused: Token Meter already runs (process {', '.join(map(str, others))}); quit it first")
    if args.store and not os.path.abspath(args.store).startswith(("/tmp/", "/private/tmp/")):
        sys.exit("refused: --store must be in /tmp")
    out = os.path.abspath(args.out)
    if os.path.exists(out):
        sys.exit(f"refused: {out} already exists")
    os.makedirs(os.path.dirname(out), exist_ok=True)

    env = dict(os.environ)
    for key in [k for k in env if k.startswith("APP_")]:
        del env[key]
    if args.store:
        env["APP_STORE"] = os.path.abspath(args.store)
    if args.logs:
        env["APP_LOGS"] = os.path.abspath(args.logs)

    # Detach twice: the measure outlives the terminal and the session that started it.
    if os.fork() > 0:
        time.sleep(1.5)
        with open(out) as f:
            print(f.read().strip())
        print(f"the measure runs in the background, {args.hours:g} h; read it with: tools/measure-rest.py read {out}")
        return
    os.setsid()
    if os.fork() > 0:
        os._exit(0)
    devnull = os.open(os.devnull, os.O_RDWR)
    for fd in (0, 1, 2):
        os.dup2(devnull, fd)
    measure(program, env, out, args)
    os._exit(0)


def measure(program, env, out, args):
    log = open(out, "a", buffering=1)
    child = subprocess.Popen([program, "--fond"], env=env, stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    begun = datetime.now().astimezone()
    end = begun + timedelta(hours=args.hours)
    log.write(f"# Token Meter at rest, window closed (tools/measure-rest.py)\n")
    log.write(f"# started {begun.isoformat(timespec='seconds')}, planned end {end.isoformat(timespec='seconds')}\n")
    log.write(f"# app {program} --fond, pid {child.pid}; measure pid {os.getpid()}\n")
    log.write(f"# store {env.get('APP_STORE', 'the app’s own database')}; logs {env.get('APP_LOGS', 'the agents’ real folders')}\n")
    log.write("time\tminutes\tfootprint_mb\tresident_mb\tcpu_percent\tnote\n")

    stopping = {"why": None}

    def on_signal(number, _frame):
        stopping["why"] = "stopped by tools/measure-rest.py stop"
    signal.signal(signal.SIGTERM, on_signal)

    last_wall = time.time()
    last_awake = awake_clock()
    first = sample(child.pid)
    last_cpu = first[2] if first else 0.0
    started_awake = last_awake
    while True:
        # Wake every few seconds so a stop or the end is not a minute late.
        while awake_clock() - last_awake < INTERVAL and stopping["why"] is None and child.poll() is None:
            if datetime.now().astimezone() >= end:
                break
            time.sleep(2)
        now = datetime.now().astimezone()
        wall, awake = time.time(), awake_clock()
        code = child.poll()
        if code is not None:
            log.write(f"{now.isoformat(timespec='seconds')}\t\t\t\t\tthe app stopped (exit code {code})\n")
            break
        figures = sample(child.pid)
        if figures is None:
            log.write(f"{now.isoformat(timespec='seconds')}\t\t\t\t\tthe app's figures cannot be read\n")
            break
        footprint, resident, cpu = figures
        awake_gap = awake - last_awake
        slept = (wall - last_wall) - awake_gap
        note = f"gap: the Mac slept {slept / 60:.0f} min" if slept > 90 else ""
        percent = 100 * (cpu - last_cpu) / awake_gap if awake_gap > 0 else 0
        minutes = (awake - started_awake) / 60
        log.write(f"{now.isoformat(timespec='seconds')}\t{minutes:.1f}\t{footprint / 1e6:.1f}\t{resident / 1e6:.1f}\t{percent:.3f}\t{note}\n")
        last_wall, last_awake, last_cpu = wall, awake, cpu
        if stopping["why"] or now >= end:
            why = stopping["why"] or f"{args.hours:g} h are over"
            child.terminate()
            try:
                child.wait(timeout=30)
            except subprocess.TimeoutExpired:
                child.kill()
            log.write(f"{datetime.now().astimezone().isoformat(timespec='seconds')}\t\t\t\t\tend: {why}, the app was quit\n")
            break
    log.close()


# --- read -----------------------------------------------------------------

def parse(path):
    header, rows, events = [], [], []
    with open(path) as f:
        for line in f:
            line = line.rstrip("\n")
            if line.startswith("#"):
                header.append(line[2:])
                continue
            if line.startswith("time\t") or not line.strip():
                continue
            parts = line.split("\t")
            while len(parts) < 6:
                parts.append("")
            stamp, minutes, footprint, resident, cpu, note = parts[:6]
            if not footprint:
                events.append((stamp, note))
                continue
            rows.append({"time": datetime.fromisoformat(stamp), "minutes": float(minutes),
                         "footprint": float(footprint), "resident": float(resident),
                         "cpu": float(cpu), "note": note})
    return header, rows, events


def read(args):
    header, rows, events = parse(args.file)
    for line in header:
        print(line)
    if not rows:
        print("no line yet")
        return 1
    first, last = rows[0]["time"], rows[-1]["time"]
    awake_minutes = rows[-1]["minutes"]
    gaps = [r for r in rows if r["note"].startswith("gap")]
    print(f"\n{len(rows)} lines from {first:%d/%m %H:%M} to {last:%d/%m %H:%M} "
          f"({(last - first).total_seconds() / 3600:.1f} h, {awake_minutes / 60:.1f} h awake)")
    print(f"gaps (Mac asleep): {len(gaps)}" + (", " + ", ".join(f"{r['time']:%d/%m %H:%M} {r['note'][5:]}" for r in gaps) if gaps else ""))
    ended = [e for e in events if e[1].startswith("end:")]
    stopped = [e for e in events if not e[1].startswith("end:")]
    for stamp, note in events:
        print(f"{stamp}: {note}")
    pid = measure_pid(header)
    running = not events and pid is not None and is_measure(pid)
    if running:
        print("the measure is still running")
    elif not events:
        print("the measure stopped without its last line: the Mac restarted, or the measure was killed")

    rest = [r for r in rows if r["minutes"] >= WARM_UP_MINUTES]
    print(f"\nwhole run: memory max {max(r['footprint'] for r in rows):.0f} MB "
          f"(resident max {max(r['resident'] for r in rows):.0f} MB), "
          f"processor max {max(r['cpu'] for r in rows):.2f} % over a minute")
    if not rest:
        print(f"not judged yet: the rest starts {WARM_UP_MINUTES} minutes after the launch")
        return 1
    peak = max(r["footprint"] for r in rest)
    median = statistics.median(r["footprint"] for r in rest)
    growth = rest[-1]["footprint"] - rest[0]["footprint"]
    # The average weighs each line by the awake time it covers.
    spans = [(rest[i]["minutes"] - (rest[i - 1]["minutes"] if i else WARM_UP_MINUTES), rest[i]["cpu"]) for i in range(len(rest))]
    covered = sum(s for s, _ in spans) or 1
    average = sum(s * c for s, c in spans) / covered
    busy = sum(1 for r in rest if r["cpu"] >= 5)
    print(f"at rest (after {WARM_UP_MINUTES} min): memory max {peak:.0f} MB, median {median:.0f} MB, "
          f"{'+' if growth >= 0 else ''}{growth:.0f} MB from the first line to the last")
    print(f"at rest: processor {average:.3f} % on average, {busy} minutes at 5 % or more")
    hours = (last - first).total_seconds() / 3600
    awake = awake_minutes / 60
    if running:
        ran = (False, "not over yet")
    elif stopped:
        ran = (False, "stopped: " + stopped[0][1])
    elif not ended:
        ran = (False, "no last line")
    else:
        ran = (True, "")
    verdicts = [
        (f"memory under {MEMORY_LIMIT_MB} MB at rest", peak < MEMORY_LIMIT_MB, f"{peak:.0f} MB at most"),
        (f"processor under {CPU_LIMIT_PERCENT:g} % on average at rest", average < CPU_LIMIT_PERCENT, f"{average:.3f} %"),
        ("the app ran to the end", ran[0], ran[1]),
        ("24 hours measured", hours >= 23.9, f"{hours:.1f} h"),
        (f"at least {MIN_AWAKE_HOURS} hours with the Mac awake", awake >= MIN_AWAKE_HOURS, f"{awake:.1f} h awake"),
    ]
    print()
    for name, ok, detail in verdicts:
        print(f"{'PASS' if ok else 'FAIL'} {name}" + (f": {detail}" if detail else ""))
    return 0 if all(ok for _, ok, _ in verdicts) else 1


# --- stop -----------------------------------------------------------------

def stop(args):
    header, _, events = parse(args.file)
    if events:
        print("the measure is already over")
        return 0
    pid = measure_pid(header)
    if pid is None:
        sys.exit("no measure pid in the file")
    if not is_measure(pid):
        sys.exit(f"process {pid} is not this measure any more: nothing stopped")
    try:
        os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
        sys.exit("the measure no longer runs")
    print("the measure stops within a few seconds and quits the app")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    s = commands.add_parser("start")
    s.add_argument("--out", required=True)
    s.add_argument("--hours", type=float, default=24)
    s.add_argument("--app", default=os.environ.get("LOT") and os.path.expanduser(
        f"~/Library/Developer/TokenMeter/lots/{os.environ['LOT']}/Token Meter.app") or MAIN_APP)
    s.add_argument("--store")
    s.add_argument("--logs")
    r = commands.add_parser("read")
    r.add_argument("file")
    t = commands.add_parser("stop")
    t.add_argument("file")
    args = parser.parse_args()
    if args.command == "start":
        start(args)
        return 0
    return {"read": read, "stop": stop}[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
