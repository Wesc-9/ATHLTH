import json
import pathlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import profile_athlth


class ProfileATHLTHTests(unittest.TestCase):
    def run_profile(self, profile, target="simulator", invoke=None, record=None):
        with tempfile.TemporaryDirectory() as directory:
            output = pathlib.Path(directory) / "trace"
            args = ["--device", "fixture", "--profile", profile,
                    "--target-kind", target, "--seconds", "5",
                    "--output", str(output)]
            with patch.object(profile_athlth, "invoke", side_effect=invoke) as discovery:
                with patch.object(profile_athlth, "record_trace", side_effect=record) as runner:
                    status = profile_athlth.main(args)
                    return status, json.loads((output / "metadata.json").read_text()), discovery.call_count, runner.call_count

    def test_energy_requires_physical_device(self):
        status, metadata, discovery, runner = self.run_profile("energy")
        self.assertNotEqual(status, 0)
        self.assertEqual(metadata["status"], "requires_physical_device")
        self.assertEqual(discovery + runner, 0)

    def test_missing_template_does_not_fall_back(self):
        status, metadata, _, runner = self.run_profile("hitches", invoke=[
            subprocess.CompletedProcess([], 0, "Time Profiler\n", "")
        ])
        self.assertNotEqual(status, 0)
        self.assertEqual(metadata["status"], "template_unavailable")
        self.assertEqual(runner, 0)

    def test_success_is_trace_only_not_fps_or_workload_verification(self):
        def record(command, *args):
            pathlib.Path(command[command.index("--output") + 1]).mkdir()
            return 0, "natural"
        status, metadata, _, _ = self.run_profile("time-profiler", invoke=[
            subprocess.CompletedProcess([], 0, "Time Profiler\n", ""),
            subprocess.CompletedProcess([], 0, '<trace-toc><run><data><table schema="time-profile"/></data></run></trace-toc>', "")
        ], record=record)
        self.assertEqual(status, 0)
        self.assertEqual(metadata["status"], "trace_recorded_requires_analysis")
        self.assertFalse(metadata["physical_refresh_verified"])
        self.assertFalse(metadata["workload_verified"])
        self.assertEqual(metadata["table_schemas"], ["time-profile"])

    def test_failed_record_is_not_a_pass(self):
        status, metadata, _, _ = self.run_profile("time-profiler", invoke=[
            subprocess.CompletedProcess([], 0, "Time Profiler\n", "")
        ], record=lambda *args, **kwargs: (1, "natural"))
        self.assertNotEqual(status, 0)
        self.assertEqual(metadata["status"], "record_failed")

    def test_recovered_timeout_is_not_a_pass(self):
        def record(command, *args):
            pathlib.Path(command[command.index("--output") + 1]).mkdir()
            return 0, "interrupted"
        status, metadata, _, _ = self.run_profile("time-profiler", invoke=[
            subprocess.CompletedProcess([], 0, "Time Profiler\n", ""),
            subprocess.CompletedProcess([], 0, '<trace-toc><run><data><table schema="time-profile"/></data></run></trace-toc>', "")
        ], record=record)
        self.assertNotEqual(status, 0)
        self.assertEqual(metadata["status"], "partial_trace_requires_analysis")
        self.assertEqual(metadata["record_termination"], "interrupted")
        self.assertFalse(metadata["physical_refresh_verified"])

    def test_deadline_requests_graceful_interrupt(self):
        from unittest.mock import MagicMock
        process = MagicMock()
        process.pid = 1234
        process.wait.side_effect = [subprocess.TimeoutExpired("xctrace", 35), 0]
        with patch.object(profile_athlth.subprocess, "Popen") as popen:
            popen.return_value.__enter__.return_value = process
            with patch.object(profile_athlth.os, "killpg") as kill:
                self.assertEqual(profile_athlth.record_trace([], None, 5), (0, "interrupted"))
                kill.assert_called_once_with(1234, profile_athlth.signal.SIGINT)


if __name__ == "__main__":
    unittest.main()
