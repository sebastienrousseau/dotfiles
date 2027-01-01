# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Unit tests for defaults/dot_local/bin/executable_dot-ai-serve.

Driven by tests/unit/dot-cli/test_dot_ai_serve_units.sh. The gateway is a
script, not a module, so it is loaded from its path; each test that needs
different environment-derived globals loads a fresh copy. Nothing binds a
non-loopback address or talks to a real `claude`: a mock engine is written
into a temporary directory per test.
"""

from __future__ import annotations

import contextlib
import http.client
import importlib.util
import io
import json
import os
import socket
import sys
import tempfile
import threading
import time
import unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
# A real ~/.config/dotfiles/ai-policy.toml must not decide these tests.
os.environ["DOT_AI_POLICY"] = os.path.join(tempfile.gettempdir(), "dot-ai-serve-tests-no-policy.toml")

REPO = Path(__file__).resolve().parents[3]
GATEWAY = REPO / "defaults" / "dot_local" / "bin" / "executable_dot-ai-serve"


# Removed when the tests end, with all that `load` puts in it.
STATE = tempfile.TemporaryDirectory(prefix="dot-ai-serve-state-")


def load(env: dict[str, str] | None = None):
    """A fresh copy of the gateway module with `env` applied at import. Its
    state (token, usage log) goes to a temporary directory unless env names
    one: never the real ~/.local/state."""
    env = {"XDG_STATE_HOME": tempfile.mkdtemp(dir=STATE.name), **(env or {})}
    name = f"dot_ai_serve_{time.monotonic_ns()}"
    loader = SourceFileLoader(name, str(GATEWAY))
    spec = importlib.util.spec_from_loader(name, loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    with mock.patch.dict(os.environ, env, clear=False):
        loader.exec_module(mod)
    return mod


def mock_engine(tmp: Path, body: str) -> str:
    path = tmp / "claude"
    path.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
    path.chmod(0o755)
    return str(path)


class WhereThePolicyProgramIs(unittest.TestCase):
    """As tests/unit/dot-cli/test_policy_program.sh, in the gateway itself."""

    def test_a_package_has_it_when_the_home_does_not(self):
        with tempfile.TemporaryDirectory() as top:
            package = Path(top, "bin", "dot-policy")
            package.parent.mkdir()
            serve = load()
            with mock.patch.dict(os.environ, {"HOME": top}):
                os.environ.pop("DOT_POLICY_BIN", None)
                own = os.path.join(top, ".local/bin/dot-policy")
                self.assertEqual(serve.policy_program((str(package.parent),)), own)
                package.write_text("#!/bin/sh\n")
                package.chmod(0o755)
                self.assertEqual(serve.policy_program((str(package.parent),)), str(package))


class Token(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.srv = load()

    def test_creates_private_token_once(self):
        path = self.tmp / "state" / "gateway.token"
        tok = self.srv.load_or_create_token(str(path))
        self.assertEqual(43, len(tok))
        self.assertEqual(0o600, path.stat().st_mode & 0o777)
        self.assertEqual(tok, self.srv.load_or_create_token(str(path)))

    def test_empty_file_is_replaced_not_looped(self):
        path = self.tmp / "gateway.token"
        path.write_text("", encoding="utf-8")
        tok = self.srv.load_or_create_token(str(path))
        self.assertEqual(43, len(tok))
        self.assertEqual(tok, path.read_text(encoding="utf-8").strip())

    def test_lost_race_uses_the_winners_token(self):
        path = self.tmp / "gateway.token"
        real_open = os.open

        def racing_open(p, flags, *a):
            if str(p) == str(path) and flags & os.O_EXCL:
                path.write_text("winner-token\n", encoding="utf-8")
                path.chmod(0o600)  # as the winning starter creates it
                raise FileExistsError(p)
            return real_open(p, flags, *a)

        with mock.patch.object(self.srv.os, "open", side_effect=racing_open):
            self.assertEqual("winner-token", self.srv.load_or_create_token(str(path)))


class Config(unittest.TestCase):
    def test_bad_pricing_and_model_map_json_are_ignored(self):
        srv = load({"DOT_AI_PRICING": "{not json", "DOT_AI_MODEL_MAP": "[broken"})
        self.assertIn("sonnet", srv.PRICING)
        self.assertEqual("haiku", srv.MODEL_ALIASES["cheap"])

    def test_pricing_override_and_family_fallback(self):
        srv = load({"DOT_AI_PRICING": '{"opus": [1, 2]}'})
        self.assertEqual((1.0, 2.0), tuple(float(x) for x in srv._price_for("opus")))
        with mock.patch.object(srv, "resolve_model", return_value="mystery-model"):
            self.assertEqual(srv.PRICING["sonnet"], srv._price_for("x"))

    def test_budget_rolls_over_a_new_day(self):
        srv = load({"DOT_AI_DAILY_BUDGET": "1"})
        srv.METER.budget.update(day="1999-01-01", spent=5.0)
        srv.METER.roll_day()
        self.assertEqual(0.0, srv.METER.budget["spent"])

    def test_allowed_hosts_include_the_named_ones(self):
        srv = load({"DOT_AI_PORT": "4000", "DOT_AI_ALLOWED_HOSTS": "Proxy.Local:443, "})
        self.assertEqual(
            {"127.0.0.1:4000", "localhost:4000", "[::1]:4000", "proxy.local:443"},
            srv.allowed_hosts(),
        )
        srv = load({"DOT_AI_PORT": "4000", "DOT_AI_HOST": "10.0.0.5"})
        self.assertIn("10.0.0.5:4000", srv.allowed_hosts())
        srv = load({"DOT_AI_PORT": "4000", "DOT_AI_HOST": "fd00::1"})
        self.assertIn("[fd00::1]:4000", srv.allowed_hosts())
        srv = load({"DOT_AI_PORT": "4000", "DOT_AI_HOST": "0.0.0.0"})
        self.assertNotIn("0.0.0.0:4000", srv.allowed_hosts())


class Shaping(unittest.TestCase):
    def setUp(self):
        self.srv = load()

    def test_text_of_block_kinds(self):
        images = []
        png = {"type": "base64", "media_type": "image/png", "data": "iVBORw0KGgo="}
        text = sys.modules["gateway_shape"].text_of(
            [
                {"type": "text", "text": "a"},
                {"type": "image", "source": png},
                {"type": "tool_result", "content": "b"},
                "c",
                {"type": "other"},
                {"type": "thinking", "text": "hidden"},
            ],
            images,
        )
        self.assertEqual("a\n[image 1]\n[tool result (id ): b]\nc", text)
        self.assertEqual([{"type": "image", "source": png}], images)
        self.assertEqual("", sys.modules["gateway_shape"].text_of(42, images))

    def test_shape_request_turns_and_system(self):
        shaped = self.srv.shape_request(
            {
                "model": "opus",
                "system": "be brief",
                "messages": [
                    {"role": "system", "content": "sys2"},
                    {"role": "user", "content": "q1"},
                    {"role": "assistant", "content": "a1"},
                    {"role": "user", "content": ""},
                    {"role": "user", "content": "q2"},
                ],
            },
            "sonnet",
        )
        self.assertEqual("opus", shaped.model)
        self.assertEqual("be brief\n\nsys2", shaped.system)
        self.assertEqual("User: q1\n\nAssistant: a1\n\nUser: q2\n\nAssistant:", shaped.prompt)
        self.assertEqual("sonnet", self.srv.shape_request({"messages": []}, "sonnet").model)


class Engine(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())

    def run_engine(self, body: str, env: dict[str, str] | None = None):
        env = {"DOT_AI_CLAUDE_BIN": mock_engine(self.tmp, body), **(env or {})}
        srv = load(env)
        with mock.patch.dict(os.environ, env):  # DOT_AI_TIMEOUT is read per call
            return srv, list(srv.stream_claude("sonnet", "sys", "hi"))

    def test_a_missing_engine_is_named(self):
        srv = load({"DOT_AI_CLAUDE_BIN": str(self.tmp / "absent")})
        self.assertEqual([("done", {}, f"claude CLI not found ({self.tmp / 'absent'})")],
                         list(srv.stream_claude("sonnet", "", "hi")))

    def test_noise_lines_are_skipped_and_stderr_reported(self):
        _, events = self.run_engine("cat >/dev/null; echo; echo 'not json'; echo 'boom detail' >&2")
        self.assertEqual(("done", {}, "boom detail"), events[-1])

    def test_a_silent_engine_is_an_error(self):
        _, events = self.run_engine("cat >/dev/null")
        self.assertEqual(("done", {}, "no output from claude"), events[-1])

    def test_a_slow_engine_times_out(self):
        _, events = self.run_engine("cat >/dev/null; exec sleep 5", {"DOT_AI_TIMEOUT": "1"})
        self.assertEqual("claude CLI timed out", events[-1][2])

    def test_engine_error_in_anthropic_stream(self):
        srv, _ = self.run_engine(
            "cat >/dev/null; echo '{\"type\":\"result\",\"is_error\":true,\"result\":\"nope\",\"usage\":{}}'"
        )
        done = []
        gen = srv.stream_claude("sonnet", "", "hi")
        chunks = b"".join(srv.anthropic_sse("sonnet", gen, lambda *a: done.append(a)))
        self.assertIn(b"engine_error", chunks)
        self.assertIn(b"message_stop", chunks)
        self.assertEqual([(0, 0, "nope")], done, "metered once, with the error")


class Http(unittest.TestCase):
    """The request handler, served in-process on an ephemeral port."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        engine = mock_engine(
            self.tmp,
            "cat >/dev/null; echo '{\"type\":\"result\",\"is_error\":false,\"result\":\"ok\",\"usage\":{}}'",
        )
        self.srv = load({"DOT_AI_CLAUDE_BIN": engine})
        self.srv.API_KEY = "k"
        self.httpd = self.srv._Server(("127.0.0.1", 0), self.srv.Handler)
        self.srv.PORT = self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()

    def req(self, method, path, body=None, key="k", host=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.srv.PORT, timeout=10)
        headers = {"Host": host or f"127.0.0.1:{self.srv.PORT}"}
        if key:
            headers["x-api-key"] = key
        if body is not None:
            headers["Content-Type"] = "application/json"
        conn.request(method, path, body=body, headers=headers)
        resp = conn.getresponse()
        return resp.status, resp.read()

    def test_each_get_route_has_its_status(self):
        self.assertEqual(200, self.req("GET", "/")[0])
        self.assertEqual(404, self.req("GET", "/nope")[0])
        self.assertEqual(401, self.req("GET", "/v1/usage", key=None)[0])
        self.assertEqual(200, self.req("GET", "/v1/usage")[0])
        self.assertEqual(200, self.req("GET", "/metrics")[0])

    def test_what_a_client_asks_first_is_answered(self):
        status, body = self.req("GET", "/v1/models", key=None)
        self.assertEqual((200, list(self.srv.MODELS)), (status, [m["id"] for m in json.loads(body)["data"]]))
        self.assertEqual(401, self.req("GET", "/metrics", key=None)[0])
        conn = http.client.HTTPConnection("127.0.0.1", self.srv.PORT, timeout=10)
        conn.request("GET", "/v1/usage", headers={"Authorization": "Bearer k"})
        self.assertEqual(200, conn.getresponse().status)

    def test_a_spent_budget_and_a_failed_engine_are_told(self):
        said = '{"messages":[{"role":"user","content":"hi"}]}'
        with mock.patch.object(self.srv, "budget_exceeded", return_value=True):
            status, body = self.req("POST", "/v1/messages", body=said)
        self.assertEqual(429, status)
        self.assertIn(b"daily budget", body)
        with mock.patch.object(self.srv, "run_claude", return_value=("", {}, "it broke", [])):
            status, body = self.req("POST", "/v1/messages", body=said)
        self.assertEqual(502, status)
        self.assertIn(b"it broke", body)

    def test_the_place_of_the_token_is_told_and_not_the_token(self):
        place = self.tmp / "state" / "token"
        said = io.StringIO()
        with mock.patch.multiple(self.srv, API_KEY="", TOKEN_FILE=str(place)), \
                mock.patch.object(sys, "argv", ["serve", "--token-path"]), contextlib.redirect_stdout(said), \
                mock.patch.object(self.srv, "load_or_create_token") as made:
            self.srv.main()
        made.assert_called_once_with()
        self.assertEqual(f"{place}\n", said.getvalue())

    def test_a_bad_post_is_refused(self):
        self.assertEqual(400, self.req("POST", "/v1/messages", body="{bad")[0])
        self.assertEqual(404, self.req("POST", "/v1/other", body="{}")[0])
        self.assertEqual(400, self.req("POST", "/v1/messages", body='{"messages":[]}')[0])

    def test_a_body_of_the_wrong_shape_is_answered(self):
        said = '"messages":[{"role":"user","content":"hi"}]'
        bodies = ["[]", "5", '"x"', "null", '{"messages":5}', '{"messages":["x"]}', '{"messages":[{"content":5}]}',
                  "{%s,\"tools\":5}" % said,
                  '{%s,"tools":[{"type":"function","function":"x"}]}' % said, '{%s,"tool_choice":[1]}' % said,
                  "[" * 100000]
        for body in bodies:
            with self.subTest(body=body[:60]):
                self.assertEqual(400, self.req("POST", "/v1/messages", body=body)[0])

    def test_a_log_line_holds_no_escape_and_no_query(self):
        said = io.StringIO()
        with contextlib.redirect_stderr(said):
            with socket.create_connection(("127.0.0.1", self.srv.PORT), timeout=10) as sock:
                sock.sendall(b"GET /nope?key=made-up\x1b[2J HTTP/1.1\r\nHost: 127.0.0.1:%d\r\n\r\n" % self.srv.PORT)
                sock.recv(4096)
        self.assertIn("GET /nope", said.getvalue())
        self.assertNotIn("made-up", said.getvalue())
        self.assertNotIn("\x1b", said.getvalue())

    def test_two_host_headers_are_refused(self):
        with socket.create_connection(("127.0.0.1", self.srv.PORT), timeout=10) as sock:
            sock.sendall(b"GET / HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nHost: evil.example\r\n\r\n" % self.srv.PORT)
            self.assertIn(b" 403 ", sock.recv(4096).split(b"\r\n")[0])

    def test_no_key_configured_fails_closed(self):
        self.srv.API_KEY = ""
        self.assertEqual(401, self.req("POST", "/v1/messages", body="{}", key="")[0])


