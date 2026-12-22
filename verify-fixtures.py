#!/usr/bin/env python3
"""Opt-in lifecycle check on a disposable Lab through the installed @mcp feature."""
import json
from pathlib import Path
import secrets

from moo.install import Console

state = Path(__file__).resolve().parent / "state"


def check(c):
    def request(operation, expected=None, **params):
        reply = c.request(operation, params)
        data = reply["result"] if reply["ok"] else reply["error"]
        error = data.get("error", data.get("code"))
        if error != expected:
            raise RuntimeError(f"{operation} expected {expected}, got {data}")
        return data

    hello = request("hello")
    if "create_fixture" not in hello["operations"]:
        raise RuntimeError("Enable fixtures on this development Lab before testing.")
    fixture = request("create_fixture", name="sample-" + secrets.token_hex(6), ttl_minutes=10, objects=[
        {"id": "item", "parent": "$thing", "location": "room", "name": "sample",
         "properties": {"key": [False, {"ref": "room"}]}},
        {"id": "room", "parent": "$room"},
    ])
    key = fixture["fixture_id"]
    print("Testing", key, flush=True)
    try:
        detail = request("inspect_fixture", fixture_id=key, include_properties=["key"])
        row = detail["members"]["item"]
        if (row["location"] != fixture["objects"]["room"] or
                row["properties"]["key"]["value"] != [False, row["location"] + "|obj"]):
            raise RuntimeError("Incorrect nested value or location.")
        request("extend_fixture", "E_INVARG", fixture_id=key)
        if request("inspect_fixture", fixture_id=key)["expires_at"] != fixture["expires_at"]:
            raise RuntimeError("Rejected extension changed expiry.")
        extended = request("extend_fixture", fixture_id=key, ttl_minutes=10)
        if extended["expires_at"] <= fixture["expires_at"]:
            raise RuntimeError("Expiry did not advance.")
        failed = request("add_fixture_objects", "E_PROPNF", fixture_id=key, objects=[
            {"id": "failed", "parent": "$thing", "properties": {"missing_fixture_test_prop": 1}}])
        if failed["rollback"]["results"]["failed"] != "recycled":
            raise RuntimeError("Failed addition was not rolled back.")
        added = request("add_fixture_objects", fixture_id=key, objects=[
            {"id": "extra", "parent": "$thing", "location": "room"}])
        extra = added["objects"]["extra"]
        request("untrack_fixture_object", fixture_id=key, member="extra")
        try:
            preview = request("cleanup_fixture", fixture_id=key, preview=True)
            if preview["results"]["room"] != "foreign_contents":
                raise RuntimeError("Expected unrelated contents to prevent cleanup.")
            if len(request("inspect_fixture", fixture_id=key)["members"]) != 2:
                raise RuntimeError("Preview changed membership.")
            partial = request("cleanup_fixture", fixture_id=key, preview=False)
            if partial["blocked"] != ["room"] or partial["results"]["item"] != "recycled":
                raise RuntimeError("Unexpected partial cleanup.")
            request("extend_fixture", fixture_id=key, ttl_minutes=1)
            extended = request("inspect_fixture", fixture_id=key)
            if extended["status"] != "blocked" or extended["issues"] != ["room"]:
                raise RuntimeError("Extension lost an existing blocker.")
            request("add_fixture_objects", "E_PROPNF", fixture_id=key, objects=[
                {"id": "failed", "parent": "$thing", "properties": {"missing_fixture_test_prop": 1}}])
            detail = request("inspect_fixture", fixture_id=key)
            if detail["issues"] != ["room"] or detail["status"] != "blocked":
                raise RuntimeError("Extension or rollback lost an existing blocker.")
        finally:
            request("register_fixture_objects", fixture_id=key, objects=[{"id": "extra", "object": extra}])
        if len(request("inspect_fixture", fixture_id=key)["members"]) != 2:
            raise RuntimeError("Unexpected membership after re-registration.")
    finally:
        preview = request("cleanup_fixture", fixture_id=key, preview=True)
        if preview["blocked"] or preview["remaining"]:
            raise RuntimeError(f"Check cleanup blockers in {key}: {preview}")
        cleaned = request("cleanup_fixture", fixture_id=key, preview=False)
        if cleaned["blocked"] or cleaned["remaining"]:
            raise RuntimeError(f"Check remaining objects in {key}: {cleaned}")
    groups = request("list_fixtures", history=True)
    if (any(f["fixture_id"] == key for f in groups["fixtures"]) or
            not any(f["fixture_id"] == key for f in groups["history"])):
        raise RuntimeError("Unexpected registry after cleanup.")
    print("Verified all eight fixture operations and cleanup.")


if __name__ == "__main__":
    credentials = json.loads((state / "credentials.json").read_text())
    with Console("127.0.0.1", int((state / "port").read_text()), credentials["programmer_user"],
                 credentials["programmer_password"]) as connection:
        check(connection)
