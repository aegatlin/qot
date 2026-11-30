mod api;
mod credentials;
mod edit;
mod list;
mod play;
mod record;
mod service;
mod storage;
mod web;

use api::{Api, Poll};
use clap::{CommandFactory, Parser, Subcommand};
use credentials::Credentials;
use service::{Counts, NoteService};
use std::process::exit;
use std::time::{Duration, Instant};

/// Where `qot login` signs in unless told otherwise.
const SERVER_ENV: &str = "QOT_SERVER";
const DEFAULT_SERVER: &str = "https://api.quantumofthought.com";
/// How long a background sync after a command may take before giving up.
const QUICK_SYNC: Duration = Duration::from_secs(3);
/// How long a request may take when a recording may be going up with it.
const UPLOAD_SYNC: Duration = Duration::from_secs(120);

#[derive(Parser)]
#[command(name = "qot")]
#[command(about = "Quantum of Thought - A note capture CLI")]
#[command(after_help = "EXAMPLES:\n  \
    qot get milk          # Create a new note (implicit)\n  \
    qot add buy eggs      # Create a new note (explicit)\n  \
    qot list              # Show all notes\n  \
    qot show 2            # Show all of note #2\n  \
    qot edit 2            # Edit note #2 in $VISUAL / $EDITOR\n  \
    qot record            # Record a voice memo (Enter stops)\n  \
    qot play 2            # Play note #2's recording\n  \
    qot web               # Open your notes in the web app\n  \
    qot delete 2          # Delete note #2\n  \
    qot login me@x.com    # Sign in to sync between devices\n  \
    qot sync              # Sync now\n  \
    qot status            # Account, server and what's waiting to sync\n  \
    qot export > n.json   # All notes as JSON\n  \
    qot export --dir out  # Notes and their recordings, as files")]
#[command(version)]
struct Cli {
    #[command(subcommand)]
    command: Option<Commands>,

    /// Note content (when not using a subcommand)
    #[arg(trailing_var_arg = true, allow_hyphen_values = true, hide = true)]
    content: Vec<String>,
}

#[derive(Subcommand)]
enum Commands {
    /// Create a new note
    #[command(visible_alias = "a")]
    Add {
        /// The content of the note
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        content: Vec<String>,
    },
    /// List all notes with their indices (long ones cut short on a terminal)
    #[command(visible_alias = "l")]
    List {
        /// Show every note whole instead of a few lines of a long one
        #[arg(long)]
        full: bool,
    },
    /// Show all of one note (piped: its text exactly)
    Show {
        /// The index number shown in 'qot list' (e.g., 1, 2, 3)
        index: usize,
    },
    /// Edit a note in $VISUAL or $EDITOR (default vi)
    #[command(visible_alias = "e")]
    Edit {
        /// The index number shown in 'qot list' (e.g., 1, 2, 3)
        index: usize,
    },
    /// Record a voice memo as a new note (with $QOT_RECORDER, else ffmpeg)
    #[command(visible_alias = "r")]
    Record {
        /// Send the recording to the server for its text (paid plan; also
        /// $QOT_TRANSCRIBE=1). Off unless asked.
        #[arg(long, short = 't')]
        transcribe: bool,
        /// Text for the note, if any (e.g., qot record call the plumber)
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        content: Vec<String>,
    },
    /// Play a note's recording (with $QOT_PLAYER, else afplay, ffplay or mpv)
    #[command(visible_alias = "p")]
    Play {
        /// The index number shown in 'qot list' (e.g., 1, 2, 3)
        index: usize,
    },
    /// Delete a note by its index number
    #[command(visible_alias = "d")]
    Delete {
        /// The index number shown in 'qot list' (e.g., 1, 2, 3)
        index: usize,
    },
    /// Sign in so notes sync between your devices
    Login {
        email: String,
        /// Server to sign in to (default: $QOT_SERVER, else https://api.quantumofthought.com)
        #[arg(long)]
        server: Option<String>,
    },
    /// Sign out on this device (notes stay)
    Logout,
    /// Push local changes and pull everyone else's
    #[command(visible_alias = "s")]
    Sync,
    /// Print every note as JSON (id, created_at, content)
    Export {
        /// Write notes.json and each note's attachments (recordings) to this
        /// directory instead of printing
        #[arg(long)]
        dir: Option<std::path::PathBuf>,
    },
    /// Open your notes in the web app
    #[command(visible_alias = "w")]
    Web,
    /// Show the account, server and notes on this device (no network)
    Status,
    /// Delete your account and synced notes on the server (notes on this device stay)
    DeleteAccount,
}