class TokenHardening(unittest.TestCase):
    """A token file that is not ours or not private is replaced, and the
    state directory is made private even when it already existed."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.srv = load()

    def test_group_readable_token_is_replaced(self):
        path = self.tmp / "gateway.token"
        path.write_text("leaked-token\n", encoding="utf-8")
        path.chmod(0o640)
        tok = self.srv.load_or_create_token(str(path))
        self.assertNotEqual("leaked-token", tok)
        self.assertEqual(43, len(tok))
        self.assertEqual(0o600, path.stat().st_mode & 0o777)
        self.assertEqual(tok, path.read_text(encoding="utf-8").strip())

    def test_foreign_owned_token_is_replaced(self):
        path = self.tmp / "gateway.token"
        path.write_text("planted-token\n", encoding="utf-8")
        path.chmod(0o600)
        real_getuid = os.getuid
        with mock.patch.object(self.srv.os, "getuid", return_value=real_getuid() + 1):
            tok = self.srv.load_or_create_token(str(path))
        self.assertNotEqual("planted-token", tok)

    def test_private_token_is_kept(self):
        path = self.tmp / "gateway.token"
        path.write_text("mine\n", encoding="utf-8")
        path.chmod(0o600)
        self.assertEqual("mine", self.srv.load_or_create_token(str(path)))

    def test_existing_state_dir_is_made_private(self):
        state = self.tmp / "state"
        state.mkdir(mode=0o755)
        state.chmod(0o755)
        self.srv.load_or_create_token(str(state / "gateway.token"))
        self.assertEqual(0o700, state.stat().st_mode & 0o777)


class EngineHardening(unittest.TestCase):
    """The headless claude gets no MCP servers and no gateway key, and its
    stderr cannot stall it."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())

    def test_argv_disables_mcp_and_env_drops_the_gateway_key(self):
        argv, envf = self.tmp / "argv", self.tmp / "env"
        body = (
            f"printf '%s\\n' \"$@\" >'{argv}'; env >'{envf}'; cat >/dev/null; "
            "echo '{\"type\":\"result\",\"is_error\":false,\"result\":\"ok\",\"usage\":{}}'"
        )
        env = {"DOT_AI_CLAUDE_BIN": mock_engine(self.tmp, body), "DOT_AI_API_KEY": "secret-gw-key"}
        srv = load(env)
        with mock.patch.dict(os.environ, env):
            events = list(srv.stream_claude("sonnet", "", "hi"))
        self.assertEqual(("done", {}, None), events[-1])
        args = argv.read_text(encoding="utf-8").splitlines()
        self.assertIn("--strict-mcp-config", args)
        self.assertEqual('{"mcpServers":{}}', args[args.index("--mcp-config") + 1])
        # A client's prompt is not saved as a session in ~/.claude/projects.
        self.assertIn("--no-session-persistence", args)
        self.assertNotIn("secret-gw-key", envf.read_text(encoding="utf-8"))
        # Nor an auto-memory directory for its private workdir.
        self.assertIn("CLAUDE_CODE_DISABLE_AUTO_MEMORY=1", envf.read_text(encoding="utf-8").splitlines())

    def test_large_stderr_does_not_stall_the_engine(self):
        # 256 KiB of stderr before any stdout: an undrained stderr pipe
        # (64 KiB buffer) blocks the child until the timeout kills it.
        body = (
            "cat >/dev/null; head -c 262144 /dev/zero | tr '\\0' x >&2; "
            "echo '{\"type\":\"result\",\"is_error\":false,\"result\":\"ok\",\"usage\":{}}'"
        )
        env = {"DOT_AI_CLAUDE_BIN": mock_engine(self.tmp, body), "DOT_AI_TIMEOUT": "5"}
        srv = load(env)
        with mock.patch.dict(os.environ, env):
            text, _, err, _ = srv.run_claude("sonnet", "", "hi")
        self.assertIsNone(err)
        self.assertEqual("ok", text)

    def test_stderr_tail_is_still_reported(self):
        body = "cat >/dev/null; head -c 100000 /dev/zero | tr '\\0' x >&2; echo >&2; echo 'last line' >&2"
        env = {"DOT_AI_CLAUDE_BIN": mock_engine(self.tmp, body), "DOT_AI_TIMEOUT": "5"}
        srv = load(env)
        with mock.patch.dict(os.environ, env):
            events = list(srv.stream_claude("sonnet", "", "hi"))
        self.assertEqual(("done", {}, "last line"), events[-1])


