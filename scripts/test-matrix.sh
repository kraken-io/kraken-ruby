#!/usr/bin/env bash
# Run the specs on every supported Ruby, in the official ruby Docker images.
#
#   scripts/test-matrix.sh              # Ruby 2.1 to 4.0
#   scripts/test-matrix.sh 2.1 3.4      # only these versions
#   KRAKEN_LIVE=1 scripts/test-matrix.sh 4.0   # include the live API specs (.env)
#
# Gems are installed into .matrix/docker/<version> and reused by the next run.
# The newest version also checks for 100% line and branch coverage.
set -u
cd "$(dirname "$0")/.."

SUPPORTED="2.1 2.2 2.3 2.4 2.5 2.6 2.7 3.0 3.1 3.2 3.3 3.4 4.0"
NEWEST="4.0"

passed=() failed=()
for version in ${*:-$SUPPORTED}; do
    echo "=== Ruby $version"
    install="gem install --conservative --no-document -v '~> 3.0' rspec"
    coverage=0
    if [ "$version" = "$NEWEST" ]; then
        install="$install && gem install --conservative --no-document simplecov"
        coverage=1
    fi
    if docker run --rm \
        -v "$PWD:/app" -w /app \
        -e GEM_HOME="/app/.matrix/docker/$version" \
        -e COVERAGE="$coverage" \
        -e KRAKEN_LIVE="${KRAKEN_LIVE:-}" \
        -e KRAKEN_LIVE_FULL="${KRAKEN_LIVE_FULL:-}" \
        "ruby:$version-slim" \
        sh -c "($install) >/dev/null && ruby .matrix/docker/$version/bin/rspec"; then
        passed+=("$version")
    else
        failed+=("$version")
    fi
done

echo
echo "passed: ${passed[*]:-none}"
echo "failed: ${failed[*]:-none}"
[ ${#failed[@]} -eq 0 ]