fn main() {
    let cli = Cli::parse();

    let mut notes =
        NoteService::new().unwrap_or_else(|e| fail(&format!("Failed to initialize: {e}")));

    match cli.command {
        Some(Commands::Add { content }) => add(&mut notes, &content),
        Some(Commands::List { full }) => {
            quick_sync(&mut notes);
            list_notes(&mut notes, full);
        }
        Some(Commands::Show { index }) => show_note(&notes, index),
        Some(Commands::Edit { index }) => edit_note(&mut notes, index),
        Some(Commands::Record {
            transcribe,
            content,
        }) => {
            let transcribe =
                record::wants_text(transcribe, std::env::var(record::TRANSCRIBE_ENV).ok());
            record_memo(&mut notes, &content, transcribe)
        }
        Some(Commands::Play { index }) => play_note(&mut notes, index),
        Some(Commands::Delete { index }) => {
            delete_note(&mut notes, index);
            quick_sync(&mut notes);
        }
        Some(Commands::Login { email, server }) => login(&mut notes, &email, server),
        Some(Commands::Logout) => logout(&notes),
        Some(Commands::Sync) => sync_now(&mut notes),
        Some(Commands::Export { dir: None }) => {
            quick_sync(&mut notes);
            match notes.export() {
                Ok(json) => println!("{json}"),
                Err(e) => fail(&format!("Error exporting notes: {e}")),
            }
        }
        Some(Commands::Export { dir: Some(dir) }) => {
            quick_sync(&mut notes);
            export_to(&mut notes, &dir);
        }
        Some(Commands::DeleteAccount) => delete_account(&notes),
        Some(Commands::Status) => status(&notes),
        Some(Commands::Web) => open_web(&notes),
        None if cli.content.is_empty() => {
            Cli::command().print_help().unwrap();
        }
        None => add(&mut notes, &cli.content),
    }
}

fn fail(message: &str) -> ! {
    eprintln!("{message}");
    exit(1)
}

fn add(notes: &mut NoteService, words: &[String]) {
    if words.is_empty() {
        fail("Error: note content cannot be empty");
    }
    match notes.create(&words.join(" ")) {
        Ok(note) => println!("Created note: {}", note.content),
        Err(e) => fail(&format!("Error creating note: {e}")),
    }
    quick_sync(notes);
}

/// The terminal the output goes to, if it is one: what decides whether
/// notes are wrapped, cut to a preview and dimmed (`list.rs`).
fn screen() -> Option<list::Screen> {
    use std::io::IsTerminal;
    list::screen(
        std::io::stdout().is_terminal(),
        terminal_size::terminal_size().map(|(width, _)| usize::from(width.0)),
        std::env::var("NO_COLOR").ok(),
        std::env::var("TERM").ok(),
    )
}

fn list_notes(notes: &mut NoteService, full: bool) {
    match notes.list() {
        Ok(list) if list.is_empty() => println!("No notes yet. Create one with: qot get milk"),
        Ok(list) => {
            for line in list::list(&list, screen().as_ref(), full) {
                println!("{line}");
            }
        }
        Err(e) => fail(&format!("Error listing notes: {e}")),
    }
}

/// `qot show`: all of one note, which `qot list` may have cut short.
fn show_note(notes: &NoteService, index: usize) {
    let note = notes
        .show(index)
        .unwrap_or_else(|e| fail(&format!("Error showing note: {e}")));
    for line in list::show(&note, screen().as_ref()) {
        println!("{line}");
    }
}

