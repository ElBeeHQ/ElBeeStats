import Foundation

/// The files Settings › History copies for the history Action. `workflow` must stay identical to
/// `Distribution/history-action/elbee-stats-snapshot.yml` (a test checks).
nonisolated enum HistoryActionFiles {
    static let workflow = #"""
# ElBee Stats: daily snapshot of your repositories' release downloads, stars and 14-day traffic.
# Put this file at .github/workflows/elbee-stats-snapshot.yml in a repository of your own (private is fine),
# with elbee-stats.json beside it at the repository root. See README.md in ElBee Stats' history-action folder.
name: ElBee Stats snapshot

on:
  schedule:
    - cron: "17 3 * * *"   # every day at 03:17 UTC
  workflow_dispatch:        # and whenever you press "Run workflow"

# The only permission the built-in token gets: to commit the snapshot files to this repository.
permissions:
  contents: write

concurrency:
  group: elbee-stats-snapshot
  cancel-in-progress: false

jobs:
  snapshot:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@v4

      - name: Take a snapshot
        env:
          # Reads other repositories with your fine-grained token when you've added one as the secret
          # ELBEE_STATS_TOKEN (needed for traffic and private repositories); otherwise with the built-in
          # token, which can read public repositories' releases.
          GH_TOKEN: ${{ secrets.ELBEE_STATS_TOKEN || github.token }}
          HAS_TOKEN: ${{ secrets.ELBEE_STATS_TOKEN != '' }}
        run: |
          set -euo pipefail
          taken=$(date -u +%Y-%m-%dT%H:%M:%SZ)
          dir="snapshots/$(date -u +%Y)/$(date -u +%m)"
          file="$dir/$(date -u +%Y-%m-%dT%H%MZ).json"
          mkdir -p "$dir"
          entries=()
          for repo in $(jq -r '.repositories[]' elbee-stats.json); do
            echo "::group::$repo"
            if ! info=$(gh api "repos/$repo"); then
              echo "::warning::Couldn't read $repo; skipped."
              echo "::endgroup::"; continue
            fi
            assets=$(gh api --paginate "repos/$repo/releases?per_page=100" \
              --jq '.[] | select(.draft | not) | . as $r | .assets[] |
                    {id, name, releaseID: $r.id, tag: $r.tag_name, downloads: .download_count}' | jq -s '.')
            traffic='null'
            if [ "$HAS_TOKEN" = "true" ]; then
              views=$(gh api "repos/$repo/traffic/views" --jq '[.views[] | {timestamp, count, uniques}]' 2>/dev/null || echo 'null')
              clones=$(gh api "repos/$repo/traffic/clones" --jq '[.clones[] | {timestamp, count, uniques}]' 2>/dev/null || echo 'null')
              traffic=$(jq -n --argjson v "$views" --argjson c "$clones" '{views: $v, clones: $c}')
            fi
            entries+=("$(jq -n --argjson i "$info" --argjson a "$assets" --argjson t "$traffic" '{
              fullName: $i.full_name, stars: $i.stargazers_count, forks: $i.forks_count,
              watchers: $i.subscribers_count, openIssues: $i.open_issues_count, assets: $a, traffic: $t }')")
            echo "::endgroup::"
          done
          printf '%s\n' "${entries[@]}" | jq -s --arg taken "$taken" '{format: 1, takenAt: $taken, repositories: .}' > "$file"
          echo "Saved $file ($(jq '.repositories | length' "$file") repositories)"

      - name: Commit the snapshot
        run: |
          git config user.name "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
          git add snapshots
          git diff --cached --quiet && exit 0
          git commit -m "Snapshot $(date -u +%Y-%m-%d)"
          git push || (git pull --rebase && git push)

"""#

    /// `elbee-stats.json` listing `repositories` ("owner/name").
    static func repositoryList(_ repositories: [String]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        let data = (try? encoder.encode(["repositories": repositories])) ?? Data()
        return (String(data: data, encoding: .utf8) ?? "{}") + "\n"
    }
}
