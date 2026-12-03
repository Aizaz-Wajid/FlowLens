# FlowLens
Finds the root cause of slow web visits from packet captures.
EE-353 Computer Networks, NUST SEECS. Muhammad Aizaz Wajid, Amna Mirza.

## Setup (Ubuntu / WSL)
    python3 -m venv ~/flenv && source ~/flenv/bin/activate
    pip install -r requirements.txt
    sudo apt install -y tcpdump tshark ethtool curl dnsutils

## Lab
Three Linux network namespaces on one machine:

    cli (client 10.0.0.1)  <->  br (bridge, forwards only)  <->  srv (server 10.0.0.2)

The server namespace runs the lab DNS server (`lab/dns_server.py`) and web server (`lab/slow_http.py`).
Delay and loss are injected with `tc netem` in the bridge, on the port that sends server -> client traffic.
They are not injected on the server itself: netem loss on the sending host is reported back to its TCP,
which then resends at once as if nothing was lost (netem documentation, "Caveats").
Captures recorded before 1 Dec used netem on the server (`data/old_lab_*`) and are not used in the final results.

## Run
    sudo ./lab/lab_setup.sh                                  # create client, bridge and server
    sudo ./lab/run_one.sh test run001 dns high small         # one labelled capture
    sudo ./lab/run_batch.sh pilot 5 small                    # 5 healthy + 60 faulty captures
    sudo ./lab/run_healthy.sh exp1_ref 200                   # 200 healthy captures
    sudo ./lab/run_one.sh test pair01 dns+loss high+low large  # two problems: dns high, loss low
    sudo ./lab/run_one.sh test cache01 delay med large cached  # repeat visit: no DNS lookup
    python -m flowlens.run data/pilot                        # measure + B1 + FlowLens + scores
    python -m flowlens.evaluate data/pilot/measurements.csv # B1 vs FlowLens: F1, false alarms, McNemar
    scripts/final_eval.sh                                    # final: results/<exp>_measurements.csv -> results/final/
    scripts/final_eval.sh --dry-run                          # check it on the pilot -> results/final/dry_run/

## Final experiments: how to reproduce
Run from the repository folder, after `sudo ./lab/lab_setup.sh`.
FlowLens learns "healthy" only from `results/exp1_ref_measurements.csv`; no tested capture is used for that.

    sudo ./lab/run_healthy.sh exp1_test 200 small s1_      # Exp 1: 200 healthy; run 4 times at different
    sudo ./lab/run_healthy.sh exp1_test 200 small s2_      #        times of day (s1_ ... s4_) = 800 healthy
    sudo ./lab/run_batch.sh exp2 20 small                  # Exp 2: 20 healthy + 240 single-problem (4 x 3 x 20)
    sudo ./lab/run_pairs.sh exp3 10                        # Exp 3: 120 two-problem (6 pairs x 2 x 10)
    sudo ./lab/run_batch.sh exp4 5 large                   # Exp 4: 5 healthy + 60 single-problem, 5 MB download
    sudo ./lab/run_cached.sh exp4 5                        #        + 20 repeat visits with cached DNS

    for e in exp1_test exp2 exp3 exp4; do
      python -m flowlens.run data/$e --reference results/exp1_ref_measurements.csv
      cp data/$e/measurements.csv results/${e}_measurements.csv
    done
    scripts/final_eval.sh                                  # -> results/final/<exp>/ and results/final/summary.md

Expected output: one folder per experiment in `results/final/` (accuracy, F1, false alarms, McNemar, graphs)
and one table for all experiments in `results/final/summary.md`.
In Experiment 3 the answer file names both problems, main (high-severity) one first, e.g. `loss+dns`;
a diagnosis counts as correct when FlowLens names either of them.

## Dashboard
    source ~/flenv/bin/activate
    streamlit run dashboard.py

Then open http://localhost:8501 in your Windows browser (WSL2 forwards localhost to Windows).
If that page does not load, run `hostname -I` in WSL and open `http://<first address>:8501` instead.

- Pick a capture from `data/` in the sidebar, or upload a `.pcap` file.
- For the main transaction, the page shows the FlowLens main cause, the ranked causes with their share of the time, and the B1 answer next to it.
- A stacked bar shows where the time went, and a table lists every transaction.
- When no DNS lookup was captured, the page says **DNS: not enough evidence** instead of treating DNS as fast.
- FlowLens learns "healthy" from `results/exp1_ref_measurements.csv` by default. You can choose another reference in the sidebar.

## Learning "healthy" from a separate set (--reference)
FlowLens decides that something is slow by comparing it with healthy captures.
By default, it learns what "healthy" looks like from the healthy captures in the set it is testing.
That is fine for a quick check.
For a fair test, though, FlowLens should not learn from the captures it is being scored on.

With `--reference`, FlowLens learns only from the healthy captures in another `measurements.csv`.
Every capture in the tested set, including its healthy ones, is used only for testing.

    # learn "healthy" from the pilot set, test on data/test
    python -m flowlens.run data/test --reference results/pilot_measurements.csv
    python -m flowlens.evaluate data/test/measurements.csv --reference results/pilot_measurements.csv --out results/test