class OddSurroundings(unittest.TestCase):
    def test_a_timeout_that_is_no_number_is_the_usual_one(self):
        self.assertEqual(30.0, load({"DOT_AI_REQUEST_TIMEOUT": "soon"}).REQUEST_TIMEOUT)

    def test_a_service_without_a_terminal_asks_nobody(self):
        with mock.patch.object(sys, "stdin", None):
            self.assertIs(False, load()._interactive())


class HttpHardening(unittest.TestCase):
    """Request bounds: body size, Content-Length sanity, header timeout and
    the number of concurrent claude processes."""

    def start(self, engine_body, env=None):
        self.tmp = Path(tempfile.mkdtemp())
        engine = mock_engine(self.tmp, engine_body)
        self.srv = load({"DOT_AI_CLAUDE_BIN": engine, **(env or {})})
        self.srv.API_KEY = "k"
        self.httpd = self.srv._Server(("127.0.0.1", 0), self.srv.Handler)
        self.srv.PORT = self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()

    def raw(self, head: bytes, timeout=10) -> bytes:
        import socket

        with socket.create_connection(("127.0.0.1", self.srv.PORT), timeout=timeout) as sock:
            sock.sendall(head)
            return sock.recv(4096)

    def post_head(self, length: str) -> bytes:
        return (
            f"POST /v1/messages HTTP/1.1\r\nHost: 127.0.0.1:{self.srv.PORT}\r\n"
            f"x-api-key: k\r\nContent-Type: application/json\r\nContent-Length: {length}\r\n\r\n"
        ).encode()

    def test_negative_content_length_is_rejected(self):
        self.start("cat >/dev/null")
        self.assertTrue(self.raw(self.post_head("-1")).startswith(b"HTTP/1.1 400"))

    def test_non_numeric_content_length_is_rejected(self):
        self.start("cat >/dev/null")
        self.assertTrue(self.raw(self.post_head("abc")).startswith(b"HTTP/1.1 400"))

    def test_a_request_line_that_is_none_is_answered(self):
        self.start("cat >/dev/null")
        with (mock.patch.object(self.httpd, "handle_error") as failed,
              socket.create_connection(("127.0.0.1", self.srv.PORT), timeout=10) as sock):
            sock.sendall(b"a b c d\r\n\r\n")
            answer = b"".join(iter(lambda: sock.recv(4096), b""))
        self.assertTrue(answer.startswith(b"HTTP/1.1 400"), answer)
        failed.assert_not_called()

    def test_an_error_has_a_status_line_in_any_version(self):
        """Python 3.12 leaves an unreadable request at HTTP/0.9, which has none."""
        self.start("cat >/dev/null")
        handler = self.srv.Handler.__new__(self.srv.Handler)
        for version, answered in (("HTTP/0.9", "HTTP/1.1"), ("HTTP/1.0", "HTTP/1.0")):
            handler.request_version = version
            with mock.patch("http.server.BaseHTTPRequestHandler.send_error") as answer:
                handler.send_error(400, "what?")
            answer.assert_called_once_with(400, "what?")
            self.assertEqual(handler.request_version, answered)

    def test_oversized_body_is_rejected_before_reading(self):
        self.start("cat >/dev/null")
        self.assertTrue(self.raw(self.post_head(str(11 * 1024 * 1024))).startswith(b"HTTP/1.1 413"))

    def test_body_limit_is_10_mib(self):
        self.start("cat >/dev/null")
        self.assertEqual(10 * 1024 * 1024, self.srv.MAX_BODY)

    def test_slow_headers_are_cut_off(self):
        self.start("cat >/dev/null", {"DOT_AI_REQUEST_TIMEOUT": "1"})
        start = time.monotonic()
        # Half a request line, then silence: the server closes the socket.
        self.assertEqual(b"", self.raw(b"POST /v1/mess", timeout=10))
        self.assertLess(time.monotonic() - start, 8)

    def test_default_request_timeout_is_30s(self):
        self.start("cat >/dev/null")
        self.assertEqual(30, self.srv.Handler.timeout)

    def test_concurrent_engines_are_bounded(self):
        live, peak = self.tmp_paths = (Path(tempfile.mkdtemp()), Path(tempfile.mkdtemp()) / "peak")
        body = (
            f"cat >/dev/null; touch '{live}'/$$; n=$(ls '{live}' | wc -l); "
            f"echo $n >>'{peak}'; sleep 0.4; rm -f '{live}'/$$; "
            "echo '{\"type\":\"result\",\"is_error\":false,\"result\":\"ok\",\"usage\":{}}'"
        )
        self.start(body)
        self.srv.SPAWN = threading.BoundedSemaphore(2)
        codes = []

        def one():
            conn = http.client.HTTPConnection("127.0.0.1", self.srv.PORT, timeout=20)
            conn.request(
                "POST", "/v1/messages", body='{"messages":[{"role":"user","content":"hi"}]}',
                headers={"Host": f"127.0.0.1:{self.srv.PORT}", "x-api-key": "k"},
            )
            codes.append(conn.getresponse().status)

        threads = [threading.Thread(target=one) for _ in range(6)]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual([200] * 6, codes)
        self.assertLessEqual(max(int(x) for x in peak.read_text().split()), 2)


