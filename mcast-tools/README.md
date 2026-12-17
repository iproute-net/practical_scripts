# mcast-tools with port support (exchange / feed simulator)

A small Docker image for multicast labs. It is based on [mcast-tools](https://github.com/mitchv85/mcast-tools) **0.2.2** (by Mitch Vaughan, MIT license), the friendly `mcast-send` / `mcast-receive` tools for network labs.

The original tools always use one fixed UDP port (19779). This image adds an optional **`--port`** to both tools, so you can send and receive on **one or many ports at the same time**. That makes it usable as a simulator for market-data exchanges and similar feeds, where one multicast group carries several streams on different UDP ports. It is also useful for any other test that needs specific ports.

What is in this directory:

| File | Purpose |
|---|---|
| `Dockerfile` | `python:3.13-alpine` + `iproute2` (`ss`), `tcpdump`, `net-tools` (`netstat`), mcast-tools 0.2.2, and the patch |
| `mcast-tools-port.patch` | unified diff (`patch -p1`) against mcast-tools 0.2.2: adds `--port` to `mcast-send` and `mcast-receive` |

The patch is for exactly 0.2.2. With another version the build stops at the `patch` step on purpose.

Without `--port` everything behaves like the original tool (default port 19779).

## Build

```bash
docker build -t mcast-tools:0.2.2 .
docker run --rm mcast-tools:0.2.2 mcast-send --version     # mcast-send 0.2.2+port
docker run --rm mcast-tools:0.2.2 sh -c 'which tcpdump ss netstat'
```

The build needs internet access (apk and pip). To keep the original tag and add a second name, use `-t mcast-tools:0.2.2 -t mcast-tools:0.2.2-port`. Both names point to the same image.

## Usage

### Send

```bash
# default port (19779), like the original tool
mcast-send 233.214.27.1 --interface eth1

# several ports: a range (4 streams, 50 packets/s and 500 bytes EACH)
mcast-send 233.214.27.1 --interface eth1 --port 18110-18113 --rate 50pps --size 500

# a list, mixed with a range
mcast-send 233.214.27.1 --interface eth1 --port 18110,18120-18122

# several groups at the same time: one instance per group, no dashboard
mcast-send 233.214.27.1 --interface eth1 --port 18110-18113 --quiet &
mcast-send 233.214.27.2 --interface eth1 --port 18120-18121 --quiet &
```

`--port` takes a single port (`18110`), a list (`18110,18120`), a range (`18110-18115`) or a mix. Each port is its own stream with its own sequence numbers. `--rate` and `--size` apply **per port**, so 4 ports at 50pps send 200pps in total.

One command takes one group. For more groups run more instances. `--quiet` disables the Rich dashboard so background instances do not overwrite each other. Use one terminal or tmux pane per instance if you want the dashboards.

Other options of `mcast-send` (unchanged from the original): `duration` (default 600 s), `ttl` (100), `--rate` (25pps), `--size` (200), `--dscp`, `--source`, `--interface/-i`, `--no-loopback`, `--quiet`, `--json`. See `mcast-send --help`.

### Receive

```bash
# default port
mcast-receive 233.214.27.1 --interface eth1

# several ports: one dashboard row per port, with its own packets, loss and gaps
mcast-receive 233.214.27.1 --interface eth1 --port 18110-18113

# IGMP version 2 (if your router interface uses version 2)
mcast-receive 233.214.27.1 --interface eth1 --igmp-version 2 --port 18110,18120

# several groups: one instance per group
mcast-receive 233.214.27.1 --interface eth1 --port 18110-18113 --quiet --json > g1.log &
mcast-receive 233.214.27.2 --interface eth1 --port 18120-18121 --quiet --json > g2.log &
```

The receiver opens one socket per port and tracks loss, gaps and stalls for each port separately. Other options of `mcast-receive` are unchanged: `source` (SSM), `--igmp-version/-v`, `--interface/-i`, `--stall-timeout`, `--quiet`, `--json`, `--duration`.

### See what is on the wire

```bash
ss -uln                                              # sockets the receiver opened (one per port)
netstat -uln
tcpdump -ni eth1 -c 12 'udp and dst host 233.214.27.1'   # the destination ports in turn
```

A router sees one `(S,G)` entry for the group: PIM and the mroute table know nothing about UDP ports. Only the hosts, `tcpdump` or an ACL show the ports.

## Run it stand-alone

Two containers on the default Docker bridge network. The interface is `eth0` here, not `eth1`. Multicast on the Docker bridge is **not verified** by me, test it first.

```bash
docker run -d --name rx --cap-add NET_ADMIN mcast-tools:0.2.2 sleep infinity
docker run -d --name tx mcast-tools:0.2.2 sleep infinity

docker exec -it rx mcast-receive 233.214.27.1 --interface eth0 --port 18110-18113
docker exec -it tx mcast-send    233.214.27.1 --interface eth0 --port 18110-18113 --rate 50pps --size 500
```

`--cap-add NET_ADMIN` is only needed if you want the receiver to set the IGMP version in the container (`--igmp-version`). Clean up with `docker rm -f rx tx`.

## Use it in containerlab

Plain containerlab: use the image on a `linux` node and wire the router link to `eth1`.

```yaml
topology:
  nodes:
    sender:
      kind: linux
      image: mcast-tools:0.2.2
    receiver:
      kind: linux
      image: mcast-tools:0.2.2
    router:
      kind: ceos
      image: ceos:4.37.0F
  links:
    - endpoints: ["sender:eth1", "router:eth1"]
    - endpoints: ["receiver:eth1", "router:eth2"]
```

Give `eth1` an address and a route to the router on each host, then use `--interface eth1`:

```bash
docker exec -it clab-<lab>-sender   sh -c 'ip addr add 10.1.10.2/30 dev eth1 && ip route add 10.1.0.0/16 via 10.1.10.1'
docker exec -it clab-<lab>-receiver mcast-receive 233.214.27.1 --interface eth1 --igmp-version 2 --port 18110-18113
docker exec -it clab-<lab>-sender   mcast-send    233.214.27.1 --interface eth1 --port 18110-18113
```

With netlab, set `defaults.devices.linux.clab.image: mcast-tools:0.2.2` (the host nodes need `device: linux`). Rebuilding the same tag does not change the topology file. Running containers keep the old image, so redeploy the lab after a rebuild.

## Notes

* Do not run a receiver on a port that another program on the same host already uses. For example a unicast service on UDP 18110 and `mcast-receive --port 18110` on one host collide.
* Tested only in a sandbox with a unicast stand-in for the network (multicast sends were blocked there). The patch applies cleanly on a fresh `pip install mcast-tools==0.2.2` and the multi-port logic and dashboards work. The real multicast data path is not tested by the author. Please verify it in your lab.
* The IPv6 path of the patch compiles but was not run.

## Credits and license

mcast-tools is by Mitch Vaughan, MIT license, <https://github.com/mitchv85/mcast-tools>. This repository only adds the `--port` patch and the Dockerfile. Keep the original license notice if you redistribute it.
