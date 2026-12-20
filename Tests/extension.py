"""Exercise the extension as a local stdio host, with an isolated Application Support."""
import json
import os
import plistlib
from pathlib import Path
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory(prefix="Pad extension ") as temp:
    base = Path(temp)
    subprocess.run(["/usr/bin/unzip", "-q", sys.argv[1], "-d", temp], check=True)
    license_text = (Path(__file__).resolve().parents[1] / "LICENSE").read_bytes()
    assert (Path(sys.argv[1]).parent / "LICENSE").read_bytes() == license_text
    assert (base / "LICENSE").read_bytes() == license_text
    manifest = json.loads((base / "manifest.json").read_text())
    server = manifest["server"]
    config = server["mcp_config"]
    exe = config["command"].replace("${__dirname}", temp)
    assert Path(exe) == base / server["entry_point"]
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", exe], check=True)
    env = dict(os.environ, HOME=temp, CFFIXED_USER_HOME=temp)
    with subprocess.Popen([exe, *config["args"]], env=env, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as client:
        def send(method, params):
            client.stdin.write(json.dumps(dict(jsonrpc="2.0", id=1, method=method, params=params))+"\n")
            client.stdin.flush()
            return json.loads(client.stdout.readline())["result"]

        info = send("initialize", {"protocolVersion":"2025-06-18", "clientInfo":{"name":"Mock Claude"}})
        app = plistlib.loads((Path(sys.argv[1]).parents[1] / "Info.plist").read_bytes())
        assert info["serverInfo"]["version"] == manifest["version"] == app["CFBundleShortVersionString"]
        tools = send("tools/list", {})["tools"]
        assert {t["name"] for t in tools} == {t["name"] for t in manifest["tools"]}
        setting = base / "Library/Application Support/DirectorPad/mcp-enabled.json"
        assert not json.loads(setting.read_text())
        request = {"name":"list_shared_requests","arguments":{}}
        assert send("tools/call",request)["isError"]
        setting.write_text("true")
        assert send("tools/call",request)["content"][0]["text"] == "[]"
        client.stdin.close()
        assert client.wait(timeout=5) == 0
    print("PASS  bundled Claude extension, version agreement, startup, advertised tools, live enable")
