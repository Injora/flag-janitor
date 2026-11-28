"""Launch the Flagsmith MCP server exactly as .mcp.json configures it, and time the stdio handshake.

Claude Code gives an MCP server 30s to start. The first uvx build takes ~90s, which is why `make up`
pre-builds it; this script shows whether that worked. With a working org API key in the environment
it also makes one real, authenticated tool call.
"""
import json, os, re, subprocess, sys, time

LIMIT = 30
cfg = json.load(open(".mcp.json"))["mcpServers"]["flagsmith"]
expand = lambda v: re.sub(r"\$\{(\w+)\}", lambda m: os.environ.get(m.group(1), ""), v)  # unset → empty
env = {**os.environ, **{k: expand(v) for k, v in cfg["env"].items()}}
authenticated = bool(os.environ.get("FLAGSMITH_ORG_API_KEY"))
if not authenticated:  # before `make up`: no .env yet, but the server still needs a URL and some token to start
    env["FLAGSMITH_API_URL"] = env.get("FLAGSMITH_API_URL") or "http://localhost:8000"
    env["FLAGSMITH_API_TOKEN"] = "not-yet-minted"

t0 = time.time()
p = subprocess.Popen([cfg["command"], *cfg["args"]], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                     stderr=subprocess.DEVNULL, env=env, text=True)

def send(msg):
    p.stdin.write(json.dumps(msg) + "\n")
    p.stdin.flush()

def recv(want_id):
    while True:
        line = p.stdout.readline()
        if not line:
            sys.exit("  ✗ MCP server exited before answering")
        try:
            msg = json.loads(line)
        except ValueError:
            continue  # the server also logs to stdout
        if isinstance(msg, dict) and msg.get("id") == want_id:
            return msg

try:
    send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
        "protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "flag-janitor-check", "version": "1"}}})
    recv(1)
    elapsed = time.time() - t0
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    send({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    tools = [t["name"] for t in recv(2)["result"]["tools"]]
    ok = elapsed <= LIMIT and "create_feature" in tools
    print(f"  {'✓' if ok else '✗'} MCP server answered in {elapsed:.1f}s (Claude Code allows {LIMIT}s), {len(tools)} tools")
    if elapsed > LIMIT:
        print("    That included the one-time uvx build. Run `make check` again — later starts take a few seconds.")
    if authenticated:
        send({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "list_organizations", "arguments": {}}})
        result = recv(3)["result"]
        ok = ok and not result.get("isError")
        print(f"  {'✗' if result.get('isError') else '✓'} authenticated MCP call (list_organizations) against {env['FLAGSMITH_API_URL']}")
    else:
        print("  - authenticated MCP call skipped: no org API key yet (run `make up`, then `make check` again)")
finally:
    p.terminate()
sys.exit(0 if ok else 1)
