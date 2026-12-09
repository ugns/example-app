#!/usr/bin/env python3
"""Print actionable Grype findings without hiding the scanner's exit status."""

import json
import sys
from pathlib import Path


def main():
    report = json.loads(Path(sys.argv[1]).read_text())
    print("Severity | Vulnerability | Package | Installed | Fixed versions")
    for match in report.get("matches", []):
        vuln = match["vulnerability"]
        artifact = match["artifact"]
        if vuln["severity"].lower() not in {"high", "critical"}:
            continue
        fix = vuln.get("fix", {})
        print(
            " | ".join(
                [
                    vuln["severity"],
                    vuln["id"],
                    artifact["name"],
                    artifact["version"],
                    ", ".join(fix.get("versions", [])) or "none",
                ]
            )
        )


if __name__ == "__main__":
    main()