/// Opens the note in the person's editor and saves what they wrote. The
/// note on disk is only touched once the editor has exited cleanly.
fn edit_note(notes: &mut NoteService, index: usize) {
    let base = notes
        .live_note(index)
        .unwrap_or_else(|e| fail(&format!("Error editing note: {e}")));
    let original = base.content();
    let command = edit::editor_command(std::env::var("VISUAL").ok(), std::env::var("EDITOR").ok());
    let file = std::env::temp_dir().join(format!("qot-{}-{}.txt", base.id(), std::process::id()));
    let written = edit::open_in_editor(&command, &file, &edit::file_text(&original))
        .unwrap_or_else(|e| fail(&e));
    match edit::outcome(&original, &written) {
        edit::Outcome::Unchanged => println!("No changes."),
        // A note that still has a recording isn't empty without its text.
        edit::Outcome::Empty if !base.attachments().is_empty() => save_edit(notes, &base, ""),
        edit::Outcome::Empty => fail(&format!(
            "The note is empty, so it wasn't saved. To delete it, run: qot delete {index}"
        )),
        edit::Outcome::Changed(text) => save_edit(notes, &base, &text),
    }
}

fn save_edit(notes: &mut NoteService, base: &qot_core::Note, text: &str) {
    match notes.save_edit(base, text) {
        Ok(note) => println!("Edited: {}", note.line()),
        Err(e) => fail(&format!("Error saving note: {e}")),
    }
    quick_sync(notes);
}

/// `qot record`: the machine's recorder writes a file until Enter or
/// Ctrl-C, which becomes a new note with that recording; then a sync that
/// may take as long as the upload does.
fn record_memo(notes: &mut NoteService, words: &[String], transcribe: bool) {
    let os = std::env::consts::OS;
    let command = record::recorder_command(
        std::env::var(record::RECORDER_ENV).ok(),
        os,
        play::installed,
    )
    .unwrap_or_else(|| fail(&record::no_recorder(os)));
    let id = qot_core::Attachment::new_id();
    let file = notes
        .new_recording_path(&id, record::EXTENSION)
        .unwrap_or_else(|e| fail(&e));
    println!("Recording… press Enter to stop.");
    let length = record::record(&command, &file).unwrap_or_else(|e| {
        let _ = std::fs::remove_file(&file);
        fail(&e)
    });
    // Text is expected only when there is a server to ask for it.
    let ask = transcribe && signed_in(notes).is_some();
    let status = if ask {
        qot_core::AttachmentText::Pending
    } else {
        qot_core::AttachmentText::None
    };
    let note = notes
        .add_memo(
            &words.join(" "),
            &id,
            &file,
            record::MEDIA_TYPE,
            length,
            status,
        )
        .unwrap_or_else(|e| fail(&e));
    println!("Recorded: {}", note.line());
    sync_within(notes, UPLOAD_SYNC);
    if ask {
        transcribe_memo(notes, &note);
    } else if transcribe {
        eprintln!("(no text: sign in to have recordings transcribed: qot login <email>)");
    }
}

/// Sends the memo just recorded to the server for its text, and syncs the
/// text. Without text the memo is as good as it was.
fn transcribe_memo(notes: &mut NoteService, note: &service::Note) {
    let Some(mut creds) = signed_in(notes) else {
        return;
    };
    let api = Api::new(&creds.server, UPLOAD_SYNC);
    match notes.transcribe(&note.id, &note.attachments[0], &api, &mut creds) {
        Ok(text) if text.is_empty() => println!("No speech was heard."),
        Ok(text) => println!("Text: {text}"),
        Err(e) => eprintln!("(no text: {e})"),
    }
    quick_sync(notes);
}

/// `qot play`: plays the note's recordings one after another, waiting
/// until they finish. One made on this device is played from its file;
/// others are fetched from the server, which needs a sign-in.
fn play_note(notes: &mut NoteService, index: usize) {
    let (note, recordings) = notes
        .recordings(index)
        .unwrap_or_else(|e| fail(&format!("Error playing note: {e}")));
    if recordings.is_empty() {
        fail(&format!("Note {index} has no recording to play."));
    }
    let command = play::player_command(std::env::var(play::PLAYER_ENV).ok(), play::installed)
        .unwrap_or_else(|| fail(&play::no_player()));
    let mut server: Option<(Api, Credentials)> = None;
    println!("Playing: {}", note.line());
    for recording in &recordings {
        let bytes = notes.local_recording(recording).unwrap_or_else(|| {
            if server.is_none() {
                let creds = signed_in(notes).unwrap_or_else(|| {
                    fail("Recordings are fetched from the server. Sign in first: qot login <email>")
                });
                server = Some((Api::new(&creds.server, Duration::from_secs(120)), creds));
            }
            let (api, creds) = server.as_mut().expect("just set");
            notes
                .recording_bytes(recording, api, creds)
                .unwrap_or_else(|e| fail(&e))
        });
        let file = std::env::temp_dir().join(format!(
            "qot-{}-{}.{}",
            recording.id,
            std::process::id(),
            service::extension(&recording.media_type)
        ));
        play::play_file(&command, &file, &bytes).unwrap_or_else(|e| fail(&e));
    }
}

