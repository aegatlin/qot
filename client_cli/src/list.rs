//! How `qot list` and `qot show` lay notes out. On a terminal a note is
//! word-wrapped under its number and a long one (a voice memo's transcript)
//! is cut to a preview, so one note can't bury the others; `qot show <n>`
//! prints all of it. Piped or redirected, nothing is wrapped, cut or
//! coloured, so `qot list | grep` sees every word. All of it is pure:
//! `main.rs` asks the terminal for its width and prints the lines.

use crate::service::Note;

/// A note longer than this many lines on screen is cut to this many, plus
/// a line saying how much more there is. One line over is shown whole: the
/// "more" line would take the same room.
pub const PREVIEW_LINES: usize = 3;
/// Text is wrapped no wider than this, however wide the window is.
const MAX_WIDTH: usize = 100;
/// The width when the terminal doesn't say.
const DEFAULT_WIDTH: usize = 80;
/// The narrowest a note's text is wrapped to, in a very narrow window.
const MIN_TEXT_WIDTH: usize = 20;

/// The terminal the output goes to.
#[derive(Debug, PartialEq, Eq)]
pub struct Screen {
    pub width: usize,
    pub color: bool,
}

/// The screen to lay out for, or `None` when the output isn't a terminal.
/// Colour is off when `$NO_COLOR` is set to anything or `$TERM` is `dumb`.
pub fn screen(
    is_terminal: bool,
    width: Option<usize>,
    no_color: Option<String>,
    term: Option<String>,
) -> Option<Screen> {
    if !is_terminal {
        return None;
    }
    Some(Screen {
        // Some terminals report a width of 0: as good as none.
        width: width
            .filter(|w| *w > 0)
            .unwrap_or(DEFAULT_WIDTH)
            .min(MAX_WIDTH),
        color: no_color.is_none_or(|v| v.is_empty()) && term.as_deref() != Some("dumb"),
    })
}

/// The lines `qot list` prints. Without a screen: one `N. text` per note,
/// the text as it is. With one: wrapped under the number, and cut to a
/// preview unless `full`.
pub fn list(notes: &[Note], screen: Option<&Screen>, full: bool) -> Vec<String> {
    let Some(screen) = screen else {
        return notes
            .iter()
            .enumerate()
            .map(|(i, note)| format!("{}. {}", i + 1, note.line()))
            .collect();
    };
    let digits = notes.len().to_string().len();
    let indent = " ".repeat(digits + 2);
    let width = screen.width.saturating_sub(digits + 2).max(MIN_TEXT_WIDTH);
    let mut out = Vec::new();
    for (i, note) in notes.iter().enumerate() {
        let number = i + 1;
        let mut lines = wrap(&note.line(), width, full);
        let hidden = if !full && lines.len() > PREVIEW_LINES + 1 {
            lines.split_off(PREVIEW_LINES)
        } else {
            Vec::new()
        };
        let markers = note.markers();
        if let Some(first) = lines.first_mut()
            && !markers.is_empty()
            && let Some(text) = first.strip_prefix(&markers)
        {
            *first = format!("{}{text}", dim(&markers, screen));
        }
        for (n, line) in lines.iter().enumerate() {
            out.push(match (n, line.is_empty()) {
                (0, _) => format!("{number:>digits$}. {line}"),
                (_, true) => String::new(),
                (_, false) => format!("{indent}{line}"),
            });
        }
        if !hidden.is_empty() {
            let words: usize = hidden.iter().map(|l| l.split_whitespace().count()).sum();
            let more = format!("… {words} more words (qot show {number})");
            out.push(format!("{indent}{}", dim(&more, screen)));
        }
    }
    out
}

/// The lines `qot show` prints for a note. Without a screen: the
/// note's text exactly, so it can be piped somewhere. With one: a line of
/// attachment markers, if it has any, then the text wrapped.
pub fn show(note: &Note, screen: Option<&Screen>) -> Vec<String> {
    let Some(screen) = screen else {
        return match note.content.is_empty() {
            true => Vec::new(),
            false => vec![note.content.clone()],
        };
    };
    let markers = note.markers();
    let mut out = Vec::new();
    if !markers.is_empty() {
        out.push(dim(&markers, screen));
    }
    out.extend(wrap(&note.content, screen.width.max(MIN_TEXT_WIDTH), true));
    out
}

