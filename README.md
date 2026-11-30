# FlowLens
Finds the root cause of slow web visits from packet captures.
EE-353 Computer Networks, NUST SEECS. Muhammad Aizaz Wajid, Amna Mirza.

## Setup (Ubuntu / WSL)
    python3 -m venv ~/flenv && source ~/flenv/bin/activate
    pip install -r requirements.txt
    sudo apt install -y tcpdump tshark ethtool curl dnsutils

## Run
    sudo ./lab/lab_setup.sh                                  # create client + server
    sudo ./lab/run_one.sh test run001 dns high small         # one labelled capture
    sudo ./lab/run_batch.sh pilot 5 small                    # many captures
    python -m flowlens.run data/pilot                        # measure + B1 + FlowLens + scores
    python -m flowlens.evaluate data/pilot/measurements.csv # B1 vs FlowLens: F1, false alarms, McNemar

## Dashboard
    source ~/flenv/bin/activate
    streamlit run dashboard.py

Then open http://localhost:8501 in your Windows browser (WSL2 forwards localhost to Windows).
If that page does not load, run `hostname -I` in WSL and open `http://<first address>:8501` instead.

- Pick a capture from `data/` in the sidebar, or upload a `.pcap` file.
- For the main transaction, the page shows the FlowLens main cause, the ranked causes with their share of the time, and the B1 answer next to it.
- A stacked bar shows where the time went, and a table lists every transaction.
- When no DNS lookup was captured, the page says **DNS: not enough evidence** instead of treating DNS as fast.
- FlowLens learns "healthy" from the pilot set by default. You can choose another reference in the sidebar.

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
  (200 healthy captures in `data/exp1_ref`, recorded on 30 Nov; not used for tuning or testing)
- B1 limits (unchanged): DNS > **200 ms**, RTT > **100 ms**, server wait > **300 ms**, **any retransmission** (1 or more) is loss

## Folders
- flowlens/ : pcap reader, measurements, baseline B1, FlowLens (scorer.py)
- dashboard.py : Streamlit dashboard for one capture
- lab/      : lab setup, slow DNS / web servers, capture scripts
- report/   : reports
- results/  : graphs and tables