/// `qot export --dir`: the notes as `notes.json` and their attachments as
/// files beside it.
fn export_to(notes: &mut NoteService, dir: &std::path::Path) {
    let mut creds = signed_in(notes);
    let api = creds
        .as_ref()
        .map(|c| Api::new(&c.server, Duration::from_secs(120)));
    let report = notes
        .export_to(dir, api.as_ref().zip(creds.as_mut()))
        .unwrap_or_else(|e| fail(&format!("Export incomplete: {e}")));
    println!(
        "Exported {} and {} to {}",
        count(report.notes, "note"),
        count(report.attachments, "attachment"),
        dir.display()
    );
    if !report.missing.is_empty() {
        for id in &report.missing {
            eprintln!("Attachment {id} isn't on the server (yet), so it wasn't exported.");
        }
        fail("Export incomplete: sync the device that made them, then export again.");
    }
}

fn count(n: usize, what: &str) -> String {
    if n == 1 {
        format!("1 {what}")
    } else {
        format!("{n} {what}s")
    }
}

fn delete_note(notes: &mut NoteService, index: usize) {
    match notes.delete_by_index(index) {
        Ok(content) => println!("Deleted: {content}"),
        Err(e) => fail(&format!("Error deleting note: {e}")),
    }
}

fn signed_in(notes: &NoteService) -> Option<Credentials> {
    credentials::load(notes.dir()).unwrap_or_else(|e| fail(&e))
}

/// A best-effort sync around everyday commands. Offline is normal: the
/// note is saved locally either way and goes up on the next sync.
fn quick_sync(notes: &mut NoteService) {
    sync_within(notes, QUICK_SYNC);
}

fn sync_within(notes: &mut NoteService, timeout: Duration) {
    if let Some(mut creds) = signed_in(notes) {
        let api = Api::new(&creds.server, timeout);
        if let Err(e) = notes.sync(&api, &mut creds) {
            eprintln!("(not synced: {e})");
        }
    }
}

fn sync_now(notes: &mut NoteService) {
    let mut creds =
        signed_in(notes).unwrap_or_else(|| fail("Not signed in. Run: qot login <email>"));
    let api = Api::new(&creds.server, UPLOAD_SYNC);
    match notes.sync(&api, &mut creds) {
        Ok(r) if r.uploaded > 0 => println!(
            "Synced: {} sent, {} received, {} uploaded",
            r.pushed,
            r.pulled,
            count(r.uploaded, "recording")
        ),
        Ok(r) => println!("Synced: {} sent, {} received", r.pushed, r.pulled),
        Err(e) => fail(&format!("Sync failed: {e}")),
    }
}

/// The server to sign in to: `--server`, else `$QOT_SERVER` (if not empty),
/// else production.
fn resolve_server(flag: Option<String>, env: Option<String>) -> String {
    flag.or_else(|| env.filter(|s| !s.is_empty()))
        .unwrap_or_else(|| DEFAULT_SERVER.to_string())
}

