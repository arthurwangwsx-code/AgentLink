import json
import tempfile
import unittest
from pathlib import Path

from qa_gate import digest, run
from quality_receipts import make

class QualityGates(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name)
        self.sha="a"*40
        self.build="b"*64
        report=self.root/"audit.json"
        report.write_text("known test evidence")
        self.matrix={"criteria":[{"id":"P","platform":"android","target":"physical",
            "scopes":["release"],"assertions":["actual_reply"],"reportKinds":["artifact-audit"],
            "exactBuild":True,"ownerInitiated":True,"nonFixture":True}]}
        self.receipt={"schema":1,"id":"P","source":self.sha,"platform":"android","target":"physical",
            "verdict":"PASS","exitCode":0,"assertions":["actual_reply"],"buildSha256":self.build,
            "ownerInitiated":True,"endpoint":"owner-configured",
            "reports":[{"kind":"artifact-audit","path":"audit.json","sha256":digest(report)}]}

    def gate(self, **overrides):
        rows, passed=run(self.matrix,[self.receipt|overrides],self.root,self.sha,{"android":self.build},"release")
        return passed,rows[0]["outcome"]

    def test_fail_closed_on_wrong_artifact_or_device(self):
        self.assertEqual(self.gate(),(True,"PASS"))
        self.assertEqual(self.gate(target="simulator"),(False,"WRONG_TARGET"))
        self.assertEqual(self.gate(buildSha256="c"*64),(False,"BUILD_MISMATCH"))
        self.assertEqual(self.gate(source="c"*40),(False,"STALE"))
        self.assertEqual(self.gate(endpoint="isolated-fixture"),(False,"WRONG_ENDPOINT"))
        self.assertEqual(self.gate(ownerInitiated=False),(False,"OWNER_GATE"))

    def test_tampered_evidence_and_symlink(self):
        real=self.root/"audit.json"
        (self.root/"link").symlink_to(real)
        report=self.receipt["reports"][0]
        self.assertEqual(self.gate(reports=[report|{"path":"link"}]),(False,"INVALID_REPORT"))
        real.write_text("changed")
        self.assertEqual(self.gate(),(False,"DIGEST_MISMATCH"))

    def test_skip_is_not_acceptance(self):
        report=self.root/"run.jsonl"
        events=[
            {"type":"testStart","test":{"id":1,"name":"empty and incorrect pins never match"}},
            {"type":"testDone","testID":1,"result":"success","skipped":True},
            {"type":"done","success":True},
        ]
        report.write_text("\n".join(map(json.dumps,events)))
        receipts=make(self.root,report.name,self.sha,0)
        self.assertTrue(all(r["verdict"]=="NOT_RUN" for r in receipts))
        self.assertEqual(receipts[0]["assertions"],[])
