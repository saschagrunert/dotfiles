"""Behavioral checks for status scripts, without desktop services or network access."""

import json
import os
import re
import select
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
from datetime import UTC, datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class StatusTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="dotfiles-status-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.scripts = self.root / "waybar"
        shutil.copytree(ROOT / "waybar", self.scripts)
        # Skip the waits between samples, like the sleep stub below does for
        # commands. test_pause_waits_without_sleep covers the real one.
        with (self.scripts / "tooltip.sh").open("a") as tooltip:
            tooltip.write("\npause() { :; }\n")
        self.bin = self.root / "bin"
        self.bin.mkdir()
        # Output read past the last line of each running process.
        self.pending = {}
        self.runtime = self.root / "runtime"
        self.runtime.mkdir()
        self.cache = self.root / "cache"
        self.credentials = self.root / "credentials"
        self.hwmon = self.root / "hwmon"
        self.hwmon.mkdir()
        self.net = self.root / "net"
        self.net.mkdir()
        self.wireless = self.root / "wireless"
        self.env = os.environ | {
            "PATH": str(self.bin) + os.pathsep + os.environ["PATH"],
            "XDG_RUNTIME_DIR": str(self.runtime),
            "XDG_CACHE_HOME": str(self.cache),
            "CLAUDE_CONFIG_DIR": str(self.credentials),
            "XDG_STATE_HOME": str(self.root / "state"),
            "HWMON_ROOT": str(self.hwmon),
            "RAPL_ROOT": str(self.root / "rapl"),
            "NET_ROOT": str(self.net),
            "WIRELESS_STATS": str(self.wireless),
            "NIX_UPDATES_FLAKE": str(self.root),
            "NIX_UPDATES_HOST": "test",
            "NIX_UPDATES_TIMEOUT": "1",
        }
        (self.root / "flake.lock").write_text("{}")
        self.command("sleep", "exit 0")
        self.command("ip", "exit 1")
        self.command("nmcli", "exit 1")
        self.command("nm-online", "exit 2")
        self.command("nix", "exit 1")
        self.command("curl", "exit 1")

    def command(self, name, body):
        path = self.bin / name
        path.write_text("#!/usr/bin/env bash\nset -eu\n" + body + "\n")
        path.chmod(0o755)

    def run_script(self, name, scenario=None, args=("--once",)):
        path = self.scripts / name
        if scenario is not None:
            # Start from the original, so scenarios do not pile up.
            source = (ROOT / "waybar" / name).read_text()
            source = source.removesuffix('run emit "${1:-}"\n')
            path.write_text(source + "\n" + scenario + "\n")
        return subprocess.run(
            ["bash", str(path), *args],
            env=self.env,
            capture_output=True,
            text=True,
            check=True,
            timeout=10,
        ).stdout

    def payload(self, name, scenario=None):
        data = json.loads(self.run_script(name, scenario))
        self.assertIsInstance(data["text"], str)
        return data

    def test_missing_sensors_are_unavailable(self):
        for name in ("temps", "power", "fans", "gpu"):
            with self.subTest(name=name):
                data = self.payload(name)
                self.assertIn("N/A", data["text"])
                self.assertIn("N/A", data["tooltip"])
                self.assertNotEqual(data.get("class"), "critical")

    def test_zero_temperature_and_stopped_fan_are_real_readings(self):
        cpu = self.hwmon / "hwmon0"
        cpu.mkdir()
        (cpu / "name").write_text("k10temp\n")
        (cpu / "temp1_input").write_text("0\n")
        self.assertIn("0°C", self.payload("temps")["tooltip"])
        gpu = self.hwmon / "hwmon1"
        gpu.mkdir()
        (gpu / "name").write_text("amdgpu\n")
        (gpu / "fan1_input").write_text("0\n")
        self.assertIn("0 RPM", self.payload("fans")["tooltip"])

    def gpu_fixture(self):
        gpu = self.hwmon / "hwmon0"
        (gpu / "device").mkdir(parents=True)
        for name, value in {
            "name": "amdgpu",
            "fan1_input": "0",
            "power1_average": "150900000",
            "power1_cap": "262900000",
        }.items():
            (gpu / name).write_text(value + "\n")
        return gpu

    def test_gpu_power_and_cap_are_rounded(self):
        self.gpu_fixture()
        data = self.payload(
            "power",
            """percent() { printf '%s %s\\n' "$1" "$2" >>"$XDG_RUNTIME_DIR/limits"; echo 0; }
emit""",
        )
        self.assertRegex(data["text"], r"\b151 W")
        self.assertIn("151 263", (self.runtime / "limits").read_text().splitlines())

    def test_power_rows_fill_tooltip_width(self):
        rows = self.run_script(
            "power",
            """for value in 0 41 151; do
    row 'CPU  ' "$value" 162
    printf '\\n'
    row 'GPU  ' "$value" 263
    printf '\\n'
done""",
        ).splitlines()
        self.assertEqual(len(rows), 6)
        for row in rows:
            self.assertEqual(len(re.sub("<[^>]*>", "", row)), 49)

    def test_first_gpu_sample_reports_process_load(self):
        self.gpu_fixture()
        script = self.scripts / "gpu"
        source = script.read_text()
        source = source.replace(
            "\nselect_gpu\nclients=$(sample_clients)",
            """
sample_clients() {
    local count=0
    [ ! -f "$XDG_RUNTIME_DIR/samples" ] || read -r count <"$XDG_RUNTIME_DIR/samples"
    count=$((count + 1))
    echo "$count" >"$XDG_RUNTIME_DIR/samples"
    printf '123\\t7\\t%d\\t1024\\tfixture\\n' "$((count * 1000000000))"
}
sample_time() { local count; read -r count <"$XDG_RUNTIME_DIR/samples"; echo "$((count * 1000000))"; }
select_gpu
clients=$(sample_clients)""",
        )
        script.write_text(source)
        plain = re.sub("<[^>]*>", "", self.payload("gpu")["tooltip"])
        self.assertRegex(plain, r"123\s+100%\s+\S+\s+fixture")

    def test_gpu_discovery_is_cached_until_device_disappears(self):
        self.gpu_fixture()
        readlink = shutil.which("readlink")
        self.command(
            "readlink",
            f'echo lookup >>"$XDG_RUNTIME_DIR/lookups"; exec "{readlink}" "$@"',
        )
        self.run_script(
            "gpu",
            """emit >/dev/null
emit >/dev/null
[[ $(wc -l <"$XDG_RUNTIME_DIR/lookups") == 1 ]]
mv "$HWMON_ROOT/hwmon0" "$HWMON_ROOT/offline"
emit >/dev/null
mv "$HWMON_ROOT/offline" "$HWMON_ROOT/hwmon1"
emit >/dev/null
[[ $(wc -l <"$XDG_RUNTIME_DIR/lookups") == 2 ]]""",
        )

    def test_fan_columns_keep_fixed_widths(self):
        gpu = self.gpu_fixture()
        (gpu / "pwm1").write_text("0\n")
        board = self.hwmon / "hwmon1"
        board.mkdir()
        for name, value in {
            "name": "nct6799",
            "fan2_input": "1200",
            "pwm2": "115",
        }.items():
            (board / name).write_text(value + "\n")
        plain = re.sub("<[^>]*>", "", self.payload("fans")["tooltip"])
        rows = [line for line in plain.splitlines() if "RPM" in line]
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[0].index("RPM"), rows[1].index("RPM"))
        self.assertEqual(rows[0].index("%"), rows[1].index("%"))

    def test_ipv6_only_connection_is_connected(self):
        self.command(
            "ip",
            """if [[ $* == *"route show default"* ]]; then
    if [[ $* == *-4* ]]; then echo '[]'; else
        echo '[{"dev":"test0","gateway":"fe80::1","metric":100}]'
    fi
else
    echo '[{"addr_info":[{"family":"inet6","scope":"global","local":"2001:db8::2","prefixlen":64}]}]'
fi""",
        )
        data = self.payload(
            "network",
            """counters() { new_rx=1000; new_tx=2000; }
vpns() { :; }
emit""",
        )
        self.assertNotEqual(data["class"], "disconnected")
        self.assertIn("2001:db8::2/64", data["tooltip"])
        self.assertIn("fe80::1", data["tooltip"])

    def test_route_uses_lowest_metric(self):
        self.command(
            "ip",
            """echo '[{"dev":"slow","metric":200},{"dev":"fast","metric":10,"gateway":"192.0.2.1"}]'""",
        )
        self.assertEqual(
            self.run_script("network", "default_route").strip(), "fast 192.0.2.1"
        )

    def test_multipath_default_is_connected(self):
        self.command(
            "ip",
            """echo '[{"metric":10,"nexthops":[{"dev":"uplink","gateway":"192.0.2.1"}]}]'""",
        )
        self.assertEqual(
            self.run_script("network", "default_route").strip(), "uplink 192.0.2.1"
        )

    def test_non_unicast_defaults_are_ignored(self):
        self.command(
            "ip",
            """echo '[{"type":"blackhole","dev":"blocked","metric":0},
{"type":"unreachable","dev":"rejected","metric":1},
{"dev":"uplink","gateway":"192.0.2.1","metric":10}]'""",
        )
        self.assertEqual(
            self.run_script("network", "default_route").strip(), "uplink 192.0.2.1"
        )

    def test_interface_disappearance_does_not_abort(self):
        data = self.payload(
            "network",
            """default_route() { echo 'gone0 192.0.2.1'; }
emit""",
        )
        self.assertIn("unavailable", data["tooltip"])

    def test_disconnected_bar_text_stays_lowercase(self):
        data = self.payload("network")
        self.assertTrue(data["text"].endswith(" disconnected"))
        self.assertEqual(data["tooltip"], "Disconnected")

    def test_network_counter_reset_clears_history(self):
        data = self.payload(
            "network",
            """default_route() { echo 'test0 192.0.2.1'; }
counters() { new_rx=10; new_tx=20; }
vpns() { :; }
iface=test0 rx=100000 tx=200000 time=1
down_history=(99999) up_history=(99999)
emit
[[ ${down_history[*]} == 0 && ${up_history[*]} == 0 ]]""",
        )
        self.assertNotIn("-", data["text"])

    def test_disk_counter_reset_clears_history(self):
        self.payload(
            "disk",
            """sample_disks() { read_bytes=10; write_bytes=20; }
filesystems() { printf '1\\t1000000\\t10000\\t990000\\text4\\t/\\n'; }
read_bytes=100000 write_bytes=200000 time=1
read_history=(99999) write_history=(99999)
emit
[[ ${read_history[*]} == 0 && ${write_history[*]} == 0 ]]""",
        )

    def test_claude_ignores_malformed_cache(self):
        state = self.runtime / "waybar"
        state.mkdir()
        (state / "claude.state.json").write_text('{"limits":[')
        self.assertIn("no credentials", self.payload("claude")["tooltip"])
        json.loads((state / "claude.state.json").read_text())

    def test_claude_does_not_execute_legacy_cache(self):
        state = self.runtime / "waybar"
        state.mkdir()
        marker = self.root / "executed"
        (state / "claude.state").write_text(f"touch '{marker}'\n")
        self.payload("claude")
        self.assertFalse(marker.exists())

    def test_claude_ignores_invalid_snapshot_fields(self):
        state = self.runtime / "waybar"
        state.mkdir()
        (state / "claude.state.json").write_text(
            json.dumps({"limits": ["invalid"], "fetched": "not a timestamp"})
        )
        self.assertIn("no credentials", self.payload("claude")["tooltip"])

    def test_claude_finds_credentials_created_after_startup(self):
        self.command(
            "curl",
            """cat <<'JSON'
{"limits":[{"kind":"weekly_all","percent":25,"resets_at":"2099-01-01T00:00:00Z","is_active":true}]}
200
JSON""",
        )
        data = self.payload(
            "claude",
            """emit >/dev/null
mkdir -p "$CLAUDE_CONFIG_DIR"
printf '{"claudeAiOauth":{"accessToken":"test","expiresAt":9999999999999}}' >"$credentials"
emit""",
        )
        self.assertIn("25%", data["text"])
        self.assertNotIn("No data", data["tooltip"])
        # A second process restores the snapshot without fetching again.
        self.command("curl", "exit 1")
        again = json.loads(
            subprocess.run(
                ["bash", str(self.scripts / "claude")],
                env=self.env,
                capture_output=True,
                text=True,
                check=True,
                timeout=10,
            ).stdout
        )
        self.assertIn("25%", again["text"])
        self.assertNotIn("request failed", again["tooltip"])

    def test_claude_restores_error_snapshot(self):
        state = self.runtime / "waybar"
        state.mkdir()
        now = int(time.time())
        (state / "claude.state.json").write_text(
            json.dumps(
                {
                    "limits": ["Week\u001f25\u001f0\u001ffalse"],
                    "breakdown": "",
                    "error": "offline",
                    "fetched": now,
                    "updated": now - 60,
                    "wait": 300,
                }
            )
        )
        data = self.payload("claude")
        self.assertIn("25%", data["text"])
        self.assertIn("offline", data["tooltip"])

    def test_missing_credentials_do_not_rewrite_state_every_sample(self):
        self.payload(
            "claude",
            """emit >/dev/null
before=$(stat -c '%i:%y' "$state")
emit
[[ $(stat -c '%i:%y' "$state") == "$before" ]]""",
        )

    def test_failed_update_preserves_result_and_reports_staleness(self):
        cache = self.cache / "waybar"
        cache.mkdir(parents=True)
        previous = {"text": "3", "tooltip": "Three updates", "class": "kernel"}
        (cache / "nix-updates.json").write_text(json.dumps(previous))
        data = json.loads(self.run_script("nix-updates", args=("--force",)))
        self.assertEqual(data["text"], "3")
        self.assertIn("stale", data["class"])
        self.assertIn("Updated ", data["tooltip"])
        self.assertIn("failed", data["tooltip"])
        self.assertEqual(json.loads((cache / "nix-updates.json").read_text()), previous)

    def test_update_failure_without_history_is_visible(self):
        data = json.loads(self.run_script("nix-updates", args=("--force",)))
        self.assertTrue(data["text"])
        self.assertIn("No successful check", data["tooltip"])
        self.assertIn("failed", data["tooltip"])

    def test_update_timeout_is_bounded(self):
        self.command("nix", "while true; do read -r _ || true; done")
        data = json.loads(self.run_script("nix-updates", args=("--force",)))
        self.assertIn("timed out", data["tooltip"])

    def test_update_failure_retries_then_clears_error(self):
        self.run_script("nix-updates", args=("--force",))
        self.command(
            "nix",
            """if [[ $1 == eval ]]; then echo '{"kernel":{},"base":{},"system":{},"user":{}}'; fi""",
        )
        data = json.loads(self.run_script("nix-updates", args=()))
        self.assertEqual(data, {"text": ""})
        self.assertFalse((self.cache / "waybar/nix-updates-error.json").exists())

    def test_failed_forced_refresh_does_not_expire_valid_cache(self):
        cache = self.cache / "waybar"
        cache.mkdir(parents=True)
        (cache / "nix-updates.json").write_text('{"text":"3"}')
        self.run_script("nix-updates", args=("--force",))
        self.command("nix", 'touch "$XDG_RUNTIME_DIR/unexpected-nix"; exit 1')
        for _ in range(3):
            data = json.loads(self.run_script("nix-updates", args=()))
            self.assertEqual(data["text"], "3")
            self.assertIn("failed", data["tooltip"])
        self.assertFalse((self.runtime / "unexpected-nix").exists())

    def record_online_wait(self):
        self.command("nm-online", 'echo "$*" >"$XDG_RUNTIME_DIR/nm-online"; exit 1')
        # Record whether the wait happened before the first fetch.
        self.command(
            "nix",
            'cp "$XDG_RUNTIME_DIR/nm-online" "$XDG_RUNTIME_DIR/nix" 2>/dev/null || true; exit 1',
        )

    def test_update_waits_for_network(self):
        self.record_online_wait()
        data = json.loads(self.run_script("nix-updates", args=()))
        self.assertIn("failed", data["tooltip"])
        self.assertEqual((self.runtime / "nix").read_text().strip(), "-q -t 60")

    def test_forced_update_does_not_wait_for_network(self):
        self.record_online_wait()
        self.run_script("nix-updates", args=("--force",))
        self.assertFalse((self.runtime / "nm-online").exists())

    def test_update_timeout_defaults_to_ten_minutes(self):
        self.env.pop("NIX_UPDATES_TIMEOUT")
        self.command(
            "timeout",
            'echo "$2" >"$XDG_RUNTIME_DIR/deadline"; shift 2; exec "$@"',
        )
        self.run_script("nix-updates", args=("--force",))
        self.assertEqual((self.runtime / "deadline").read_text().strip(), "600")

    def test_shared_restarts_failed_producer(self):
        # Keep actual timed waits for this supervision test.
        (self.bin / "sleep").unlink()
        producer = self.scripts / "fixture"
        producer.write_text(
            """#!/usr/bin/env bash
count_file=$XDG_RUNTIME_DIR/count
count=0
[ ! -f "$count_file" ] || read -r count <"$count_file"
count=$((count + 1))
echo "$count" >"$count_file"
if [ "$count" -gt 1 ]; then
    sleep 30 &
    echo "$!" >"$XDG_RUNTIME_DIR/child"
fi
printf '{"text":"%s"}\\n' "$count"
[ "$count" -eq 1 ] || wait
exit 1
"""
        )
        producer.chmod(0o755)
        process = subprocess.Popen(
            ["bash", str(self.scripts / "shared"), "fixture"],
            env=self.env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            start_new_session=True,
        )
        try:
            results = []
            for _ in range(2):
                self.assertTrue(select.select([process.stdout], [], [], 5)[0])
                results.append(json.loads(process.stdout.readline())["text"])
            self.assertEqual(results, ["1", "2"])
            os.killpg(process.pid, signal.SIGTERM)
            process.wait(timeout=5)
            child = (self.runtime / "child").read_text().strip()
            deadline = time.monotonic() + 2
            while time.monotonic() < deadline:
                stat = Path(f"/proc/{child}/stat")
                if not stat.exists() or stat.read_text().split()[2] == "Z":
                    break
                time.sleep(0.01)
            else:
                self.fail("Stopping the wrapper left the producer's child running")
            with (self.runtime / "waybar/fixture.lock").open("w") as lock:
                subprocess.run(
                    ["flock", "-n", str(lock.fileno())],
                    pass_fds=(lock.fileno(),),
                    check=True,
                )
        finally:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            process.stdout.close()
            process.stderr.close()

    def test_shared_stops_producer_after_wrapper_is_killed(self):
        (self.bin / "sleep").unlink()
        producer = self.scripts / "fixture"
        producer.write_text(
            """#!/usr/bin/env bash
sleep 30 &
echo "$!" >"$XDG_RUNTIME_DIR/child"
printf '{"text":"ready"}\\n'
wait
"""
        )
        producer.chmod(0o755)
        for kill_group in (False, True):
            with self.subTest(kill_group=kill_group):
                process = subprocess.Popen(
                    ["bash", str(self.scripts / "shared"), "fixture"],
                    env=self.env,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    start_new_session=True,
                )
                child = None
                try:
                    self.assertTrue(select.select([process.stdout], [], [], 5)[0])
                    self.assertEqual(
                        json.loads(process.stdout.readline())["text"], "ready"
                    )
                    child = int((self.runtime / "child").read_text())
                    if kill_group:
                        os.killpg(process.pid, signal.SIGKILL)
                    else:
                        process.kill()
                    process.wait(timeout=5)
                    deadline = time.monotonic() + 3
                    while time.monotonic() < deadline:
                        stat = Path(f"/proc/{child}/stat")
                        if not stat.exists() or stat.read_text().split()[2] == "Z":
                            break
                        time.sleep(0.01)
                    else:
                        self.fail("SIGKILL left the producer's child running")
                finally:
                    if process.poll() is None:
                        os.killpg(process.pid, signal.SIGKILL)
                        process.wait()
                    if child:
                        try:
                            os.kill(child, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                    process.stdout.close()
                    process.stderr.close()

    def read_line(self, process, timeout):
        """Read one line of a running process within timeout seconds."""
        buffer = self.pending.get(process.pid, b"")
        deadline = time.monotonic() + timeout
        while b"\n" not in buffer:
            left = deadline - time.monotonic()
            if left <= 0 or not select.select([process.stdout], [], [], left)[0]:
                self.fail("No line from the process in time")
            chunk = os.read(process.stdout.fileno(), 4096)
            if not chunk:
                self.fail("The process closed its output")
            buffer += chunk
        line, buffer = buffer.split(b"\n", 1)
        self.pending[process.pid] = buffer
        return line.decode()

    def start(self, *args):
        process = subprocess.Popen(
            ["bash", *map(str, args)],
            env=self.env,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )

        def stop():
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            process.stdout.close()

        self.addCleanup(stop)
        return process

    @staticmethod
    def kill_group(group):
        try:
            os.killpg(group, signal.SIGKILL)
        except ProcessLookupError:
            pass

    @staticmethod
    def gone(pid):
        """Whether process pid has exited, as a zombie or reaped."""
        try:
            stat = Path(f"/proc/{pid}/stat").read_text()
        except FileNotFoundError:
            return True
        return stat.rsplit(")", 1)[1].split()[0] == "Z"

    def wait_gone(self, pid, timeout=5):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.gone(pid):
                return
            time.sleep(0.01)
        self.fail(f"Process {pid} is still running")

    def test_shared_follower_takes_over(self):
        (self.bin / "sleep").unlink()
        producer = self.scripts / "fixture"
        producer.write_text(
            """#!/usr/bin/env bash
n=0
while true; do
    n=$((n + 1))
    printf '{"text":"%s %s"}\\n' "$$" "$n"
    sleep 0.2
done
"""
        )
        producer.chmod(0o755)
        leader = self.start(self.scripts / "shared", "fixture")
        first = json.loads(self.read_line(leader, 5))["text"].split()[0]
        follower = self.start(self.scripts / "shared", "fixture")
        # The follower shows what the leader's producer publishes.
        self.assertEqual(
            json.loads(self.read_line(follower, 5))["text"].split()[0], first
        )
        os.killpg(leader.pid, signal.SIGTERM)
        leader.wait(timeout=5)
        self.wait_gone(int(first))
        # It takes the lock within its five second poll and runs its own.
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            owner = json.loads(self.read_line(follower, 10))["text"].split()[0]
            if owner != first:
                break
        else:
            self.fail("The follower did not take over")
        self.assertTrue(Path(f"/proc/{owner}").exists())

    def test_pause_waits_without_sleep(self):
        self.command("sleep", 'touch "$XDG_RUNTIME_DIR/slept"')
        started = time.monotonic()
        subprocess.run(
            [
                "bash",
                "-c",
                '. "$1"; pause 0.2; pause 0.2; pause 0.2',
                "-",
                ROOT / "waybar/tooltip.sh",
            ],
            env=self.env,
            check=True,
            timeout=10,
        )
        self.assertGreaterEqual(time.monotonic() - started, 0.6)
        self.assertFalse((self.runtime / "slept").exists())

    def test_proc_scripts_emit_json(self):
        # These need nothing but /proc and /sys, so they work without sensors.
        for name in ("cpu", "memory", "disk"):
            with self.subTest(name=name):
                data = self.payload(name)
                self.assertIn("%", data["text"])
                self.assertIn(data["class"], ("", "warning", "critical"))
                self.assertIn(
                    "Processes" if name != "disk" else "Filesystems", data["tooltip"]
                )

    def test_scripts_run_by_name_from_their_directory(self):
        for name in ("cpu", "memory", "disk", "temps", "fans", "power", "gpu"):
            with self.subTest(name=name):
                out = subprocess.run(
                    ["bash", name, "--once"],
                    cwd=self.scripts,
                    env=self.env,
                    capture_output=True,
                    text=True,
                    check=True,
                    timeout=10,
                ).stdout
                self.assertIsInstance(json.loads(out)["text"], str)

    def test_cpu_escapes_process_names(self):
        busy = subprocess.Popen(
            [
                "bash",
                "-c",
                """printf 'x"y\\\\z<&>\\001t' >/proc/self/comm; while :; do :; done""",
            ]
        )
        self.addCleanup(busy.wait)
        self.addCleanup(busy.kill)
        deadline = time.monotonic() + 5
        while Path(f"/proc/{busy.pid}/comm").read_bytes() != b'x"y\\z<&>\x01t\n':
            self.assertLess(time.monotonic(), deadline, "comm was not set")
            time.sleep(0.01)
        data = self.payload(
            "cpu",
            """read -r -t 1 <> <(:) || true
emit""",
        )
        self.assertRegex(data["tooltip"], rf"\b{busy.pid}\b.*xyz&lt;&amp;&gt;t")

    def test_failed_unit_logs_are_escaped(self):
        self.command(
            "systemctl",
            """[[ $* == *--user* ]] || echo 'bad\\x2dunit.service loaded failed failed Bad'""",
        )
        self.command(
            "journalctl",
            r"""printf '%s\n' 'bad\x2dunit.service: Main process exited' \
    $'say "hi" \\ <b>&amp;</b>\ttab\x01end'""",
        )
        data = json.loads(self.run_script("failed-units", args=()))
        self.assertEqual(data["text"].split("</span>")[1], " 1 failed")
        self.assertNotIn("class", data)
        self.assertIn("System: bad\\x2dunit.service", data["tooltip"])
        self.assertIn(">Main process exited<", data["tooltip"])
        self.assertIn(
            '>say "hi" \\ &lt;b&gt;&amp;amp;&lt;/b&gt; tabend<', data["tooltip"]
        )

    def test_update_check_stops_with_its_caller(self):
        # nix takes a moment to stop, which the script has to wait for.
        self.command(
            "nix",
            """echo "$$" >"$XDG_RUNTIME_DIR/nix.pid"
exec 3<> <(:)
trap 'read -r -t 0.5 -u 3 _ || true; exit 1' TERM
read -r -t 30 -u 3 _ || true""",
        )
        self.env["NIX_UPDATES_TIMEOUT"] = "60"
        for sig in (signal.SIGTERM, signal.SIGKILL):
            with self.subTest(signal=sig.name):
                pidfile = self.runtime / "nix.pid"
                pidfile.unlink(missing_ok=True)
                process = self.start(self.scripts / "nix-updates", "--force")
                deadline = time.monotonic() + 5
                while not pidfile.exists() or not pidfile.read_text().strip():
                    self.assertLess(time.monotonic(), deadline, "nix did not start")
                    time.sleep(0.01)
                nix = int(pidfile.read_text())
                # timeout's own group, so a failure leaves nothing behind.
                group = os.getpgid(nix)
                self.addCleanup(self.kill_group, group)
                # Only the script itself is signaled, not its process group.
                process.send_signal(sig)
                process.wait(timeout=10)
                if sig == signal.SIGTERM:
                    # The trap waits for nix, the parent-death signal alone
                    # would only be on its way, and the result file is gone.
                    self.assertTrue(self.gone(nix), "nix outlived the update check")
                    self.assertEqual(process.returncode, 1)
                    self.assertEqual(
                        list((self.cache / "waybar").glob("nix-updates.??????")), []
                    )
                self.wait_gone(nix)

    def budget(self, reset, now, pct=30):
        """Run budget in Europe/Berlin, with UTC times like 2026-10-29T22:30."""

        def epoch(text):
            return int(datetime.fromisoformat(text).replace(tzinfo=UTC).timestamp())

        # A POSIX rule for Europe/Berlin, which needs no time zone database.
        self.env["TZ"] = "CET-1CEST,M3.5.0,M10.5.0/3"
        out = self.run_script(
            "claude",
            f"""budget {pct} {epoch(reset)} {epoch(now)}
echo "$days $dayno $used ${{day:--}} $balance\"""",
        )
        return tuple(out.split())

    def test_claude_budget_shares_the_week(self):
        # The week resets on Thursday at 23:30 local time, around the end of
        # daylight saving time on Sunday, October 25th. The walk back from
        # noon keeps the last reset on Thursday, an hour more than seven days
        # earlier in UTC.
        reset = "2026-10-29T22:30"
        for now, expected in {
            # The evening of the last reset counts as the first working day.
            "2026-10-22T21:45": ("5", "1", "150", "150", "0"),
            "2026-10-23T10:00": ("5", "1", "150", "150", "0"),
            # Days off overdraw what the working days before left.
            "2026-10-24T10:00": ("5", "0", "50", "-", "-50"),
            "2026-10-25T11:00": ("5", "0", "50", "-", "-50"),
            "2026-10-26T08:00": ("5", "2", "50", "50", "0"),
            # The last day is ahead by the shares the week did not use.
            "2026-10-29T21:00": ("5", "5", "-250", "0", "250"),
        }.items():
            with self.subTest(now=now):
                self.assertEqual(self.budget(reset, now), expected)

    def test_claude_budget_across_daylight_saving_start(self):
        # The week resets on Friday at 00:30 local time, and daylight saving
        # time starts on Sunday, March 29th. Walking back whole days from the
        # reset would end on the Thursday before 23:30 and count six working
        # days.
        reset = "2026-04-02T22:30"
        for now, expected in {
            # The day of the last reset shares the first day's share.
            "2026-03-27T11:00": ("5", "1", "150", "150", "0"),
            "2026-03-29T10:00": ("5", "0", "150", "-", "-150"),
            "2026-03-30T07:00": ("5", "1", "150", "150", "0"),
            "2026-04-02T10:00": ("5", "4", "-150", "0", "150"),
            "2026-04-02T22:15": ("5", "5", "-250", "0", "250"),
        }.items():
            with self.subTest(now=now):
                self.assertEqual(self.budget(reset, now), expected)

    def test_claude_budget_starting_on_a_day_off(self):
        # A week resetting on Saturday leaves its evening as a day off.
        reset = "2026-12-19T12:00"
        self.assertEqual(
            self.budget(reset, "2026-12-12T20:00"), ("5", "0", "150", "-", "-150")
        )
        self.assertEqual(
            self.budget(reset, "2026-12-14T09:00"), ("5", "1", "150", "150", "0")
        )

    def test_temperature_limits_come_from_sysfs(self):
        gpu = self.gpu_fixture()
        nvme = self.hwmon / "hwmon1"
        nvme.mkdir()
        (nvme / "name").write_text("nvme\n")

        def temps(**values):
            for path, value in values.items():
                directory, name = path.split("_", 1)
                target = (gpu if directory == "gpu" else nvme) / name
                if value is None:
                    target.unlink(missing_ok=True)
                else:
                    target.write_text(f"{value}\n")
            return self.payload("temps").get("class")

        # Crit is 110 for the edge and hotspot and 108 for VRAM.
        self.assertEqual(
            temps(
                gpu_temp1_input=60000,
                gpu_temp1_crit=110000,
                gpu_temp2_input=95000,
                gpu_temp2_crit=110000,
                gpu_temp3_input=80000,
                gpu_temp3_crit=108000,
                nvme_temp1_input=40000,
                nvme_temp1_crit=79850,
            ),
            "",
        )
        # The hotspot and VRAM count, ten degrees below crit is a warning.
        self.assertEqual(temps(gpu_temp2_input=100000), "warning")
        self.assertEqual(
            temps(gpu_temp2_input=60000, gpu_temp3_input=108000), "critical"
        )
        # An edge of 95 was critical with the fixed 90, but not against 110.
        self.assertEqual(temps(gpu_temp3_input=60000, gpu_temp1_input=95000), "")
        self.assertEqual(
            temps(gpu_temp1_input=40000, nvme_temp1_input=72000), "warning"
        )
        # Without crit in sysfs, or an implausible one, the defaults apply.
        self.assertEqual(temps(nvme_temp1_crit=None), "critical")
        self.assertEqual(temps(nvme_temp1_crit=0, nvme_temp1_input=65000), "warning")
        self.assertEqual(
            temps(gpu_temp1_crit=-273150, gpu_temp1_input=91000), "critical"
        )

    def test_temperature_warnings(self):
        gpu = self.gpu_fixture()
        nvme = self.hwmon / "hwmon1"
        nvme.mkdir()
        for path, value in {
            gpu / "temp1_input": 50000,
            gpu / "temp2_input": 95000,
            gpu / "temp3_input": 60000,
            gpu / "temp3_crit": 100000,
            nvme / "name": "nvme",
            nvme / "temp1_input": 73000,
            nvme / "temp1_crit": 79850,
            nvme / "temp1_max": 74850,
        }.items():
            path.write_text(f"{value}\n")

        def last_row(data):
            return data["tooltip"].removesuffix("</span>").rsplit("\n", 1)[1]

        # Without crit in sysfs the hotspot takes the junction limit, so 95 is
        # fine, and NVMe drives warn from their own warning temperature.
        data = self.payload("temps")
        self.assertEqual(data["class"], "")
        plain = re.sub("<[^>]*>", "", last_row(data))
        self.assertEqual(plain, "CCD N/A  GPU hotspot 95°C  VRAM 60°C")
        (nvme / "temp1_input").write_text("74000\n")
        self.assertEqual(self.payload("temps")["class"], "warning")
        (nvme / "temp1_input").write_text("40000\n")
        # A hotspot or VRAM raising the class shows in its color.
        (gpu / "temp2_input").write_text("100000\n")
        data = self.payload("temps")
        self.assertEqual(data["class"], "warning")
        self.assertIn("<span color='#ffb86c'>100°C</span>", last_row(data))
        (gpu / "temp3_input").write_text("100000\n")
        data = self.payload("temps")
        self.assertEqual(data["class"], "critical")
        self.assertIn("<span color='#ff5555'>100°C</span>", last_row(data))
        self.assertEqual(
            re.sub("<[^>]*>", "", last_row(data)),
            "CCD N/A  GPU hotspot 100°C  VRAM 100°C",
        )

    def test_temperature_limits_are_read_once(self):
        gpu = self.gpu_fixture()
        for name, value in {"temp1_input": 90000, "temp1_crit": 110000}.items():
            (gpu / name).write_text(f"{value}\n")
        out = self.run_script(
            "temps",
            """emit
echo 90000 >"$HWMON_ROOT/hwmon0/temp1_crit"
emit
mv "$HWMON_ROOT/hwmon0" "$HWMON_ROOT/hwmon1"
emit""",
        )
        self.assertEqual(
            [json.loads(line)["class"] for line in out.splitlines()],
            ["", "", "critical"],
        )

    def test_temperatures_follow_reused_hwmon_numbers(self):
        gpu = self.gpu_fixture()
        (gpu / "temp1_input").write_text("55000\n")
        nvme = self.hwmon / "hwmon1"
        nvme.mkdir()
        (nvme / "name").write_text("nvme\n")
        (nvme / "temp1_input").write_text("85000\n")
        # The drivers reload and register their hwmons in the other order.
        out = self.run_script(
            "temps",
            """emit
mv "$HWMON_ROOT/hwmon0" "$HWMON_ROOT/swap"
mv "$HWMON_ROOT/hwmon1" "$HWMON_ROOT/hwmon0"
mv "$HWMON_ROOT/swap" "$HWMON_ROOT/hwmon1"
emit""",
        )
        texts = [
            re.sub(r"<[^>]*>", "", json.loads(line)["text"]).split()
            for line in out.splitlines()
        ]
        self.assertEqual(texts[0], texts[1])
        self.assertEqual(texts[0][3], "55")

    def network_steps(self, scenario, settle=0):
        """Run the network scenario, in which step marks the nmcli log and
        emits, and return the log and the output of each step. VPNs are
        looked up on every sample for settle seconds after interfaces change."""
        log = self.runtime / "nmcli"
        lines = self.run_script(
            "network",
            f"""NM_SETTLE={settle}
default_route() {{ echo 'test0 192.0.2.1'; }}
counters() {{ new_rx=1000; new_tx=2000; }}
step() {{ echo "$1" >>"$XDG_RUNTIME_DIR/nmcli"; emit; }}
"""
            + scenario,
        ).splitlines()
        return log.read_text().split(), [json.loads(line) for line in lines]

    def test_network_caches_vpns_until_interfaces_change(self):
        self.command("nmcli", 'echo "$4" >>"$XDG_RUNTIME_DIR/nmcli"; exit 1')
        # A tunnel that tunnels() finds, with an address from ip.
        self.command(
            "ip",
            """[[ $* == *tun0* ]] || exit 1
echo '9: tun0    inet 10.8.0.2/24 scope global tun0'""",
        )
        tun = self.net / "tun0"
        log, out = self.network_steps(
            f"""step first
step cached
mkdir {tun}
printf '0x1001\\n' >{tun}/tun_flags
printf 'unknown\\n' >{tun}/operstate
step connected
step cached
rm -r {tun}
step disconnected
vpn_time=$((EPOCHSECONDS - NM_CACHE))
step expired""",
        )
        self.assertEqual(
            log,
            [
                *("first", "connection", "cached", "connected", "connection"),
                *("cached", "disconnected", "connection", "expired", "connection"),
            ],
        )
        for data, vpn in zip(out, (False, False, True, True, False, False)):
            self.assertEqual("10.8.0.2/24" in data["tooltip"], vpn)
            self.assertEqual("󰌾" in data["text"], vpn)

    def test_network_rechecks_vpns_while_a_tunnel_settles(self):
        self.command("nmcli", 'echo "$4" >>"$XDG_RUNTIME_DIR/nmcli"; exit 1')
        # The tunnel gets its address only after it appeared.
        self.command(
            "ip",
            """[[ $* == *tun0* ]] && [ -e "$XDG_RUNTIME_DIR/address" ] || exit 1
echo '9: tun0    inet 10.8.0.2/24 scope global tun0'""",
        )
        tun = self.net / "tun0"
        log, out = self.network_steps(
            f"""step first
mkdir {tun}
printf '0x1001\\n' >{tun}/tun_flags
printf 'unknown\\n' >{tun}/operstate
step appeared
touch "$XDG_RUNTIME_DIR/address"
step activated
vpn_settle=$((EPOCHSECONDS - NM_SETTLE))
step settled""",
            settle=15,
        )
        self.assertEqual(
            log,
            [
                *("first", "connection", "appeared", "connection"),
                *("activated", "connection", "settled"),
            ],
        )
        self.assertEqual(
            ["󰌾" in data["text"] for data in out], [False, False, True, True]
        )

    def wireless_level(self, dbm):
        """Write the wireless statistics of test0 with signal level dbm."""
        self.wireless.write_text(
            "Inter-| sta-|   Quality        |   Discarded packets"
            "               | Missed | WE\n"
            " face | tus | link level noise |  nwid  crypt   frag  retry   misc"
            " | beacon | 22\n"
            f" test0: 0000   50.  {dbm}.  -256        0      0      0      0"
            "      0        0\n"
        )

    def test_network_caches_wifi_until_carrier_changes(self):
        test0 = self.net / "test0"
        (test0 / "wireless").mkdir(parents=True)
        (test0 / "carrier_changes").write_text("2\n")
        # The SSID comes from a file, and nmcli fails without it.
        self.command(
            "nmcli",
            r"""echo "$4" >>"$XDG_RUNTIME_DIR/nmcli"
[ "$4" = device ] && [ -f "$XDG_RUNTIME_DIR/ssid" ] || exit 1
printf '*:%s:AA\:BB\:CC\:DD\:EE\:FF:36:5180 MHz:866 Mbit/s:80\n' "$(<"$XDG_RUNTIME_DIR/ssid")" """,
        )
        (self.runtime / "ssid").write_text("net1\n")
        self.wireless_level(-60)
        changes = test0 / "carrier_changes"
        ssid = self.runtime / "ssid"
        log, out = self.network_steps(
            f"""step first
printf '%s\\n' 'Inter-|' ' face |' ' test0: 0000   90.  -30.  -256' >"$WIRELESS_STATS"
step signal
echo net2 >{ssid}
step cached
echo 4 >{changes}
step reconnect
rm {ssid}
echo 6 >{changes}
step failed
step retry
echo net3 >{ssid}
step recovered
: >"$WIRELESS_STATS"
step fallback
wifi_time=$((EPOCHSECONDS - NM_CACHE))
step expired""",
        )
        self.assertEqual(
            log,
            [
                *("first", "device", "connection", "signal", "cached"),
                *("reconnect", "device", "failed", "device", "retry", "device"),
                *("recovered", "device", "fallback", "expired", "device"),
            ],
        )
        plain = [re.sub("<[^>]*>", "", data["tooltip"]) for data in out]
        # The signal comes from the kernel every sample, like NetworkManager
        # computes it from dBm, and from NetworkManager without it.
        for data, rows, (ssid, strength, icon) in zip(
            out,
            plain,
            (
                ("net1", 60, "󰤢"),
                ("net1", 90, "󰤥"),
                ("net1", 90, "󰤥"),
                ("net2", 90, "󰤥"),
                ("", 90, "󰤥"),
                ("", 90, "󰤥"),
                ("net3", 90, "󰤥"),
                ("net3", 80, "󰤥"),
                ("net3", 80, "󰤥"),
            ),
        ):
            self.assertIn(f"SSID {ssid}  Signal {strength}%\n", rows)
            self.assertIn(icon, data["text"])

    def test_wifi_signal_follows_networkmanager_scale(self):
        out = self.run_script(
            "network",
            """for level in -95 -90 -61 -20 -10; do
    printf ' test0: 0000   50.  %s.  -256\\n' "$level" >"$WIRELESS_STATS"
    signal=x
    link_signal test0
    echo "$signal"
done
printf ' test0: 0000   50   200   0\\n' >"$WIRELESS_STATS"
! link_signal test0
! link_signal other0""",
        )
        self.assertEqual(out.split(), ["30", "30", "59", "100", "100"])

    def test_wifi_details_are_escaped(self):
        self.command(
            "nmcli",
            r"""printf '%s\n' ' :other:00\:00\:00\:00\:00\:01:1:2412 MHz:54 Mbit/s:20' \
    '*:my\:net<&>"x:AA\:BB\:CC\:DD\:EE\:FF:36:5180 MHz:866 Mbit/s:80'""",
        )
        out = self.run_script(
            "network",
            """wifi_details test0
printf '%s\\n%s\\n%s' "$wifi_signal" "$wifi_ssid" "$wifi_rows\"""",
        )
        signal, ssid, rows = out.split("\n", 2)
        self.assertEqual(signal, "80")
        self.assertEqual(ssid, "my:net&lt;&amp;&gt;x")
        plain = re.sub("<[^>]*>", "", rows)
        self.assertIn("Channel 36 (5180 MHz)  Rate 866 Mbit/s", plain)
        self.assertIn("BSSID AA:BB:CC:DD:EE:FF", plain)


if __name__ == "__main__":
    unittest.main()
