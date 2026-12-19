![Sluice — Explore Postgres. See what changed.](assets/banner.svg)

**Sluice is a native PostgreSQL client for macOS.** Pin the results of a query, run it again, and see which records changed. Inspect JSON, search the grid, and copy the rows you need.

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

## Connect to your own database

```sh
open build/Sluice.app
```

Enter the host, port, database, user and password. Press **⌘ Return** to run the selection or the entire editor. Click **Tables** and double-click a table to preview up to 500 rows without replacing your draft.

Each run opens a fresh connection and starts a read-only transaction with a 60-second statement timeout. Use a restricted database role and trusted SQL. Remote connections request certificate and hostname verification through libpq. Localhost and loopback connections use SSL when available. The app has no account or telemetry.

## Compare reliably

Put a unique, non-null key first and keep the column names in the same order. Pinning captures the whole completed result, including rows hidden by search. Comparison uses PostgreSQL's text output. A row marked **Removed** has left the query result, which can happen when a filter stops matching.

The grid receives immutable Rust pages as rows arrive. Fetching stops at one million rows or 192 MiB of packed data per result, whichever comes first. Actual process memory can be higher. Partial results are labelled and cannot be compared. CSV exports include the current filter. Treat untrusted CSV values as potentially executable formulas in spreadsheet software.

## Verify the build

Run `bash build.sh && bash demo.sh --check` from a Mac desktop. The test opens the app, inspects JSON, compares deliveries, cancels a slow query, checks write rejection and navigates to row 750,000 in a million-row result. It also checks the over-limit case. Run `cargo test` for the Rust page store and ordered comparison experiment. The desktop app uses AppKit, Rust and libpq.

[Report a problem or share a workflow](https://github.com/TejasMehra/Sluice/issues). Include your macOS and Postgres versions and a small example using invented data. Please leave out credentials and customer information.
