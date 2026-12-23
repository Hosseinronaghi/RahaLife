//! Pure functions only. No I/O, allocation across the ABI, or database access.
/// A stable, scalar ABI. A negative result means unsupported input.
#[no_mangle]
pub extern "C" fn raha_eval(op: i32, a: i32, b: i32, c: i32, d: i32) -> i32 {
    match op {
        0 => 110,
        // Recurrence: clamp the source day to the selected calendar month.
        1 if (1..=31).contains(&a) && (28..=31).contains(&b) => a.min(b),
        // Thirty-day habit window. Bit zero is today, which can still be completed.
        2 if (0..1<<30).contains(&a) && (0..1<<30).contains(&b) => {
            let hits = a & b;
            let mut streak = 0;
            for i in 0..30 {
                if hits & (1<<i) != 0 { streak += 1; }
                else if i > 0 && a & (1<<i) != 0 { break; }
            }
            (a.count_ones() as i32) << 12 | streak << 6 | hits.count_ones() as i32
        }
        // Scheduled course day, using UTC calendar-day differences.
        3 if a >= 0 && (1..=365).contains(&b) => i32::from(a % b == 0),
        // Posting: no movement, debit, credit or internal transfer.
        4 if (0..=1).contains(&b) && (0..=1).contains(&c) => match a {
            1 => 2, 2 => 1, 3 | 6 => 3*c, 4 | 7 => b, 5 => 2*b, _ => -1
        },
        // Fold the comparison flags for one vector clock component.
        5 if (0..=3).contains(&a) && b >= 0 && c >= 0 => {
            a | i32::from(b < c) | (i32::from(b > c) << 1)
        }
        // Select a validated range from a chunked attachment.
        6 if a >= 0 && b >= 0 && c >= 0 && d >= 0 => {
            let end = (a as i64 + b as i64).min(c as i64 + d as i64);
            (end - a.max(c) as i64).max(0) as i32
        }
        // Canonicalize Persian, Arabic and Latin search variants only.
        7 => match a {
            0x064a | 0x0649 => 0x06cc,
            0x0643 => 0x06a9,
            0x0660..=0x0669 => a - 0x0660 + 48,
            0x06f0..=0x06f9 => a - 0x06f0 + 48,
            0x200c => 32,
            0x0640 | 0x064b..=0x065f => 0,
            _ => a,
        },
        _ => -1,
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn calendar_and_course() {
        for days in 28..=31 {
            for date in 1..=31 { assert_eq!(raha_eval(1,date,days,0,0),date.min(days)); }
        }
        for step in 1..=365 {
            for n in 0..731 {assert_eq!(raha_eval(3,n,step,0,0),i32::from(n%step==0));}
        }
        assert_eq!(raha_eval(3,0,0,0,0),-1);
        assert_eq!(raha_eval(2,0b1111,0b1110,0,0),4<<12|3<<6|3);
    }
    #[test]
    fn cash_and_clock() {
        assert_eq!(raha_eval(4,7,0,0,0),0);
        assert_eq!(raha_eval(4,7,1,0,0),1);
        assert_eq!(raha_eval(5,1,6,1,0),3);
        assert_eq!(raha_eval(6,i32::MAX,10,i32::MAX,20),10);
        assert_eq!(raha_eval(99,0,0,0,0),-1);
    }
}