/// `text` as the lines it takes at `width`: each of its own lines wrapped
/// at words (a word longer than a line is broken). Blank lines are kept
/// only if `keep_blank`; ones at the end never are.
fn wrap(text: &str, width: usize, keep_blank: bool) -> Vec<String> {
    let mut out = Vec::new();
    for line in text.trim_end().lines() {
        if line.trim().is_empty() {
            if keep_blank {
                out.push(String::new());
            }
            continue;
        }
        out.extend(textwrap::wrap(line, width).into_iter().map(String::from));
    }
    out
}

/// `text` dimmed, where the screen shows colour: what isn't the note's
/// own words.
fn dim(text: &str, screen: &Screen) -> String {
    match screen.color {
        true => format!("\x1b[2m{text}\x1b[0m"),
        false => text.to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use qot_core::{AUDIO, Attachment, AttachmentText};

    fn note(content: &str) -> Note {
        Note {
            id: "id".into(),
            content: content.into(),
            attachments: vec![],
        }
    }

    fn memo(content: &str) -> Note {
        Note {
            attachments: vec![Attachment {
                id: Attachment::new_id(),
                kind: AUDIO.into(),
                media_type: "audio/mp4".into(),
                size: 340_000,
                duration_ms: Some(42_000),
                text: AttachmentText::Done,
            }],
            ..note(content)
        }
    }

    fn plain(width: usize) -> Screen {
        Screen {
            width,
            color: false,
        }
    }

    fn words(n: usize) -> String {
        (1..=n)
            .map(|i| format!("word{i}"))
            .collect::<Vec<_>>()
            .join(" ")
    }

    #[test]
    fn piped_output_is_one_untouched_line_per_note() {
        let long = words(500);
        let notes = [note("get milk"), memo(&long), note("two\nlines")];
        assert_eq!(
            list(&notes, None, false),
            [
                "1. get milk".to_string(),
                format!("2. [audio 0:42] {long}"),
                "3. two\nlines".to_string(),
            ]
        );
    }

    #[test]
    fn a_terminal_wraps_at_words_under_the_number() {
        let notes = [note("write lindsay a love note for our anniversary")];
        assert_eq!(
            list(&notes, Some(&plain(30)), false),
            ["1. write lindsay a love note", "   for our anniversary"]
        );
    }

    #[test]
    fn numbers_line_up_when_some_have_more_digits() {
        let notes: Vec<Note> = (0..10).map(|_| note("one two three four five")).collect();
        let lines = list(&notes, Some(&plain(24)), false);
        assert_eq!(lines[0], " 1. one two three four");
        assert_eq!(lines[1], "    five");
        assert_eq!(lines[18], "10. one two three four");
        assert_eq!(lines[19], "    five");
    }

    #[test]
    fn a_long_note_is_cut_to_a_preview_that_says_how_to_see_the_rest() {
        let notes = [note("short"), memo(&words(200))];
        let lines = list(&notes, Some(&plain(40)), false);
        assert_eq!(lines[0], "1. short");
        assert_eq!(lines.len(), 1 + PREVIEW_LINES + 1);
        assert!(lines[1].starts_with("2. [audio 0:42] word1 word2"));
        let shown: usize = lines[1..=PREVIEW_LINES]
            .iter()
            .map(|l| {
                l.split_whitespace()
                    .filter(|w| w.starts_with("word"))
                    .count()
            })
            .sum();
        assert_eq!(
            lines[PREVIEW_LINES + 1],
            format!("   … {} more words (qot show 2)", 200 - shown)
        );
        assert!(lines.iter().all(|l| l.chars().count() <= 40));
    }

    #[test]
    fn the_more_line_counts_the_words_not_shown() {
        // At least two lines are hidden, so it is never "1 more word".
        let lines = list(&[note("a\nb\nc\nd\ne")], Some(&plain(40)), false);
        assert_eq!(
            lines,
            ["1. a", "   b", "   c", "   … 2 more words (qot show 1)"]
        );
    }

    #[test]
    fn a_note_one_line_over_the_preview_is_shown_whole() {
        let notes = [note("a\nb\nc\nd")];
        assert_eq!(
            list(&notes, Some(&plain(40)), false),
            ["1. a", "   b", "   c", "   d"]
        );
    }

    #[test]
    fn a_preview_keeps_the_notes_own_lines_and_drops_blank_ones() {
        let notes = [note("first\n\nsecond")];
        assert_eq!(
            list(&notes, Some(&plain(40)), false),
            ["1. first", "   second"]
        );
    }

    #[test]
    fn full_shows_everything_wrapped_with_its_blank_lines() {
        let notes = [note(&format!("first\n\n{}", words(60)))];
        let lines = list(&notes, Some(&plain(40)), true);
        assert_eq!(lines[0], "1. first");
        assert_eq!(lines[1], "");
        assert!(lines.len() > PREVIEW_LINES + 2);
        assert!(lines.last().unwrap().ends_with("word60"));
        assert!(lines[2..].iter().all(|l| l.starts_with("   word")));
    }

    #[test]
    fn a_recording_without_text_is_its_marker() {
        assert_eq!(
            list(&[memo("")], Some(&plain(40)), false),
            ["1. [audio 0:42]"]
        );
    }

    #[test]
    fn colour_dims_the_marker_and_the_more_line_only() {
        let screen = Screen {
            width: 40,
            color: true,
        };
        let lines = list(&[memo(&words(200))], Some(&screen), false);
        assert!(lines[0].starts_with("1. \x1b[2m[audio 0:42]\x1b[0m word1"));
        assert!(!lines[1].contains('\x1b'));
        let last = lines.last().unwrap();
        assert!(last.starts_with("   \x1b[2m… "), "{last}");
        assert!(last.ends_with("(qot show 1)\x1b[0m"));
        // And none without colour.
        let lines = list(&[memo(&words(200))], Some(&plain(40)), false);
        assert!(lines.iter().all(|l| !l.contains('\x1b')));
    }

    #[test]
    fn a_very_narrow_terminal_still_gets_room_for_words() {
        let lines = list(&[note("alpha beta gamma delta")], Some(&plain(5)), false);
        assert_eq!(lines, ["1. alpha beta gamma", "   delta"]);
    }

    #[test]
    fn the_screen_is_none_when_piped() {
        assert_eq!(screen(false, Some(80), None, None), None);
    }

    #[test]
    fn the_screen_takes_the_terminals_width_up_to_a_readable_limit() {
        let width = |w| screen(true, w, None, None).unwrap().width;
        assert_eq!(width(Some(72)), 72);
        assert_eq!(width(Some(250)), MAX_WIDTH);
        assert_eq!(width(None), DEFAULT_WIDTH);
        assert_eq!(width(Some(0)), DEFAULT_WIDTH);
    }

    #[test]
    fn colour_is_off_for_no_color_and_dumb_terminals() {
        let color = |no_color: Option<&str>, term: Option<&str>| {
            screen(
                true,
                Some(80),
                no_color.map(String::from),
                term.map(String::from),
            )
            .unwrap()
            .color
        };
        assert!(color(None, Some("xterm-256color")));
        assert!(color(None, None));
        assert!(color(Some(""), None));
        assert!(!color(Some("1"), None));
        assert!(!color(None, Some("dumb")));
    }

    #[test]
    fn show_piped_is_the_text_exactly() {
        let text = format!("first\n\n{}", words(100));
        assert_eq!(show(&memo(&text), None), [text]);
        assert_eq!(show(&memo(""), None), Vec::<String>::new());
    }

    #[test]
    fn show_on_a_terminal_is_the_markers_then_all_the_text_wrapped() {
        let lines = show(&memo(&format!("first\n\n{}", words(60))), Some(&plain(40)));
        assert_eq!(lines[0], "[audio 0:42]");
        assert_eq!(lines[1], "first");
        assert_eq!(lines[2], "");
        assert!(lines[3].starts_with("word1 word2"));
        assert!(lines.last().unwrap().ends_with("word60"));
        assert!(lines.iter().all(|l| l.chars().count() <= 40));
        assert_eq!(show(&note("get milk"), Some(&plain(40))), ["get milk"]);
    }
}
