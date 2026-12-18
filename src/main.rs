use std::time::Instant;

#[derive(Debug, PartialEq)]
enum Change<T> {
    Added(T),
    Removed(T),
    Changed(T, T),
}

// Both inputs must be complete and ordered by the same unique key.
fn compare<T: PartialEq, K: Ord>(
    before: impl Iterator<Item = T>,
    after: impl Iterator<Item = T>,
    key: impl Fn(&T) -> K,
    mut emit: impl FnMut(Change<T>),
) -> Result<(), &'static str> {
    use std::cmp::Ordering::*;
    let (mut left, mut right) = (before.peekable(), after.peekable());
    let mut previous = None;
    loop {
        let (current, order) = match (left.peek(), right.peek()) {
            (None, None) => return Ok(()),
            (Some(a), None) => (key(a), Less),
            (None, Some(b)) => (key(b), Greater),
            (Some(a), Some(b)) => {
                let (x, y) = (key(a), key(b));
                let order = x.cmp(&y);
                (x.min(y), order)
            }
        };
        if previous.is_some_and(|p| p >= current) {
            return Err("Duplicate or unordered key. Discard partial comparison.");
        }
        previous = Some(current);
        match order {
            Less => emit(Change::Removed(left.next().unwrap())),
            Greater => emit(Change::Added(right.next().unwrap())),
            Equal => {
                let (a, b) = (left.next().unwrap(), right.next().unwrap());
                if a != b {
                    emit(Change::Changed(a, b))
                }
            }
        }
    }
}

fn main() {
    let n = 1_000_000u64;
    let start = Instant::now();
    let before = (1..=n).map(|id| (id, if id % 100_000 == 0 { "stuck" } else { "sent" }));
    let after = (2..=n + 1).map(|id| (id, "sent"));
    let mut counts = [0; 3];
    compare(
        before,
        after,
        |r| r.0,
        |change| {
            counts[match change {
                Change::Added(_) => 0,
                Change::Removed(_) => 1,
                Change::Changed(..) => 2,
            }] += 1;
            println!("{change:?}");
        },
    )
    .unwrap();
    assert_eq!(counts, [1, 1, 10]);
    println!(
        "Synthetic comparison only | {n} rows per run | 1 added, 1 removed, 10 changed | {:?}",
        start.elapsed()
    );
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn distinguishes_null_from_empty_and_handles_tails() {
        let mut changes = vec![];
        compare(
            [(1, None), (2, None), (4, None)].into_iter(),
            [(1, Some("")), (2, None), (3, None)].into_iter(),
            |r| r.0,
            |c| changes.push(c),
        )
        .unwrap();
        assert_eq!(
            changes,
            vec![
                Change::Changed((1, None), (1, Some(""))),
                Change::Added((3, None)),
                Change::Removed((4, None))
            ]
        );
    }
    #[test]
    fn rejects_ambiguous_inputs() {
        for bad in [[1, 1], [2, 1]] {
            assert!(compare(bad.into_iter(), std::iter::empty(), |x| *x, |_| {}).is_err());
            assert!(compare(1..=2, bad.into_iter(), |x| *x, |_| {}).is_err());
        }
    }
}
