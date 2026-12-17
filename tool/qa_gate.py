import argparse
import hashlib
import json
import re
from pathlib import Path

SHA = re.compile(r"[a-f0-9]{64}\Z")
REV = re.compile(r"[a-f0-9]{40}\Z")
CATEGORIES = {"transport","trust","auth","discovery","protocol","layout","package","device","unknown"}
VERDICTS = {"PASS","FAIL","BLOCKED","NOT_RUN"}

def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream,"sha256").hexdigest()

def evidence_path(root, raw):
    if not isinstance(raw,str):
        raise ValueError("invalid artifact path")
    rel = Path(raw)
    if rel.is_absolute() or ".." in rel.parts or not rel.parts:
        raise ValueError("artifact path escapes scope")
    current = root
    for part in rel.parts:
        current = current / part
        if current.is_symlink():
            raise ValueError("symlink evidence prohibited")
    if not current.is_file() or root not in current.resolve().parents:
        raise ValueError("missing or out-of-scope evidence")
    return current

def evaluate_one(item, receipt, root, source, builds):
    if receipt is None:
        return "NOT_RUN"
    if receipt.get("schema") != 1 or not REV.fullmatch(source) or source != receipt.get("source"):
        return "STALE"
    if receipt.get("target") != item["target"] or receipt.get("platform") != item["platform"]:
        return "WRONG_TARGET"
    verdict = receipt.get("verdict")
    if verdict not in VERDICTS:
        return "INVALID"
    if verdict != "PASS":
        return verdict
    if type(receipt.get("exitCode")) is not int or receipt["exitCode"] != 0:
        return "INVALID"
    if not isinstance(receipt.get("assertions"),list) or not all(isinstance(x,str) for x in receipt["assertions"]):
        return "INVALID"
    if not set(item["assertions"]).issubset(receipt["assertions"]):
        return "MISSING_ASSERTION"
    if item.get("exactBuild"):
        build = builds.get(item["platform"])
        if not isinstance(build,str) or not SHA.fullmatch(build) or build != receipt.get("buildSha256"):
            return "BUILD_MISMATCH"
    if item.get("ownerInitiated") and receipt.get("ownerInitiated") is not True:
        return "OWNER_GATE"
    if item.get("nonFixture") and receipt.get("endpoint") != "owner-configured":
        return "WRONG_ENDPOINT"
    reports = receipt.get("reports")
    if not isinstance(reports,list) or not reports:
        return "MISSING_REPORT"
    try:
        reports_by_kind = {}
        for report in reports:
            if not isinstance(report,dict) or not isinstance(report.get("sha256"),str) or not SHA.fullmatch(report["sha256"]):
                return "INVALID"
            if digest(evidence_path(root,report["path"])) != report["sha256"]:
                return "DIGEST_MISMATCH"
            reports_by_kind[report["kind"]] = report
        if not set(item["reportKinds"]).issubset(reports_by_kind):
            return "MISSING_REPORT_KIND"
    except (KeyError,TypeError,OSError,ValueError):
        return "INVALID_REPORT"
    return "PASS"

def run(matrix, receipts, root, source, bundles, scope):
    root = root.resolve()
    rows = []
    for item in matrix["criteria"]:
        if scope not in item["scopes"]:
            continue
        matches = [r for r in receipts if isinstance(r,dict) and r.get("id") == item["id"]]
        outcome = "AMBIGUOUS" if len(matches)>1 else evaluate_one(item,matches[0] if matches else None,root,source,bundles)
        raw = matches[0].get("failureCategory") if len(matches)==1 else None
        rows.append({"id":item["id"],"platform":item["platform"],"target":item["target"],
                     "outcome":outcome,"category":raw if isinstance(raw,str) and raw in CATEGORIES else "unknown"})
    return rows, bool(rows) and all(x["outcome"] == "PASS" for x in rows)

if __name__ == "__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--matrix",default="qa/acceptance.json")
    p.add_argument("--receipts",required=True,help="One JSON array of recorded receipts")
    p.add_argument("--evidence-root",required=True)
    p.add_argument("--source",required=True)
    p.add_argument("--android-apk-sha256")
    p.add_argument("--ios-ipa-sha256")
    p.add_argument("--scope",choices=["dev","android","ios","release"],default="dev")
    p.add_argument("--ai-brief",action="store_true",help="Print an advisory-only brief; never contacts an API")
    args=p.parse_args()
    rows,passed=run(json.loads(Path(args.matrix).read_text()),json.loads(Path(args.receipts).read_text()),
        Path(args.evidence_root),args.source,{"android":args.android_apk_sha256,"ios":args.ios_ipa_sha256},args.scope)
    result={"scope":args.scope,"passed":passed,"results":rows}
    if args.ai_brief:
        result["review_prompt"]="From the sanitized IDs and failure categories only, suggest missing coverage, likely failures, and the next reproducible test. Do not mark PASS, release, change artifacts, or request secrets."
    print(json.dumps(result,ensure_ascii=False,indent=2))
    raise SystemExit(0 if passed else 2)
