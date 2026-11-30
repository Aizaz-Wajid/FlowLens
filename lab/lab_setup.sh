#!/bin/bash
# FlowLens lab: client and server joined through a middle namespace that only
# forwards packets (a Linux bridge, like a switch: no IP address, no routing).
#
#   cli (client 10.0.0.1) --veth-cli==veth-bc-- [br: bridge br0] --veth-bs==veth-srv-- srv (server 10.0.0.2)
#
# Faults (netem delay / loss) are applied in br, on veth-bc: the port that sends
# server -> client traffic.  They are NOT applied on the server itself, because
# netem loss on the sending host is reported back to its TCP, which then resends
# at once as if nothing was lost ("when testing protocol response to loss it is
# best to use a netem on a bridge or router" - netem documentation).
#
# Run with:  sudo ./lab_setup.sh      (run again after every WSL restart)

for ns in cli srv br; do ip netns del $ns 2>/dev/null; done
for ns in cli srv br; do ip netns add $ns; done

# two virtual cables: client <-> bridge and bridge <-> server
ip link add veth-cli type veth peer name veth-bc
ip link add veth-srv type veth peer name veth-bs
ip link set veth-cli netns cli
ip link set veth-bc  netns br
ip link set veth-bs  netns br
ip link set veth-srv netns srv

# the bridge in the middle
ip netns exec br ip link add br0 type bridge
ip netns exec br ip link set veth-bc master br0
ip netns exec br ip link set veth-bs master br0

ip netns exec cli ip addr add 10.0.0.1/24 dev veth-cli
ip netns exec srv ip addr add 10.0.0.2/24 dev veth-srv
for ns in cli srv br; do ip netns exec $ns ip link set lo up; done
ip netns exec cli ip link set veth-cli up
ip netns exec srv ip link set veth-srv up
for dev in veth-bc veth-bs br0; do ip netns exec br ip link set $dev up; done

# Real packet sizes in captures and at netem (no offloading) on every cable end
ip netns exec cli ethtool -K veth-cli gro off gso off tso off >/dev/null 2>&1
ip netns exec srv ethtool -K veth-srv gro off gso off tso off >/dev/null 2>&1
ip netns exec br  ethtool -K veth-bc  gro off gso off tso off >/dev/null 2>&1
ip netns exec br  ethtool -K veth-bs  gro off gso off tso off >/dev/null 2>&1

# Client's DNS goes straight to the lab DNS server (no cache, no systemd-resolved)
mkdir -p /etc/netns/cli
echo "nameserver 10.0.0.2" > /etc/netns/cli/resolv.conf
sed 's/^hosts:.*/hosts: files dns/' /etc/nsswitch.conf > /etc/netns/cli/nsswitch.conf

# quick check: the client must reach the server through the bridge
if ip netns exec cli ping -c 1 -W 2 10.0.0.2 >/dev/null 2>&1; then
  echo "Lab ready: client 10.0.0.1  <->  bridge  <->  server 10.0.0.2"
else
  echo "ERROR: client cannot reach the server through the bridge"
  exit 1
fi
