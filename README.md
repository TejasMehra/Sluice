![Sluice — Explore Postgres. See what changed.](assets/banner.svg)

# Sluice

A native PostgreSQL client for macOS that shows exactly which rows changed between two queries. Save a result before a deploy or retry, rerun the query, and click through to the records that still need attention.

**[Watch the 20-second launch film](assets/sluice-launch.mp4)** · [Run the demo](#try-the-five-minute-investigation) · [Share a workflow](https://github.com/TejasMehra/Sluice/issues/new?template=workflow.md)

![A retry of 10,000 webhook deliveries, with before-and-after values and the remaining failures](assets/workspace.png)

## Try the five-minute investigation

This is the 0.3 developer alpha. Building locally requires macOS, Apple Command Line Tools, Rust 1.85+ with Cargo and [Homebrew](https://brew.sh).

```sh
brew install postgresql@17
git clone https://github.com/TejasMehra/Sluice.git
cd Sluice
bash demo.sh
```

The demo opens a real, temporary PostgreSQL database with 10,000 synthetic webhook deliveries. It runs two read-only queries to simulate a retry. No webhook is sent.

1. **Find the exceptions.** Of 1,428 failures, 1,143 recovered. Click **Still failed** in the right pane to isolate the other 285. Click again to clear.
2. **Follow a group.** Click the green band to see recovered deliveries. Select a row to inspect its old and new values. The chart counts matched keys across the full comparison, independent of grid searches.
3. **Investigate another field.** Click the account header to group by account. Choose **All deliveries** in the sidebar to start over.

Trying Sluice for the first time? Tell me which deliveries you found and where you got stuck, even if that was during setup. [Join the five-minute alpha test](https://github.com/TejasMehra/Sluice/issues/1).

Quit with ⌘ Q to dispose of the local database. Double-click **Try Sluice.command** to run it again.

## Explore the grid

- **Jump to a row.** Select **One million rows** in the demo sidebar, type `750000` in **Go to row** and press Return. Search for `750000` to isolate it.
- **Explore a column.** Return to **All deliveries**. Click the **account** header and select a value in the inspector to filter all loaded rows. The chart shows the four most common values in a sample of up to 10,000 displayed rows or 2 MB of column text.
- **Keep drafts open.** Press **⌘ N** and switch drafts with the menu above the editor. The grid stays on the last run. The three most recent queries and your drafts live in memory until you quit.
- **Take the results with you.** Select rows and press **⌘ C**, or export the filtered grid to CSV.

## Connect to your own database

```sh
open build/Sluice.app
```

Enter the host, port, database, user and password. Press **⌘ Return** to run the selection or the entire editor. Use **Save connection** to remember the endpoint and role in macOS preferences. Re-enter the password when reconnecting. Click **Browse tables** and double-click a table to preview up to 500 rows without replacing your draft.

Each run opens a fresh connection and starts a read-only transaction with a 60-second statement timeout. Use a restricted database role and trusted SQL. Remote connections request certificate and hostname verification through libpq. Localhost and loopback connections use SSL when available. The query library loads templates for review on your own connection. Only the demo runs recipes immediately.

## Compare reliably

Select one unique, non-null column under **Match by**. Keep the column names in the same order. Pin a complete result and rerun the same SQL to compare automatically. For two different queries, use **Compare**. Hover over the timestamps to review both statements.

For a later session, choose **Save baseline** (⌘ S) on a complete query result. In the original connection, choose **Open baseline** (⌘ O), review the SQL, then press ⌘ Return. Nothing runs on open.

**A .sluice file contains unencrypted SQL, connection metadata and all returned rows.** Choose a private location and open only trusted files. The password field is excluded. Saved baselines are limited to 100,000 rows, one million cells and 16 MiB.

Each key appears once. Changed cells show original and current values. Copy and CSV use the current value, or the old value for removed rows. The transition panel handles short categorical values up to 64 UTF-8 bytes and up to 32 distinct transitions. It lists the five most frequent transitions and draws bands when there are five or fewer.

Pinning captures the whole completed result, including rows hidden by search. Comparison uses PostgreSQL's text output. A row marked **Removed** has left the query result, which can happen when a filter stops matching.

The grid receives immutable Rust pages as rows arrive. Fetching stops at one million rows or 192 MiB of packed data per result, whichever comes first. Actual process memory can be higher. Partial results are labelled and cannot be compared. CSV exports include the current filter. Treat untrusted CSV values as potentially executable formulas in spreadsheet software.

## Verify the build

Run `bash build.sh && bash demo.sh --check` from a Mac desktop. The test opens the app, inspects JSON, compares deliveries, cancels a slow query, checks write rejection and navigates to row 750,000 in a million-row result. It also checks the over-limit case. Run `cargo test` for the Rust page store and ordered comparison experiment. The desktop app uses AppKit, Rust and libpq.

Run `python3 package.py` to create a local test ZIP with bundled client libraries. The script extracts it to a new path, verifies the ad hoc signatures, and exercises the demo and normal connection screen. This build is for local testing. Public distribution still needs Developer ID signing, notarization and verification on a clean Mac.

### Historical performance check

Apple M5, macOS 26.6, PostgreSQL 17 over a Unix socket. Each cell shows all three runs with the median in bold.

| Build | One million integers (ms) | Peak app RSS (MiB) |
| --- | --- | --- |
| 0.1 · `2f2d015` | 176 / **175** / 173 | 198.8 / **198.8** / 198.7 |
| 0.2 · `37507b8` | 118 / **119** / 135 | **141.4** / 143.2 / 140.9 |

Timing includes connection setup and loading the result into the workspace. It excludes waiting for the display to paint. Wider values and networked databases need separate measurements.

Run `bash compare-builds.sh` from a full checkout to compare the first two previews. Both builds use the same original UI test and three alternating runs. The script reports elapsed time for a local million-integer query and the app’s peak resident memory across the entire test. It opens six temporary demo windows in sequence.

[Report a problem or share a workflow](https://github.com/TejasMehra/Sluice/issues). Include your macOS and Postgres versions and a small example using invented data. Please leave out credentials and customer information.
