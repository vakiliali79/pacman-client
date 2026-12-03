"""CPU / RSS sampling of processes via /proc (Linux only, no dependencies)."""
import os, time

CLK = os.sysconf("SC_CLK_TCK")


def cpu_ticks(pid):
    with open(f"/proc/{pid}/stat") as f:
        parts = f.read().rsplit(")", 1)[1].split()
    return int(parts[11]) + int(parts[12])  # utime + stime


def rss_mb(pid):
    with open(f"/proc/{pid}/status") as f:
        for line in f:
            if line.startswith("VmRSS:"):
                return int(line.split()[1]) / 1024.0
    return 0.0


class Sampler:
    """Average CPU% (of one core) between start() and stop(); peak RSS."""

    def __init__(self, pid):
        self.pid = pid
        self.peak_rss = 0.0

    def start(self):
        self.t0, self.c0 = time.time(), cpu_ticks(self.pid)

    def poll(self):
        self.peak_rss = max(self.peak_rss, rss_mb(self.pid))

    def stop(self):
        dt = time.time() - self.t0
        dc = (cpu_ticks(self.pid) - self.c0) / CLK
        self.poll()
        return {"cpu_pct_one_core": round(100.0 * dc / dt, 2), "rss_mb": round(self.rss_now(), 1), "peak_rss_mb": round(self.peak_rss, 1)}

    def rss_now(self):
        return rss_mb(self.pid)
