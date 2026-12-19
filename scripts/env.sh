# Paths and options shared by all scripts. Source this file.
# Export a variable before running a script to override its default.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# Directory with the patched llvm-bolt and perf2bolt.
: "${BOLT_NEW:=/opt/bolt/new/bin}"
# Directory with llvm-bolt built from the unmodified base commit.
: "${BOLT_BASE:=/opt/bolt/base/bin}"
# Where scripts write binaries, profiles and logs.
: "${WORK:=$ROOT/work}"
# Where scripts write measurements.
: "${RESULTS:=$ROOT/results}"
# Core that measured programs are pinned to.
: "${CPU:=2}"

# BOLT options used for every variant, with and without the hint pass.
# -bolt-info=0 leaves out the note that records the path and revision of the
# tool, so that outputs of the two BOLT builds can be compared byte by byte.
BOLT_OPTS="-reorder-blocks=ext-tsp -reorder-functions=cdsort -split-functions -split-all-cold -split-eh -icf -bolt-info=0"

export ROOT BOLT_NEW BOLT_BASE WORK RESULTS CPU BOLT_OPTS
