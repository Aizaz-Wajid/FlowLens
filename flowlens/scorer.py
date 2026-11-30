"""FlowLens: robust z-score diagnosis (the method from the proposal).

1. Learn what "healthy" looks like: the median and MAD of each measurement
   over healthy reference captures.
2. For a new transaction, compute a robust z-score per measurement:
       z = (x - median) / spread,   spread = max(1.4826 * MAD, MIN_SPREAD)
3. A measurement is flagged when z > z_limit (default 3.5).
   A resent SYN or a resent DNS query is always loss evidence (healthy
   setups never resend them).
4. Each flagged cause gets the share of the total time it is responsible
   for; the biggest share is the main cause.
5. If DNS was not seen in the capture, DNS is "not enough evidence",
   never "fast".
6. DNS is scored on the time it took beyond one round trip and beyond any
   wait to resend a lost query (see dns_extra), so a long path or a lost
   DNS packet is not also blamed on DNS.
"""
import csv
import os
import statistics
import sys

# measurement column -> cause it points to
CAUSE_OF = {
    "dns_s":         "dns",
    "rtt_s":         "delay",
    "server_wait_s": "server",
    "retx_time_s":   "loss",
    "retx_count":    "loss",
}

MIN_SPREAD = 0.005      # 5 ms: smallest spread allowed, so z is always defined
# smallest spread per column (times in seconds, counts in packets)
MIN_SPREAD_OF = {col: MIN_SPREAD for col in CAUSE_OF}
MIN_SPREAD_OF["retx_count"] = 1
MIN_HEALTHY = 5         # fewer healthy values than this -> use built-in defaults
NO_EVIDENCE = "not enough evidence"

# Built-in healthy values (seconds), from the lab's healthy captures.
# MAD 0 means "use MIN_SPREAD".  For dns_s the value is dns_extra(), not raw DNS time.
DEFAULT_REFERENCE = {
    "dns_s":         (0.003, 0.0),
    "rtt_s":         (0.001, 0.0),
    "server_wait_s": (0.003, 0.0),
    "retx_time_s":   (0.0,   0.0),
    "retx_count":    (0.0,   0.0),
}


def _num(v):
    """CSV text or number -> float, or None if missing."""
    if v is None or v == "":
        return None
    return float(v)


def _dns_seen(row):
    v = row.get("dns_observable")
    return v is True or str(v).lower() == "true"


def dns_extra(row):
    """DNS time that neither a long path nor a lost packet explains:
    dns_s minus the wait before a lost query was resent, minus one RTT
    (the DNS question and answer cross the path once).
    None if no DNS lookup was seen."""
    if not _dns_seen(row):
        return None
    dns = _num(row.get("dns_s"))
    if dns is None:
        return None
    wait = _num(row.get("dns_retx_time_s")) or 0.0
    rtt = _num(row.get("rtt_s")) or 0.0
    return max(0.0, dns - wait - rtt)


def scored_value(col, row):
    """The value FlowLens scores for one measurement column."""
    return dns_extra(row) if col == "dns_s" else _num(row.get(col))


def fit_reference(healthy_rows, min_count=MIN_HEALTHY):
    """Median and MAD of each measurement over healthy rows.
    Returns {column: (median, mad)}.  Falls back to DEFAULT_REFERENCE (with a
    warning) for any measurement with fewer than min_count healthy values."""
    ref = {}
    for col in CAUSE_OF:
        rows = healthy_rows
        if col == "dns_s":
            rows = [r for r in rows if _dns_seen(r)]   # unseen DNS is not 0 ms
        vals = [v for v in (scored_value(col, r) for r in rows) if v is not None]
        if len(vals) < min_count:
            print(f"warning: only {len(vals)} healthy value(s) for {col} "
                  f"(need {min_count}); using built-in defaults", file=sys.stderr)
            ref[col] = DEFAULT_REFERENCE[col]
            continue
        med = statistics.median(vals)
        mad = statistics.median(abs(v - med) for v in vals)
        ref[col] = (med, mad)
    return ref


CLOCK_JUMP_S = 0.05     # packets may not take this much longer than curl says


