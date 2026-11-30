//! `qot list` and `qot show` as a script sees them: piped, so nothing is
//! wrapped, cut or coloured. The terminal layout is pinned by the unit
//! tests in `src/list.rs`.

use assert_cmd::Command;
use predicates::prelude::*;
use tempfile::TempDir;

struct Qot {
    dir: TempDir,
}

impl Qot {
    fn new() -> Self {
        Qot {
            dir: TempDir::new().unwrap(),
        }
    }

    fn cmd(&self) -> Command {
        let mut cmd = Command::cargo_bin("qot").unwrap();
        cmd.env("QOT_DATA_DIR", self.dir.path());
        cmd
    }

    fn add(&self, text: &str) {
        self.cmd().args(["add", text]).assert().success();
    }
}

fn long_text() -> String {
    (1..=400)
        .map(|i| format!("word{i}"))
        .collect::<Vec<_>>()
        .join(" ")
}

#[test]
fn a_piped_list_has_every_word_of_a_long_note_on_one_line() {
    let qot = Qot::new();
    let long = long_text();
    qot.add("get milk");
    qot.add(&long);
    qot.cmd()
        .arg("list")
        .assert()
        .success()
        .stdout(format!("1. get milk\n2. {long}\n"));
}

#[test]
fn list_full_is_accepted_and_changes_nothing_when_piped() {
    let qot = Qot::new();
    let long = long_text();
    qot.add(&long);
    qot.cmd()
        .args(["list", "--full"])
        .assert()
        .success()
        .stdout(format!("1. {long}\n"));
}

#[test]
fn show_prints_the_whole_note_and_nothing_else() {
    let qot = Qot::new();
    let long = long_text();
    qot.add("get milk");
    qot.add(&long);
    qot.cmd()
        .args(["show", "2"])
        .assert()
        .success()
        .stdout(format!("{long}\n"));
    qot.cmd()
        .args(["show", "1"])
        .assert()
        .success()
        .stdout("get milk\n");
}

#[test]
fn show_refuses_a_number_that_is_not_in_the_list() {
    let qot = Qot::new();
    qot.add("get milk");
    qot.cmd()
        .args(["show", "2"])
        .assert()
        .failure()
        .stderr(predicate::str::contains("out of range (1-1)"));
}

#[test]
fn help_names_show() {
    Qot::new()
        .cmd()
        .assert()
        .success()
        .stdout(predicate::str::contains("qot show 2"));
}