- `run.py` uses the reference when it writes the `fl` column.
- `evaluate.py` runs FlowLens again with the reference, instead of using the `fl` column in the CSV.
- The reference must be a different file from the tested set; otherwise the command stops with an error.
- If the reference has fewer than 5 healthy captures, FlowLens prints a warning and uses built-in healthy values instead.
- Without `--reference`, nothing changes: the pilot results stay as they are.

## Frozen limits for final experiments
These limits were chosen using only the pilot set (`results/pilot_measurements.csv`), and they stay fixed for the final experiments.
FlowLens learned "healthy" from the pilot set's 20 healthy captures.
It was scored on 79 captures (run0041 was left out: it is a loss capture in which no loss was seen).

| FlowLens z cut-off | Top-1 accuracy | False alarms on healthy |
|---|---|---|
| 2.5 | 77/79 = 97.5% | 0/20 |
| 3.0 | 77/79 = 97.5% | 0/20 |
| **3.5** | **77/79 = 97.5%** | **0/20** |
| 4.0 | 77/79 = 97.5% | 0/20 |

All four cut-offs flag exactly the same causes on every pilot capture.
The pilot set is far from any of them: the highest z-score on a healthy capture is 0.18, and every problem capture has a z-score above 10.
The two errors (run0030 and run0060: loss diagnosed as dns) do not depend on the cut-off.
On the pilot set, every cut-off from 2.5 to 4.0 gave the same accuracy (97.5%) and no false alarms, so we kept the standard value 3.5 [Iglewicz & Hoaglin].
It is also the value from the proposal and the default in `scorer.py`, `run.py` and the dashboard.

### Two fixes after Stage 2 (1 Dec)
The table above is from the Stage 2 code. Two fixes from the Stage 2 plan were then added:
- **A resent DNS query is loss evidence.** In run0030 and run0060 a DNS packet was lost, the client waited its 5 s timeout and asked again, so DNS looked slow. `measure.py` now counts resent DNS queries (`dns_retx`) and the time spent waiting to resend (`dns_retx_time_s`). FlowLens treats a resent DNS query like a resent SYN, and the waiting time counts as loss, not DNS.
- **DNS is checked against RTT.** In delay runs the DNS answer crosses the same delayed link, so DNS time grows too. FlowLens now scores DNS on the time beyond one RTT and beyond any resend wait (`dns_extra` in `scorer.py`), so a long path is not also blamed on DNS.

Pilot check after the fixes (z = 3.5, healthy learned from the pilot set): FlowLens 79/79 = 100%, B1 64/79 = 81.0%, no false alarms for either, and no delay capture flags DNS any more.
This only shows that the fixes work: the pilot set was used for tuning, so it is not a test result.

Reproduce (needs the pilot pcaps in `data/pilot`):

    python -m flowlens.run data/pilot
    python -m flowlens.evaluate data/pilot/measurements.csv --out results/check

`results/pilot/` and `results/pilot_measurements.csv` are kept unchanged as the Stage 2 results.

Frozen values:
- FlowLens z cut-off: **z = 3.5** (a measurement is flagged when z > 3.5)
- Minimum spreads: **5 ms** for times, **1 packet** for `retx_count`
- A resent SYN or a resent DNS query always counts as loss evidence
- DNS is scored after taking off one RTT and any resend wait
- Fewer than 5 healthy reference values: FlowLens uses the built-in healthy values
- Healthy reference for the final experiments: `--reference results/exp1_ref_measurements.csv`
  (200 healthy captures in `data/exp1_ref`, recorded with the bridge lab; not used for tuning or testing)
- B1 limits (unchanged): DNS > **200 ms**, RTT > **100 ms**, server wait > **300 ms**, **any retransmission** (1 or more) is loss

## Data quality rules
These captures are left out of the scores, for both methods, by `run.py`, `evaluate.py` and `plots.py`:
- **No loss seen:** a loss capture with 0 retransmissions and 0 SYN resends. Loss was switched on, but no packet happened to be dropped, so there is nothing to find.
- **Clock jump:** the packets' total time is more than 50 ms longer than curl's own total time (`clock_jump` in `scorer.py`).
  tcpdump stamps packets with the wall clock, which WSL2 sometimes moves forward when it syncs with Windows.
  curl uses a clock that never jumps, and its times include its own overhead, so the packets can never honestly take longer than curl says.
  Example: in an old capture (run0092) the packets showed 935 ms of DNS while curl measured 155 ms.

The evaluator prints every left-out capture with its reason.

## Folders
- flowlens/ : pcap reader, measurements, baseline B1, FlowLens (scorer.py)
- dashboard.py : Streamlit dashboard for one capture
- lab/      : lab setup, slow DNS / web servers, capture scripts
- report/   : reports
- results/  : graphs and tables