fn login(notes: &mut NoteService, email: &str, server: Option<String>) {
    let server = resolve_server(server, std::env::var(SERVER_ENV).ok());
    let api = Api::new(&server, Duration::from_secs(30));

    let start = api
        .start_device_login(email)
        .unwrap_or_else(|e| fail(&format!("Couldn't start sign-in: {e}")));

    println!("We emailed a sign-in link to {email}.");
    println!("Open it and enter this code:\n\n    {}\n", start.user_code);
    println!("Waiting for you to confirm…");

    let deadline = Instant::now() + Duration::from_secs(start.expires_in);
    let tokens = loop {
        match api.poll_device_login(&start.device_code) {
            Ok(Poll::Done(tokens)) => break tokens,
            Ok(Poll::Pending) if Instant::now() < deadline => {
                std::thread::sleep(Duration::from_secs(start.interval))
            }
            Ok(Poll::Pending) => fail("The sign-in link expired. Run qot login again."),
            Ok(Poll::Failed(reason)) => fail(&format!("Sign-in failed: {reason}")),
            // A dropped connection while waiting is worth another try.
            Err(_) if Instant::now() < deadline => {
                std::thread::sleep(Duration::from_secs(start.interval.max(1)))
            }
            Err(e) => fail(&format!("Sign-in failed: {e}")),
        }
    };

    let mut creds = Credentials {
        server,
        email: email.to_string(),
        app_url: start.app_url.clone(),
        tokens,
    };
    // A different account must not inherit this device's sync position.
    notes.forget_sync_state().unwrap_or_else(|e| fail(&e));
    credentials::save(notes.dir(), &creds).unwrap_or_else(|e| fail(&e));
    println!("Signed in as {email}.");
    if let Some(url) = &start.app_url {
        println!(
            "Your notes are on the web too: {url} (the browser you confirmed in is signed in)."
        );
    }

    match notes.sync(&api, &mut creds) {
        Ok(r) => println!("Synced: {} sent, {} received", r.pushed, r.pulled),
        Err(e) => eprintln!("(not synced yet: {e})"),
    }
}

fn delete_account(notes: &NoteService) {
    let mut creds =
        signed_in(notes).unwrap_or_else(|| fail("Not signed in. Run: qot login <email>"));
    println!(
        "This deletes the account {} on {} and every note synced there.",
        creds.email, creds.server
    );
    println!("Notes on this device stay. Type the email to confirm:");
    let mut typed = String::new();
    std::io::stdin()
        .read_line(&mut typed)
        .unwrap_or_else(|e| fail(&format!("Not deleted: {e}")));
    let typed = typed.trim();
    if !typed.eq_ignore_ascii_case(creds.email.trim()) {
        fail("Not deleted: that isn't the email you're signed in with.");
    }

    let api = Api::new(&creds.server, Duration::from_secs(30));
    notes
        .delete_account(&api, &mut creds, typed)
        .unwrap_or_else(|e| fail(&format!("Not deleted: {e}")));
    credentials::remove(notes.dir()).unwrap_or_else(|e| fail(&e));
    println!("Account deleted. Your notes stay on this device (qot export saves them).");
}

fn status(notes: &NoteService) {
    let creds = signed_in(notes);
    let counts = notes
        .counts()
        .unwrap_or_else(|e| fail(&format!("Error reading notes: {e}")));
    print!(
        "{}",
        render_status(
            creds.as_ref(),
            counts,
            &notes.dir().display().to_string(),
            env!("CARGO_PKG_VERSION"),
        )
    );
}

/// `qot web`: opens the web app that goes with the server this device
/// syncs with (signed out: the one it would sign in to).
fn open_web(notes: &NoteService) {
    let creds = signed_in(notes);
    let server = match &creds {
        Some(c) => c.server.clone(),
        None => resolve_server(None, std::env::var(SERVER_ENV).ok()),
    };
    let saved = creds.as_ref().and_then(|c| c.app_url.as_deref());
    let url = web::app_url(server_label(&server), saved).unwrap_or_else(|| {
        fail(&format!(
            "This sign-in doesn't know the web app for {server}.              Sign in again to learn it: qot login <email> --server {server}"
        ))
    });
    println!("Opening {url}");
    let command = web::opener(std::env::var("BROWSER").ok(), std::env::consts::OS);
    web::open(&command, &url).unwrap_or_else(|e| fail(&e));
}

/// A name for the server, so production and staging can't be mistaken for
/// each other at a glance.
fn server_label(url: &str) -> &'static str {
    let host = url
        .split("://")
        .nth(1)
        .unwrap_or(url)
        .split(['/', ':'])
        .next()
        .unwrap_or("");
    match host {
        "api.quantumofthought.com" => "production",
        "staging-api.quantumofthought.com" => "staging",
        "localhost" | "127.0.0.1" | "[::1]" => "local",
        _ => "custom",
    }
}

