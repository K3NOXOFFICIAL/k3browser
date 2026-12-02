#!/usr/bin/env python3
"""Run a JavaScript file in every page of a browser reached over the DevTools protocol.

The script is evaluated now and registered for every new document. The registration
lasts only while this program stays connected, so it runs until Ctrl-C.
With --once it evaluates the script in the open pages and exits.
"""
import argparse
import asyncio
import json
import sys
import urllib.request

import websockets


def page_targets(port: int) -> list[dict]:
    with urllib.request.urlopen(f"http://127.0.0.1:{port}/json", timeout=5) as resp:
        targets = json.load(resp)
    return [t for t in targets if t.get("type") == "page" and t.get("webSocketDebuggerUrl")]


async def call(ws, msg_id: int, method: str, params: dict) -> dict:
    await ws.send(json.dumps({"id": msg_id, "method": method, "params": params}))
    while True:
        reply = json.loads(await ws.recv())
        if reply.get("id") == msg_id:
            if "error" in reply:
                raise RuntimeError(f"{method}: {reply['error'].get('message')}")
            return reply.get("result", {})


async def attach(target: dict, source: str, once: bool) -> None:
    url = target["webSocketDebuggerUrl"]
    async with websockets.connect(url, max_size=None) as ws:
        if not once:
            await call(ws, 1, "Page.enable", {})
            await call(ws, 2, "Page.addScriptToEvaluateOnNewDocument", {"source": source})
        result = await call(ws, 3, "Runtime.evaluate", {"expression": source})
        state = "error" if result.get("exceptionDetails") else "ok"
        print(f"{state}: {target.get('url', '')[:80]}", flush=True)
        if not once:
            async for _ in ws:  # stay attached; ignore events
                pass


async def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("script")
    parser.add_argument("--port", type=int, default=9222)
    parser.add_argument("--once", action="store_true")
    args = parser.parse_args()

    with open(args.script, encoding="utf-8") as handle:
        source = handle.read()
    try:
        targets = page_targets(args.port)
    except OSError as exc:
        print(f"FAIL: DevTools not reachable on port {args.port}: {exc}")
        return 1
    if not targets:
        print("FAIL: no open pages")
        return 1

    results = await asyncio.gather(
        *(attach(t, source, args.once) for t in targets), return_exceptions=True
    )
    errors = [r for r in results if isinstance(r, Exception)]
    for err in errors:
        print(f"FAIL: {err}")
    return 1 if errors else 0


if __name__ == "__main__":
    try:
        sys.exit(asyncio.run(main()))
    except KeyboardInterrupt:
        sys.exit(0)