def clock_jump(row):
    """True if the capture's timestamps jumped forward during the capture.

    curl times the visit with a clock that never jumps, and its times include
    curl's own overhead, so the packets can never honestly take longer than
    curl's total time.  tcpdump stamps packets with the wall clock, which WSL2
    sometimes moves forward when it syncs with Windows.  If the packets' total
    time is more than CLOCK_JUMP_S longer than curl's, the timestamps are wrong
    and the capture is left out for both methods.  Rows without curl's time
    (older CSVs, captures without an answer file) are never left out."""
    def num(v):
        try:
            return float(v)
        except (TypeError, ValueError):
            return None
    pcap, curl = num(row.get("total_s")), num(row.get("curl_total_s"))
    return pcap is not None and curl is not None and pcap - curl > CLOCK_JUMP_S


def load_reference(path):
    """Healthy rows for fit_reference(), read from a measurements CSV.

    One row per capture: the transaction with the most bytes (the web visit).
    If the CSV has a truth column, only captures with truth "healthy" are
    used; without one (e.g. output of `python -m flowlens --csv`), every
    capture in the file is taken to be healthy.  Captures with a clock jump
    (see clock_jump) are left out."""
    best = {}
    with open(path, newline="") as f:
        reader = csv.DictReader(f)
        has_truth = "truth" in (reader.fieldnames or [])
        for r in reader:
            if has_truth and r["truth"] != "healthy":
                continue
            b = _num(r.get("bytes")) or 0.0
            cid = r["capture_id"]
            if cid not in best or b > best[cid][0]:
                best[cid] = (b, r)
    return [r for _, r in best.values() if not clock_jump(r)]


def same_file(a, b):
    """True if paths a and b are the same existing file."""
    return os.path.exists(a) and os.path.exists(b) and os.path.samefile(a, b)


def robust_z(x, median, mad, min_spread=MIN_SPREAD):
    spread = max(1.4826 * mad, min_spread)
    return (x - median) / spread


def time_cost(cause, row):
    """How much of the total time this cause is responsible for.
    delay: RTT counts twice (one round trip for the handshake, one for the
           request).
    loss:  time spent resending data, plus the extra setup time when the
           SYN had to be resent (setup_s minus one RTT), plus the wait
           before a lost DNS query was resent.
    dns:   DNS time beyond one RTT and beyond that resend wait (dns_extra)."""
    val = lambda col: _num(row.get(col)) or 0.0
    if cause == "delay":
        return 2 * val("rtt_s")
    if cause == "loss":
        extra_setup = max(0.0, val("setup_s") - val("rtt_s")) if val("syn_retx") else 0.0
        return val("retx_time_s") + extra_setup + val("dns_retx_time_s")
    if cause == "dns":
        return dns_extra(row) or 0.0
    return val("server_wait_s")


def diagnose(row, ref, z_limit=3.5):
    """Return a dict:
        cause    main cause ('healthy', 'dns', 'delay', 'server', 'loss')
        flagged  all flagged causes, biggest share first
        z        {column: z-score or None}
        x        {column: the value that was scored, or None}
        share    {cause: share of total time} for flagged causes
        dns      'ok', 'flagged' or 'not enough evidence'
    """
    z, xs, flagged = {}, {}, set()
    for col, cause in CAUSE_OF.items():
        x = xs[col] = scored_value(col, row)    # None if not measured / DNS not seen
        if x is None:
            z[col] = None
            continue
        z[col] = robust_z(x, *ref[col], min_spread=MIN_SPREAD_OF[col])
        if z[col] > z_limit:
            flagged.add(cause)
    if (_num(row.get("syn_retx")) or 0) > 0 or (_num(row.get("dns_retx")) or 0) > 0:
        flagged.add("loss")                      # a resent SYN or DNS query is loss evidence

    if not _dns_seen(row):
        dns_status = NO_EVIDENCE
    else:
        dns_status = "flagged" if "dns" in flagged else "ok"

    if not flagged:
        return {"cause": "healthy", "flagged": [], "z": z, "x": xs, "share": {},
                "dns": dns_status}

    costs = {cause: time_cost(cause, row) for cause in flagged}
    total = _num(row.get("total_s")) or sum(costs.values())
    share = {cause: (c / total if total else 0.0) for cause, c in costs.items()}
    order = sorted(share, key=share.get, reverse=True)
    return {"cause": order[0], "flagged": order, "z": z, "x": xs, "share": share,
            "dns": dns_status}
