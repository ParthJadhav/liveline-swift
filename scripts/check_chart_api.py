"""Compare the documented initializer labels with the public Swift symbol graph."""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
graph = root / ".build/out/symbolgraph/Liveline.symbols.json"
if not graph.is_file():
    raise SystemExit("Run swift package dump-symbol-graph --minimum-access-level public first")
public = {
    "LivelineChart" + symbol["pathComponents"][1].removeprefix("init")
    for symbol in json.loads(graph.read_text())["symbols"]
    if symbol["kind"]["identifier"] == "swift.init"
    and symbol["pathComponents"][0] == "LivelineChart"
}
index = (root / "Docs/API.md").read_text().split("### Public initializer index", 1)[1].split("```swift", 1)[1].split("```", 1)[0]
documented = set(re.findall(r"^LivelineChart\(.+\)$", index, re.MULTILINE))
if not public or public != documented:
    raise SystemExit(f"Missing {sorted(public - documented)}\nStale {sorted(documented - public)}")
print(f"Verified all {len(public)} public LivelineChart initializers")
