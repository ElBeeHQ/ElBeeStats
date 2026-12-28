# ElBee Stats: daily history with no gaps

ElBee Stats saves a snapshot each time it refreshes, so when your Mac is asleep or the app is closed, there are gaps. GitHub only keeps the running download totals and 14 days of traffic, so a gap can't be filled in later.

This GitHub Action fills them. Once a day it saves your repositories' release download counts, stars, forks and (with a token) 14 days of traffic as a small JSON file in a repository of your own. ElBee Stats reads those files and adds them to its history. It never changes or replaces the snapshots it took itself, and a file it has already read is never added twice.

## Set it up (about 5 minutes)

1. **Create a repository** on GitHub to hold the snapshots, for example `your-name/elbee-stats-history`. Private is fine. Tick **Add a README file** so it isn't empty.
2. **Add the workflow.** In ElBee Stats, open **Settings › Data** and choose **How to set this up › Copy What Goes In It**. In the new repository, choose **Add file › Create new file**, name it `.github/workflows/elbee-stats-snapshot.yml`, paste, and commit.
3. **Add the list of repositories.** In **Settings › Data**, choose **Copy the List**. Create `elbee-stats.json` at the top of the new repository, paste, and commit. To change the list later, edit this file.
4. **Optional: a token, for traffic and private repositories.** Public repositories' downloads and stars need nothing more. For traffic (views and clones) or private repositories:
   1. On GitHub, open **Settings › Developer settings › Personal access tokens › Fine-grained tokens › Generate new token**.
   2. Name it `ElBee Stats history`. Set an expiry date (GitHub allows up to a year; you'll need a new one then).
   3. **Repository access:** choose **Only select repositories** and pick the repositories in your list.
   4. **Repository permissions:** **Administration: Read-only** (GitHub needs it for traffic) and **Contents: Read-only** (for private repositories' releases). **Metadata: Read-only** is added by itself. Nothing else.
   5. Generate it and copy it.
   6. In the history repository, open **Settings › Secrets and variables › Actions › New repository secret**. Name: `ELBEE_STATS_TOKEN`. Paste the token and save.
5. **Run it once now.** In the history repository, open **Actions**, choose **ElBee Stats snapshot**, then **Run workflow**. After a minute there's a file in `snapshots/`.
6. **Point ElBee Stats at it.** In **Settings › Data**, enter the repository (`your-name/elbee-stats-history`) and choose **Fetch Now**. ElBee Stats reads it with the Personal Access Token you added in **Settings › GitHub**. For a private history repository, that token needs **Contents: Read-only** on it.

After that it runs every day at 03:17 UTC, and ElBee Stats imports new files when it opens and after its scheduled refreshes, at most every 6 hours.

## What it can and can't do

- **Permissions:** the workflow's own token can only write to the history repository (`contents: write`). Other repositories are read with `ELBEE_STATS_TOKEN` if you added it, and otherwise without any token, which works for public repositories.
- **Size:** each file is a few KB, so a year of daily files is a few MB.
- **Cost:** a run takes well under a minute on an Ubuntu runner. Private repositories use your GitHub Actions minutes; the free allowance covers this many times over.
- **Paused schedules:** GitHub pauses scheduled workflows in a repository with no activity for 60 days. The daily commits count as activity, but if the workflow ever stops, open **Actions** and turn it back on.
- **History before you set it up** can't be recovered. GitHub doesn't keep it.

## File format

`snapshots/YYYY/MM/YYYY-MM-DDTHHMMZ.json`:

```json
{
  "format": 1,
  "takenAt": "2026-11-20T03:17:42Z",
  "repositories": [
    {
      "fullName": "your-name/your-app",
      "stars": 120, "forks": 8, "watchers": 9, "openIssues": 3,
      "assets": [ { "id": 123, "name": "App-1.4.0.dmg", "releaseID": 9, "tag": "v1.4.0", "downloads": 4512 } ],
      "traffic": {
        "views":  [ { "timestamp": "2026-11-19T00:00:00Z", "count": 40, "uniques": 12 } ],
        "clones": [ { "timestamp": "2026-11-19T00:00:00Z", "count": 5, "uniques": 2 } ]
      }
    }
  ]
}
```

`traffic` is `null` without a token. Draft releases are left out.
