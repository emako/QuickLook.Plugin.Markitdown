import shutil
from pathlib import Path

bin_dir = Path(__file__).parent / "bin"

deleted = 0
for pycache in bin_dir.rglob("__pycache__"):
    if pycache.is_dir():
        shutil.rmtree(pycache)
        print(f"Deleted: {pycache}")
        deleted += 1

print(f"\nDone. {deleted} __pycache__ director{'y' if deleted == 1 else 'ies'} removed.")