class Start(unittest.TestCase):
    def test_no_name_is_looked_up(self):
        # A Mac may take 30 seconds over it, and the server is not there before.
        mod = load()
        with mock.patch("socket.getfqdn", side_effect=AssertionError("asked DNS")):
            server = mod._Server(("127.0.0.1", 0), mod.Handler)
        self.addCleanup(server.server_close)
        self.assertEqual((server.server_name, server.server_port), server.server_address)


class Main(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())

    def test_token_path_with_explicit_key(self):
        srv = load({"DOT_AI_API_KEY": "explicit", "XDG_STATE_HOME": str(self.tmp)})
        with mock.patch.object(sys, "argv", ["dot-ai-serve", "--token-path"]), \
                mock.patch("builtins.print") as printed:
            srv.main()
        printed.assert_called_once_with(srv.TOKEN_FILE)
        self.assertFalse(Path(srv.TOKEN_FILE).exists(), "no token is created when a key is given")

    def test_an_unknown_argument_is_refused(self):
        srv = load()
        with mock.patch.object(sys, "argv", ["dot-ai-serve", "--bogus"]):
            with self.assertRaises(SystemExit) as exit_:
                srv.main()
        self.assertEqual(64, exit_.exception.code)

    def test_refuses_non_loopback_without_key(self):
        srv = load({"DOT_AI_HOST": "0.0.0.0", "DOT_AI_API_KEY": "", "DOT_AI_CLAUDE_BIN": "absent-claude"})
        with mock.patch.object(sys, "argv", ["dot-ai-serve"]):
            with self.assertRaises(SystemExit) as exit_:
                srv.main()
        self.assertEqual(2, exit_.exception.code)

    def test_serves_until_interrupted(self):
        srv = load({"XDG_STATE_HOME": str(self.tmp), "DOT_AI_API_KEY": "", "DOT_AI_DAILY_BUDGET": "3"})
        fake = mock.MagicMock()
        fake.return_value.serve_forever.side_effect = KeyboardInterrupt
        # A fake upstream key: the default (API-key) mode needs one.
        with mock.patch.object(sys, "argv", ["dot-ai-serve"]), mock.patch.object(srv, "_Server", fake), \
                mock.patch.dict(os.environ, {"ANTHROPIC_API_KEY": "sk-ant-fake-upstream"}):
            srv.main()
        self.assertEqual("api-key", srv.AUTH_MODE)
        fake.return_value.server_close.assert_called_once()
        self.assertTrue((self.tmp / "dot" / "ai" / "serve" / "gateway.token").is_file())


if __name__ == "__main__":
    unittest.main(verbosity=1)
