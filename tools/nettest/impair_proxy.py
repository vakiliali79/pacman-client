#!/usr/bin/env python3
"""User-space network impairment proxy (no kernel netem needed).

UDP:  per-datagram one-way delay + uniform jitter + independent loss.
      Jitter may reorder datagrams, as on real mobile links.
TCP:  per-chunk one-way delay + jitter; a "lost segment" is modelled as a
      retransmission stall of RTO (>= 200 ms, Linux minimum) that also delays
      every later byte on that connection (head-of-line blocking).
      Byte order is always preserved.

usage: impair_proxy.py --mode udp|tcp --listen 9000 --target 7777
                       --delay-ms 50 --jitter-ms 15 --loss 0.01 [--seed 1]
"""
import argparse, asyncio, random, socket, time

ap = argparse.ArgumentParser()
ap.add_argument("--mode", choices=["udp", "tcp"], required=True)
ap.add_argument("--listen", type=int, required=True)
ap.add_argument("--target", type=int, required=True)
ap.add_argument("--target-host", default="127.0.0.1")
ap.add_argument("--delay-ms", type=float, default=0)
ap.add_argument("--jitter-ms", type=float, default=0)
ap.add_argument("--loss", type=float, default=0)
ap.add_argument("--seed", type=int, default=1)
a = ap.parse_args()
rnd = random.Random(a.seed)
stats = {"fwd": 0, "dropped": 0, "stalls": 0}


def one_way():
    return max(0.0, (a.delay_ms + rnd.uniform(-a.jitter_ms, a.jitter_ms)) / 1000.0)


class UdpUp(asyncio.DatagramProtocol):
    def __init__(self, down, client):
        self.down, self.client = down, client

    def connection_made(self, t):
        self.t = t

    def datagram_received(self, data, _addr):
        send_later(lambda: self.down.sendto(data, self.client))


def send_later(fn):
    if rnd.random() < a.loss:
        stats["dropped"] += 1
        return
    stats["fwd"] += 1
    asyncio.get_running_loop().call_later(one_way(), fn)


class UdpDown(asyncio.DatagramProtocol):
    def __init__(self):
        self.ups = {}

    def connection_made(self, t):
        self.t = t

    def sendto(self, data, addr):
        self.t.sendto(data, addr)

    def datagram_received(self, data, addr):
        up = self.ups.get(addr)
        if up is None:
            loop = asyncio.get_running_loop()
            fut = loop.create_datagram_endpoint(lambda: UdpUp(self, addr), remote_addr=(a.target_host, a.target))
            self.ups[addr] = asyncio.ensure_future(fut)
            up = self.ups[addr]
        async def fwd():
            tr, _ = await up
            send_later(lambda: tr.sendto(data))
        asyncio.ensure_future(fwd())


async def pipe(reader, writer):
    """Strictly ordered delivery: one queue + one sender task per direction
    (asyncio timers with equal deadlines are NOT ordered, so call_at is unsafe)."""
    loop = asyncio.get_running_loop()
    q = asyncio.Queue()

    async def sender():
        while True:
            t, data = await q.get()
            if data is None:
                break
            wait = t - loop.time()
            if wait > 0:
                await asyncio.sleep(wait)
            writer.write(data)
            await writer.drain()
        writer.close()

    task = asyncio.ensure_future(sender())
    last = 0.0
    try:
        while True:
            data = await reader.read(65536)
            if not data:
                break
            t = loop.time() + one_way()
            if rnd.random() < a.loss:
                stats["stalls"] += 1
                t += max(0.2, 2 * a.delay_ms / 1000.0 * 1.5)   # RTO >= 200 ms
            t = max(t, last)
            last = t
            q.put_nowait((t, data))
    except Exception:
        pass
    finally:
        q.put_nowait((0, None))
        await task


async def tcp_client(cr, cw):
    sr, sw = await asyncio.open_connection(a.target_host, a.target)
    for s in (cw, sw):
        sock = s.get_extra_info("socket")
        if sock is not None:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    await asyncio.gather(pipe(cr, sw), pipe(sr, cw))


async def main():
    loop = asyncio.get_running_loop()
    if a.mode == "udp":
        await loop.create_datagram_endpoint(UdpDown, local_addr=("127.0.0.1", a.listen))
    else:
        await asyncio.start_server(tcp_client, "127.0.0.1", a.listen)
    print(f"PROXY_READY {a.mode} :{a.listen} -> :{a.target} delay={a.delay_ms} jitter={a.jitter_ms} loss={a.loss}", flush=True)
    while True:
        await asyncio.sleep(10)
        print("PROXY_STATS", stats, flush=True)

asyncio.run(main())
