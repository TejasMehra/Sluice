![Sluice — Explore Postgres. See what changed.](assets/banner.svg)

**Sluice is a native PostgreSQL client for macOS.** Stream results into a Rust-backed grid, drill into a column, and compare two runs by key. The v0.2 preview uses AppKit and libpq. No account or telemetry.

![Sluice showing a failed webhook delivery and its JSON payload](assets/workspace.png)

## Try it with 10,000 webhook deliveries

Requires macOS, Apple Command Line Tools, Rust 1.85+ with Cargo and [Homebrew](https://brew.sh). This developer preview builds locally and links to Homebrew's libpq.

```sh
brew install postgresql@17
git clone https://github.com/TejasMehra/Sluice.git
cd Sluice
bash build.sh
bash demo.sh
```

The demo starts a temporary PostgreSQL database on a private Unix socket. Quit Sluice to stop it and remove the sample database. To come back later, double-click **Try Sluice.command**.

1. Select delivery **7** to inspect its failed invoice event.
2. Click **Pin result**, then **Simulate retry**. A second query shows what a successful retry would look like. No webhook is sent.
3. Click **Compare**. You'll see 1,428 changed deliveries, each shown as a before and after pair.
4. Search for `failed` to isolate the original failures. Clear the search to see both sides again.

## Explore the grid

- **Jump to a row.** Select **One million rows** in the demo sidebar, type `750000` in **Go to row** and press Return. Search for `750000` to isolate it.
- **Explore a column.** Return to **All deliveries**. Click the **account** header and select a value in the inspector to filter all loaded rows. The chart shows the four most common values in a sample of up to 10,000 displayed rows or 2 MB of column text.
- **Keep drafts open.** Press **⌘ N** and switch drafts with the menu above the editor. The grid stays on the last run. The four most recent queries and your drafts live in memory until you quit.
- **Take the results with you.** Select rows and press **⌘ C**, or export the filtered grid to CSV.

## Connect to your own database

```sh
open build/Sluice.app
```

Enter the host, port, database, user and password. Press **⌘ Return** to run the selection or the entire editor. Click **Browse tables** and double-click a table to preview up to 500 rows without replacing your draft.

Each run opens a fresh connection and starts a read-only transaction with a 60-second statement timeout. Use a restricted database role and trusted SQL. Remote connections request certificate and hostname verification through libpq. Localhost and loopback connections use SSL when available. The query library loads templates for review on your own connection. Only the demo runs recipes immediately.

## Compare reliably

Put a unique, non-null key first and keep the column names in the same order. Pinning captures the whole completed result, including rows hidden by search. Comparison uses PostgreSQL's text output. A row marked **Removed** has left the query result, which can happen when a filter stops matching.

The grid receives immutable Rust pages as rows arrive. Fetching stops at one million rows or 192 MiB of packed data per result, whichever comes first. Actual process memory can be higher. Partial results are labelled and cannot be compared. CSV exports include the current filter. Treat untrusted CSV values as potentially executable formulas in spreadsheet software.

## Verify the build

Run `bash build.sh && bash demo.sh --check` from a Mac desktop. The test opens the app, inspects JSON, compares deliveries, cancels a slow query, checks write rejection and navigates to row 750,000 in a million-row result. It also checks the over-limit case. Run `cargo test` for the Rust page store and ordered comparison experiment. The desktop app uses AppKit, Rust and libpq.

### Local performance check

Apple M5, macOS 26.6, PostgreSQL 17 over a Unix socket. Each cell shows all three runs with the median in bold.

| Build | One million integers (ms) | Peak app RSS (MiB) |
| --- | --- | --- |
| 0.1 · `2f2d015` | 176 / **175** / 173 | 198.8 / **198.8** / 198.7 |
| 0.2 · `37507b8` | 118 / **119** / 135 | **141.4** / 143.2 / 140.9 |

Timing includes connection setup and loading the result into the workspace. It excludes waiting for the display to paint. Wider values and networked databases need separate measurements.

Run `bash compare-builds.sh` from a full checkout to compare the current commit with the first preview. Both builds use the same original UI test and three alternating runs. The script reports elapsed time for a local million-integer query and the app’s peak resident memory across the entire test. It opens six temporary demo windows in sequence.

[Report a problem or share a workflow](https://github.com/TejasMehra/Sluice/issues). Include your macOS and Postgres versions and a small example using invented data. Please leave out credentials and customer information.
