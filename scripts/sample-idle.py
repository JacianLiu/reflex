#!/usr/bin/env python3
"""Sample an app's running idle process and direct helper children on macOS."""
import argparse
import statistics
import subprocess
import time

parser = argparse.ArgumentParser()
parser.add_argument("pid", type=int)
parser.add_argument("--seconds", type=int, default=60)
parser.add_argument("--interval", type=float, default=2)
args = parser.parse_args()


def sample(pids):
    result = subprocess.run(
        ["ps", "-p", ",".join(map(str, pids)), "-o", "pid=,%cpu=,rss="],
        text=True, capture_output=True, check=False
    )
    return {int(row[0]): (float(row[1]), int(row[2])) for row in
            (line.split() for line in result.stdout.splitlines())}


def children():
    result = subprocess.run(
        ["pgrep", "-P", str(args.pid), "-x", "dji-link-monitor"],
        text=True, capture_output=True, check=False
    )
    return [int(line) for line in result.stdout.splitlines()]


start = time.monotonic()
app_samples = []
helper_samples = []
while time.monotonic() - start < args.seconds:
    pids = children()
    processes = sample([args.pid, *pids])
    if args.pid not in processes:
        raise SystemExit("App exited before the sample interval completed.")
    app_samples.append(processes[args.pid])
    helper_samples.append(tuple(sum(processes[pid][i] for pid in pids if pid in processes) for i in range(2)))
    time.sleep(args.interval)

for label, values in (("app", app_samples), ("helpers combined", helper_samples)):
    cpu, rss = zip(*values)
    print(f"{label}: CPU median {statistics.median(cpu):.2f}%, max {max(cpu):.2f}%; "
          f"RSS median {statistics.median(rss)/1024:.2f} MiB, max {max(rss)/1024:.2f} MiB")
print(f"{len(app_samples)} samples over {time.monotonic()-start:.1f} s")
