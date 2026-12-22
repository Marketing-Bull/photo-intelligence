"""Prefer Apple's on-device model and fall back to an installed local Ollama model."""

import base64
import http.client
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import time

from visual_media import executable


class OllamaResponseError(ValueError):
    def __init__(self, status):
        super().__init__(f"The local model returned an error ({status}).")
        self.status = status


class OllamaVision:
    models = ("qwen2.5vl:7b", "qwen3-vl:4b", "qwen3-vl:8b")

    def __init__(self):
        self.server = None
        self.port = None
        self.model = None
        self.cpu = os.environ.get("CODEX_SANDBOX") == "seatbelt"

    def close(self):
        process, self.server = self.server, None
        self.model = None
        if process is not None and process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=4)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()

    def open(self):
        if self.server is not None and self.server.poll() is None and self.model:
            return
        ollama = executable("ollama")
        if not ollama:
            raise ValueError("Install Ollama to analyze photos on this Mac.")
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            self.port = reservation.getsockname()[1]
        env = dict(os.environ, OLLAMA_HOST=f"127.0.0.1:{self.port}", OLLAMA_NO_CLOUD="1",
                   OLLAMA_NOPRUNE="1", OLLAMA_DEBUG_LOG_REQUESTS="false",
                   OLLAMA_MODELS=str(Path.home() / ".ollama/models"), OLLAMA_NUM_PARALLEL="1")
        if self.cpu:
            env.update(LLAMA_ARG_DEVICE="none", LLAMA_ARG_N_GPU_LAYERS="0",
                       LLAMA_ARG_MMPROJ_OFFLOAD="0", MTMD_BACKEND_DEVICE="none", LLAMA_ARG_KV_OFFLOAD="0")
        self.server = subprocess.Popen([ollama, "serve"], env=env, start_new_session=True,
                                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                       stderr=subprocess.DEVNULL)
        try:
            for _ in range(80):
                if self.server.poll() is not None:
                    break
                try:
                    records = self.request("/api/tags", timeout=1)["models"]
                except (OSError, http.client.HTTPException):
                    time.sleep(0.15)
                    continue
                installed = {record["name"] for record in records if not record.get("remote_host")}
                self.model = next((name for name in self.models if name in installed), None)
                if not self.model:
                    raise ValueError("Install the local Ollama model qwen2.5vl:7b, then try again.")
                return
            raise ValueError("Couldn't start Ollama in local-only mode on this Mac.")
        except BaseException:
            self.close()
            raise

    def request(self, path, payload=None, timeout=240):
        # HTTPConnection goes directly to loopback. It does not follow redirects or use proxies.
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=timeout)
        try:
            body = json.dumps(payload).encode() if payload is not None else None
            connection.request("POST" if body else "GET", path, body, {"Content-Type": "application/json"})
            response = connection.getresponse()
            if response.status != 200:
                raise OllamaResponseError(response.status)
            return json.loads(response.read())
        finally:
            connection.close()

    def chat(self, system, user, schema, images=(), *, tokens=1000):
        prompt = {"role": "user", "content": user}
        if images:
            prompt["images"] = [base64.b64encode(image).decode("ascii") for image in images]
        try:
            def complete():
                return self.request("/api/chat", {
                    "model": self.model, "stream": False, "format": schema,
                    "keep_alive": "4m", "options": {"temperature": 0.25, "num_ctx": 6144, "num_predict": tokens},
                    "messages": [{"role": "system", "content": system}, prompt],
                })
            try:
                response = complete()
            except OllamaResponseError as error:
                if self.cpu or error.status < 500:
                    raise
                self.close()
                self.cpu = True
                self.open()
                response = complete()
            if not response.get("done") or response.get("done_reason") == "length":
                raise ValueError("The local model did not finish its response.")
            return json.loads(response["message"]["content"])
        except (OSError, http.client.HTTPException, KeyError, json.JSONDecodeError) as error:
            raise ValueError("The local model couldn't complete visual analysis. Try a more specific topic.") from error


class AppleVision:
    def __init__(self):
        here = Path(__file__).resolve().parent
        self.helper = next((path for path in (
            here.parent / "MacOS/AppleVisionWorker",
            here / "dist/Photo Intelligence.app/Contents/MacOS/AppleVisionWorker",
        ) if path.is_file()), None)
        self.available = self.vision = False

    def open(self):
        if self.helper is None:
            return
        try:
            result = self.run("--status", timeout=12)
            self.available = result.get("available") is True
            self.vision = result.get("vision") is True
        except ValueError:
            self.available = self.vision = False

    def run(self, *options, payload=None, timeout=180):
        try:
            result = subprocess.run([str(self.helper), *options], input=json.dumps(payload).encode() if payload else b"",
                                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                    timeout=timeout, check=True)
            return json.loads(result.stdout)
        except (OSError, subprocess.SubprocessError, ValueError) as error:
            raise ValueError("Apple Intelligence did not respond.") from error

    def chat(self, system, user, schema, images=(), *, tokens=1000):
        result = self.run(payload={
            "system": system, "user": user, "schema": schema, "tokens": tokens,
            "images": [base64.b64encode(image).decode("ascii") for image in images],
        })
        if "response" not in result:
            raise ValueError(result.get("error", "Apple Intelligence did not produce a response."))
        return json.loads(result["response"])


class LocalVision:
    def __init__(self):
        self.apple = AppleVision()
        self.ollama = OllamaVision()
        self.progress = lambda _: None
        self.provider = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.ollama.close()

    def open(self, progress):
        self.progress = progress
        self.apple.open()
        if self.apple.vision:
            progress("Using Apple Intelligence on this Mac…")
        else:
            progress("Using the installed Ollama vision model on this Mac…")
            self.ollama.open()

    def chat(self, system, user, schema, images=(), *, tokens=1000):
        self.provider = None
        if self.apple.available and (self.apple.vision or not images):
            try:
                response = self.apple.chat(system, user, schema, images, tokens=tokens)
                self.provider = "Apple Intelligence"
                return response
            except ValueError:
                if images:
                    self.apple.vision = False
                else:
                    self.apple.available = False
                self.progress("Continuing with the installed local model…")
        self.ollama.open()
        response = self.ollama.chat(system, user, schema, images, tokens=tokens)
        self.provider = "Local Ollama"
        return response
