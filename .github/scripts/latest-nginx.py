"""Select the newest stable nginx SRPM available for both EL targets."""
import re
import sys
from pathlib import Path


def releases(index, major):
    pattern = rf'href="nginx-(\d+\.\d+\.\d+)-(\d+)\.el{major}\.ngx\.src\.rpm"'
    return {
        (*map(int, version.split(".")), int(revision))
        for version, revision in re.findall(pattern, Path(index).read_text())
    }


common = releases(sys.argv[1], 9) & releases(sys.argv[2], 10)
if not common:
    sys.exit("No matching nginx source RPM release in the EL9 and EL10 indexes")
major, minor, patch, release = max(common)
print(f"{major}.{minor}.{patch} {release}")
