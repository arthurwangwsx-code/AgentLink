"""Produce development receipts from an actual Flutter machine log, not from prose."""

import argparse
import json
from pathlib import Path

from qa_gate import REV, digest, evidence_path

CHECKS = {
    "SSH-01": ("unit", {
        "empty and incorrect pins never match": ["fingerprint_missing_denied","fingerprint_mismatch_denied"],
        "paths remain separate SSH arguments and reject controls": ["command_quote","unsafe_command_rejected"],
    }),
    "ACP-01": ("unit", {
        "paths remain separate SSH arguments and reject controls": ["unsafe_command_rejected"],
        "JSONL tolerates packet splitting with multibyte text": ["split_utf8_frames"],
        "invalid, partial and oversized frames are rejected": ["frame_bounds"],
    }),
    "UX-01": ("widget", {
        "history is a separate full-screen route and settings offers SSH verification": ["fullscreen_history","settings_ssh_gate"]
    }),
    "HIST-01": ("unit", {
        "history is atomically replaced in write order and can reopen": ["ordered_atomic_archive"],
        "corrupt or future archive is never overwritten": ["preserve_corrupt_or_future_archive"],
    }),
    "MD-01": ("widget", {
        "Markdown remote image is replaced with a local placeholder": ["images_do_not_fetch"],
        "active stream stays plain and large Markdown preview is bounded": ["stream_plain_preview_bounded"],
    }),
}

def results(path):
    names, results = {}, {}
    ended = False
    with path.open() as stream:
        for line in stream:
            if not line.lstrip().startswith("{"):
                continue
            event = json.loads(line)
            match event.get("type"):
                case "testStart":
                    test = event.get("test",{})
                    names[test["id"]] = test["name"]
                case "testDone":
                    k = event["testID"]
                    if k in results:
                        raise ValueError("duplicate terminal test event")
                    results[k] = event.get("result")=="success" and not event.get("hidden") and not event.get("skipped")
                case "done":
                    ended = event.get("success") is True
    return names,results,ended

def make(root, rel, source, exit_code):
    if not REV.fullmatch(source) or type(exit_code) is not int:
        raise ValueError("source and exit code required")
    path=evidence_path(root.resolve(),rel)
    names, done, completed=results(path)
    receipts=[]
    for criterion,(target,assertions) in CHECKS.items():
        verified=[]
        for name, ids in assertions.items():
            matches = [k for k,v in names.items() if v==name]
            if len(matches)==1 and done.get(matches[0]) is True:
                verified.extend(ids)
        if exit_code!=0 or not completed:
            verdict = "FAIL"
        else:
            verdict = "PASS" if len(verified)==sum(map(len,assertions.values())) else "NOT_RUN"
        receipts.append(dict(schema=1,id=criterion,source=source,target=target,platform="shared",
            verdict=verdict,exitCode=exit_code,assertions=verified,
            reports=[dict(kind="flutter-machine",path=rel,sha256=digest(path))]))
    return receipts

if __name__ == "__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--evidence-root",type=Path,required=True)
    p.add_argument("--report",required=True)
    p.add_argument("--source",required=True)
    p.add_argument("--exit-code",required=True,type=int)
    args=p.parse_args()
    print(json.dumps(make(args.evidence_root,args.report,args.source,args.exit_code),indent=2))
