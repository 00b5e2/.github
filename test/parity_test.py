#!/usr/bin/env python3
"""The rules of scripts/parity.py, without GitHub."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))
import parity  # noqa: E402

OPS = [
    {"id": "deploy", "call": "POST /v1/projects/{project}/deploys", "does": "Deploy"},
    {"id": "acceptInvite", "call": "POST /v1/invites/accept", "does": "Accept"},
    {"id": "resend", "call": "POST /v1/invites/{id}", "does": "Send again"},
    {"id": "approve", "call": "POST /v1/approvals/{id}/approve", "does": "Approve"},
]
FULL = {"does": {"deploy": ["deploy"], "acceptInvite": ["accept"], "resend": ["resend"], "approve": ["approve"]}, "not": {}}
OPEN = {"state": "open"}
# What was missing on 27 December 2026. Never add to it: a new gap is built, or its surface
# says why not.
FIRST = {("updateService", "Console", "00b5e2/dash#136"), ("createUpload", "Console", "00b5e2/dash#137")}


def without(op, **no):
    return {"does": {k: v for k, v in FULL["does"].items() if k != op}, "not": no}


def check(surfaces, missing=None, issues=None):
    return parity.compare(OPS, surfaces, missing or {}, (issues or {}).get)


class Parity(unittest.TestCase):
    def test_all_the_same(self):
        self.assertEqual(check({"CLI": FULL, "Console": FULL, "Mac": None})[1], [])

    def test_something_missing(self):
        _, wrong = check({"CLI": FULL, "Console": without("deploy")})
        self.assertEqual(len(wrong), 1)
        self.assertIn("Console: POST /v1/projects/{project}/deploys (deploy) is missing", wrong[0])

    def test_a_new_function_of_the_api_is_missing_everywhere(self):
        new = OPS + [{"id": "pause", "call": "POST /v1/projects/{project}/pause", "does": "Pause"}]
        wrong = parity.compare(new, {"CLI": FULL, "Console": FULL}, {}, None)[1]
        self.assertEqual(len(wrong), 2)

    def test_a_reason(self):
        self.assertEqual(check({"MCP": without("approve", approve="an agent never approves its own request")})[1], [])

    def test_a_reason_that_says_nothing(self):
        for r in ("", "no", "  "):
            self.assertEqual(len(check({"MCP": without("approve", approve=r)})[1]), 1, r)

    def test_a_reason_for_something_it_does(self):
        self.assertEqual(len(check({"MCP": {**FULL, "not": {"approve": "an agent never approves its own"}}})[1]), 1)

    def test_the_list_of_the_first_day(self):
        s, m = {"Console": without("deploy")}, {"deploy": {"Console": "o/r#1"}}
        self.assertEqual(check(s, m, {"o/r#1": OPEN})[1], [])
        for i in (None, {"state": "closed"}):
            self.assertEqual(len(check(s, m, {"o/r#1": i})[1]), 1, i)
        # Built, and still in the list.
        self.assertEqual(len(check({"Console": FULL}, m, {"o/r#1": OPEN})[1]), 1)
        self.assertEqual(len(check({"Console": FULL}, {"nothing": {"Console": "o/r#1"}}, {"o/r#1": OPEN})[1]), 1)

    def test_the_list_only_gets_shorter(self):
        now = [(o, s, i) for o, where in parity.MISSING.items() for s, i in where.items()]
        self.assertLessEqual(set(now), FIRST)
        self.assertEqual(len({i for _, _, i in now}), len(now), "each gap has its own issue")

    def test_the_branch(self):
        def branch(name, *at, said=None):
            return parity.branch_of(lambda *_: name, said, lambda _: list(at))
        self.assertEqual(branch("feat/x"), "feat/x")
        self.assertIsNone(branch("main"))
        # Detached: the branch that ends in that commit, when there is one and only one.
        self.assertEqual(branch("HEAD", "feat/x"), "feat/x")
        self.assertIsNone(branch("HEAD", "main"))
        self.assertIsNone(branch("HEAD"))
        self.assertIsNone(branch("HEAD", "feat/x", "feat/y"))
        # Said from outside.
        self.assertEqual(branch("HEAD", said="feat/z"), "feat/z")

    def test_calls_find_their_operation(self):
        does = {"POST /v1/projects/{}/deploys": ["d"], "POST /v1/invites/accept": ["a"], "POST /v1/invites/{}": ["r"], "POST /v1/approvals/all/approve": ["p"]}
        cells, wrong = check({"Console": {"does": does}})
        self.assertEqual(wrong, [])
        self.assertEqual(cells["acceptInvite", "Console"], "`a`")
        self.assertEqual(cells["resend", "Console"], "`r`")

    def test_a_call_the_api_does_not_have(self):
        self.assertEqual(len(check({"Console": {**FULL, "not": {"GET /v1/nothing": "it was there before"}}})[1]), 1)

    def test_the_table(self):
        s = {"CLI": FULL, "Console": without("deploy"), "Mac": None}
        text = parity.table(OPS, s, check(s, {"deploy": {"Console": "o/r#1"}}, {"o/r#1": OPEN})[0])
        self.assertIn("| Deploy | `POST /v1/projects/{project}/deploys` | `deploy` | **missing**, o/r#1 |", text)
        self.assertIn("Not built yet: Mac.", text)
        self.assertIn("Missing today: CLI 0, Console 1.", text)


if __name__ == "__main__":
    unittest.main()
