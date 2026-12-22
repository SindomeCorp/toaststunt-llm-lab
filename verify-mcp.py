#!/usr/bin/env python3
"""Check an actual stdio MCP handshake and tool call using the local launcher."""

import json
from pathlib import Path
import selectors
import subprocess
import sys


def main():
    launcher = Path(__file__).with_name("launch-mcp.py")
    with subprocess.Popen(
        [sys.executable, str(launcher)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
    ) as child, selectors.DefaultSelector() as ready:
        ready.register(child.stdout, selectors.EVENT_READ)

        def send(method, params, request_id=None):
            packet = {"jsonrpc": "2.0", "method": method, "params": params}
            if request_id is not None:
                packet["id"] = request_id
            child.stdin.write(json.dumps(packet) + "\n")
            child.stdin.flush()
            if request_id is None:
                return None
            if not ready.select(timeout=20):
                raise TimeoutError(f"No MCP reply for {method}")
            reply = json.loads(child.stdout.readline())
            if reply.get("id") != request_id or "result" not in reply:
                raise RuntimeError(f"Unexpected MCP reply: {reply}")
            return reply["result"]

        try:
            send("initialize", {"protocolVersion": "2024-11-05", "capabilities": {},
                                "clientInfo": {"name": "lab-verifier", "version": "1"}}, 1)
            send("notifications/initialized", {})
            tools = send("tools/list", {}, 2)["tools"]
            names = {tool["name"] for tool in tools}
            expected = {"run_moo_command", "run_moo_eval", "hello", "verb-data", "search-json"}
            if not expected <= names or {"bugs-json", "next-unreviewed-traceback-json"} & names:
                raise RuntimeError("Unexpected tool catalog for the ToastStunt lab profile.")

            def tool(name, arguments, request_id):
                result = send("tools/call", {"name": name, "arguments": arguments}, request_id)
                if result.get("isError"):
                    raise RuntimeError(f"Lab tool {name} failed.")
                return json.loads(result["content"][0]["text"])

            hello = tool("hello", {}, 3)
            if hello["protocol"] != 1:
                raise RuntimeError("Unexpected protocol from the lab feature.")
            source = tool("verb-data", {"object": hello["feature"], "verb": "@mcp"}, 4)
            if not source["source"]["code_lines"]:
                raise RuntimeError("The lab profile could not read the installed verb source.")
            if {"prepare_verb_edit", "save_verb_edit"} <= names:
                preview = tool("prepare_verb_edit", {"target": hello["feature"] + ":@mcp",
                                                    "body": source["source"]["code_lines"]}, 9)
                if (preview["status"] != "preview" or preview["vms"] or
                        preview["before"]["body"] != source["source"]["code_lines"] or
                        not preview["before"]["revision"].startswith("sha256:") or
                        preview["diff"]["added"] or preview["diff"]["removed"]):
                    raise RuntimeError("Structured verb preview disagrees with the installed source.")
                print("Structured verb preview verified.")
            else:
                print("Structured verb editing unavailable. Check the MCP revision.")
            fixtures = {"create_fixture", "add_fixture_objects", "register_fixture_objects",
                        "inspect_fixture", "list_fixtures", "extend_fixture",
                        "untrack_fixture_object", "cleanup_fixture"}
            if fixtures <= names and fixtures <= set(hello.get("operations", [])):
                listing = tool("list_fixtures", {}, 10)
                if not isinstance(listing.get("fixtures"), list) or not isinstance(listing.get("history"), list):
                    raise RuntimeError("Unexpected fixture listing.")
                print("Fixture catalog and listing verified.")
            else:
                print("Fixtures unavailable. Check the MCP revision and Lab fixture opt-in.")
            batches = {"verb_data_batch", "object_data_batch"}
            if batches <= names and batches <= set(hello.get("operations", [])):
                verbs = tool("verb_data_batch", {"targets": [hello["feature"] + ":@mcp"],
                                                "end_line": 1}, 5)
                objects = tool("object_data_batch", {"objects": [hello["feature"]],
                                                     "properties": ["name"]}, 6)
                if (verbs["successful"] != 1 or objects["successful"] != 1
                        or verbs["results"][0]["data"]["source"]["code_lines"] != source["source"]["code_lines"][:1]
                        or objects["results"][0]["data"]["object"] != hello["feature"]):
                    raise RuntimeError("Batch inspection failed.")
                print("Both batch inspection tools verified.")
            else:
                print("Batch inspection unavailable. Check the MCP revision and installed feature.")
            if "compare_objects" in names and "compare_objects" in hello.get("operations", []):
                same = tool("compare_objects", {"objects": [hello["feature"], hello["feature"]],
                                                "properties": ["name"]}, 7)
                parent = tool("compare_objects", {"objects": [hello["feature"]],
                                                  "properties": ["name"], "differences_only": False}, 8)
                if (same["results"] or same["compared"] != 1 or same["unknown"] or
                        parent["results"][0]["first"]["value"] != "MOO MCP Feature" or
                        parent["first"] != hello["feature"]):
                    raise RuntimeError("Object comparison failed.")
                print("Object comparison verified.")
            else:
                print("Object comparison unavailable. Check the MCP revision and installed feature.")
            print(f"MCP verified: {len(tools)} tools, feature {hello['feature']}.")
        finally:
            child.stdin.close()
            try:
                child.wait(timeout=3)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()


if __name__ == "__main__":
    main()