/// The `qot status` page. Never includes tokens.
fn render_status(creds: Option<&Credentials>, counts: Counts, dir: &str, version: &str) -> String {
    let mut out = String::new();
    match creds {
        Some(c) => {
            out += &format!("Account   {}\n", c.email);
            out += &format!("Server    {} ({})\n", c.server, server_label(&c.server));
        }
        None => out += "Account   not signed in (sign in with: qot login <email>)\n",
    }
    let waiting = match counts.unsynced {
        0 => "all synced".to_string(),
        n => format!("{n} not synced yet"),
    };
    out += &format!("Notes     {}, {waiting}\n", counts.live);
    out += &format!("Data      {dir}\n");
    out += &format!("Version   qot {version}\n");
    out
}

fn logout(notes: &NoteService) {
    if let Some(creds) = signed_in(notes) {
        // Revoke on the server if it's reachable; signing out locally is what matters.
        let _ = Api::new(&creds.server, QUICK_SYNC).logout(&creds.tokens.refresh_token);
    }
    credentials::remove(notes.dir()).unwrap_or_else(|e| fail(&e));
    notes.forget_sync_state().unwrap_or_else(|e| fail(&e));
    println!("Signed out. Your notes stay on this device.");
}

#[cfg(test)]
mod tests {
    use super::*;

    fn creds(server: &str) -> Credentials {
        Credentials {
            server: server.into(),
            email: "me@example.com".into(),
            app_url: None,
            tokens: api::Tokens {
                access_token: "secret-access".into(),
                refresh_token: "secret-refresh".into(),
            },
        }
    }

    #[test]
    fn labels_known_servers() {
        assert_eq!(
            server_label("https://api.quantumofthought.com"),
            "production"
        );
        assert_eq!(
            server_label("https://api.quantumofthought.com/"),
            "production"
        );
        assert_eq!(
            server_label("https://staging-api.quantumofthought.com"),
            "staging"
        );
        assert_eq!(server_label("http://localhost:4000"), "local");
        assert_eq!(server_label("http://127.0.0.1:4000"), "local");
        assert_eq!(server_label("https://qot.example.com"), "custom");
        // A lookalike host is not production.
        assert_eq!(
            server_label("https://api.quantumofthought.com.evil.example"),
            "custom"
        );
    }

    #[test]
    fn status_signed_in() {
        let counts = Counts {
            live: 3,
            unsynced: 1,
        };
        let page = render_status(
            Some(&creds("https://api.quantumofthought.com")),
            counts,
            "/data",
            "0.1.1",
        );
        assert_eq!(
            page,
            "Account   me@example.com\n\
             Server    https://api.quantumofthought.com (production)\n\
             Notes     3, 1 not synced yet\n\
             Data      /data\n\
             Version   qot 0.1.1\n"
        );
        assert!(!page.contains("secret"));
    }

    #[test]
    fn status_signed_out() {
        let counts = Counts {
            live: 0,
            unsynced: 0,
        };
        let page = render_status(None, counts, "/data", "0.1.1");
        assert!(page.starts_with("Account   not signed in (sign in with: qot login <email>)\n"));
        assert!(!page.contains("Server"));
        assert!(page.contains("Notes     0, all synced\n"));
    }

    #[test]
    fn defaults_to_production() {
        assert_eq!(
            resolve_server(None, None),
            "https://api.quantumofthought.com"
        );
    }

    #[test]
    fn env_overrides_default() {
        let env = Some("https://staging-api.quantumofthought.com".to_string());
        assert_eq!(
            resolve_server(None, env),
            "https://staging-api.quantumofthought.com"
        );
    }

    #[test]
    fn empty_env_is_ignored() {
        assert_eq!(resolve_server(None, Some(String::new())), DEFAULT_SERVER);
    }

    #[test]
    fn flag_overrides_env() {
        let flag = Some("http://localhost:4000".to_string());
        let env = Some("https://staging-api.quantumofthought.com".to_string());
        assert_eq!(resolve_server(flag, env), "http://localhost:4000");
    }
}
