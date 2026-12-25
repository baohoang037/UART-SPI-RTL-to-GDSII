# Print the numbers that matter from a LibreLane run.
#   python3 scripts/show_metrics.py runs/good
import json, sys
run = sys.argv[1] if len(sys.argv) > 1 else "runs/good"
m = json.load(open(f"{run}/final/metrics.json"))
rows = [
    ("Standard cells (incl. tap cells)", "design__instance__count__stdcell"),
    ("Flip-flops", "design__instance__count__class:sequential_cell"),
    ("Die bounding box (um)", "design__die__bbox"),
    ("Utilization", "design__instance__utilization"),
    ("Worst setup slack, all corners (ns)", "timing__setup__ws"),
    ("Worst hold slack, all corners (ns)", "timing__hold__ws"),
    ("Setup violations", "timing__setup_vio__count"),
    ("Hold violations", "timing__hold_vio__count"),
    ("Max slew violations (warning)", "design__max_slew_violation__count"),
    ("Routed wire length (um)", "route__wirelength"),
    ("Magic DRC errors", "magic__drc_error__count"),
    ("KLayout DRC errors", "klayout__drc_error__count"),
    ("LVS errors", "design__lvs_error__count"),
    ("Antenna violations", "route__antenna_violation__count"),
    ("Total power (W)", "power__total"),
]
for name, key in rows:
    v = m.get(key)
    print(f"{name:40s} {round(v, 3) if isinstance(v, float) else v}")
