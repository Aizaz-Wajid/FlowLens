#!/bin/bash
# Record ONE labelled capture with one or two known problems.
#
# Usage:  sudo ./run_one.sh <set> <name> <problem> <severity> <size> [dns]
#   set       folder under data/              (e.g. test, pilot, exp1)
#   name      capture name                    (e.g. run001)
#   problem   healthy | loss | delay | dns | server,
#             or two problems joined by "+"   (e.g. dns+loss; Experiment 3)
#   severity  none | low | med | high, one per problem joined by "+"
#             (e.g. high+low: dns high, loss low)
#   size      small (10 KB) | large (5 MB)
#   dns       fresh (default): the client asks the lab DNS server
#             cached: no DNS lookup is made (curl --resolve), as on a repeat
#             visit; FlowLens should answer "not enough evidence" for DNS
#
# Examples: sudo ./run_one.sh test run001 dns high small
#           sudo ./run_one.sh test pair01 dns+loss high+low large
#           sudo ./run_one.sh test cache01 delay med large cached
# Output:  data/test/run001.pcap  and  run001.json (the answer file),
#          in the repository folder, wherever it was cloned
# With two problems, the first one written is the main (higher-severity) one.

set -u
SET=$1; NAME=$2; PROBLEM=$3; SEV=$4; SIZE=$5; DNSMODE=${6:-fresh}

LAB="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$LAB/.." && pwd)"
REAL_USER="${SUDO_USER:-$USER}"
USER_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6)"
PY="${FLOWLENS_PY:-$USER_HOME/flenv/bin/python}"   # Python of the venv (needs dnslib)
OUT="$REPO/data/$SET"
mkdir -p "$OUT"; chown "$REAL_USER": "$REPO/data" "$OUT"

# ---- severity table (Table 3 of the proposal) ----
declare -A LOSS=([low]=1 [med]=5 [high]=10)          # %
declare -A DELAY=([low]=50 [med]=150 [high]=300)     # ms
declare -A DNS=([low]=100 [med]=300 [high]=800)      # ms
declare -A SRV=([low]=200 [med]=500 [high]=1000)     # ms

# ---- one entry per problem: "dns+loss" with "high+low" -> dns high, loss low ----
IFS='+' read -r -a PROBS <<< "$PROBLEM"
IFS='+' read -r -a SEVS  <<< "$SEV"
if [ "${#PROBS[@]}" -ne "${#SEVS[@]}" ]; then
  echo "give one severity per problem (e.g. dns+loss high+low)"; exit 1
fi

NET_DELAY=""; NET_LOSS=""; DNS_MS=0; SRV_MS=0; VALUE=0; UNIT=""; FAULTS=""
for k in "${!PROBS[@]}"; do
  P=${PROBS[$k]}; S=${SEVS[$k]}; V=0; U=""
  case "$P" in
    healthy) ;;
    loss)    V=${LOSS[$S]:-};  U="%";  NET_LOSS="loss ${V}%" ;;
    delay)   V=${DELAY[$S]:-}; U="ms"; NET_DELAY="delay ${V}ms" ;;
    dns)     V=${DNS[$S]:-};   U="ms"; DNS_MS=$V ;;
    server)  V=${SRV[$S]:-};   U="ms"; SRV_MS=$V ;;
    *) echo "unknown problem: $P"; exit 1 ;;
  esac
  if [ "$P" != healthy ] && [ -z "$V" ]; then echo "unknown severity: $S"; exit 1; fi
  if [ "$k" -eq 0 ]; then VALUE=$V; UNIT=$U; fi
  [ "$P" != healthy ] && FAULTS="${FAULTS:+$FAULTS + }$P $S ($V$U)"
done
NETEM="$(echo "$NET_DELAY $NET_LOSS" | xargs)"     # delay before loss, as tc expects

case "$DNSMODE" in
  fresh)  RESOLVE=() ;;
  cached) RESOLVE=(--resolve site.lab:80:10.0.0.2)
          if [ "$DNS_MS" != 0 ]; then echo "a dns problem cannot be seen with cached DNS"; exit 1; fi ;;
  *) echo "unknown dns mode: $DNSMODE (fresh | cached)"; exit 1 ;;
esac

# Faults are applied in the bridge namespace on veth-bc (server -> client
# direction), not on the server itself: see lab_setup.sh.
FAULT_NS=br; FAULT_DEV=veth-bc

# ---- 1. clean start ----
ip netns exec $FAULT_NS tc qdisc del dev $FAULT_DEV root 2>/dev/null
pkill -f dns_server.py 2>/dev/null; pkill -f slow_http.py 2>/dev/null
sleep 0.3

# ---- 2. start servers in the server namespace ----
ip netns exec srv "$PY" "$LAB/dns_server.py" --delay "$DNS_MS" >/dev/null 2>&1 &
DNS_PID=$!
ip netns exec srv "$PY" "$LAB/slow_http.py" --delay "$SRV_MS" >/dev/null 2>&1 &
HTTP_PID=$!
sleep 1

# ---- 3. inject the network fault (server -> client direction, on the bridge) ----
# limit 100000: room for every packet in flight, so a long delay never drops
# packets by itself (netem's default queue is only 1000 packets)
if [ -n "$NETEM" ]; then
  ip netns exec $FAULT_NS tc qdisc add dev $FAULT_DEV root netem limit 100000 $NETEM
fi

# ---- 4. capture on the client ----
ip netns exec cli tcpdump -i veth-cli -U -Z root -w "$OUT/$NAME.pcap" \
    'udp port 53 or tcp port 80' >/dev/null 2>&1 &
TCPDUMP_PID=$!
sleep 1

# ---- 5. the web visit (curl's own timings saved as a cross-check) ----
CURL=$(ip netns exec cli curl -4 -s ${RESOLVE[@]+"${RESOLVE[@]}"} -o /dev/null --max-time 60 -w \
  '{"dns_s":%{time_namelookup},"connect_s":%{time_connect},"ttfb_s":%{time_starttransfer},"total_s":%{time_total},"http_code":%{http_code},"bytes":%{size_download}}' \
  "http://site.lab/$SIZE")
[ -z "$CURL" ] && CURL='null'
sleep 1

# ---- 6. stop and clean up ----
kill -INT $TCPDUMP_PID 2>/dev/null; wait $TCPDUMP_PID 2>/dev/null
ip netns exec $FAULT_NS tc qdisc del dev $FAULT_DEV root 2>/dev/null
kill $DNS_PID $HTTP_PID 2>/dev/null; wait $DNS_PID $HTTP_PID 2>/dev/null

# ---- 7. answer file ----
cat > "$OUT/$NAME.json" <<EOF
{
  "name": "$NAME",
  "problem": "$PROBLEM",
  "severity": "$SEV",
  "value": $VALUE,
  "unit": "$UNIT",
  "size": "$SIZE",
  "faults": "$FAULTS",
  "dns_mode": "$DNSMODE",
  "netem": "$NETEM",
  "fault_at": "$FAULT_NS/$FAULT_DEV",
  "dns_delay_ms": $DNS_MS,
  "server_delay_ms": $SRV_MS,
  "time": "$(date -Iseconds)",
  "curl": $CURL
}
EOF
chown "$REAL_USER": "$OUT/$NAME.pcap" "$OUT/$NAME.json"
echo "$NAME  $PROBLEM/$SEV/$SIZE  curl: $CURL"
