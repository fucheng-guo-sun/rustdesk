//! Sends a file to a RustDesk host with the code of the real client (client::io_loop), only without
//! its user interface. Usage: e2e_upload <address> <local file> <remote file> <timer> <result>
//! <timer> is "1ms" for the timer resolution that Flutter's engine asks Windows for, or "default".
use flutter_rust_bridge::{rust2dart::Rust2Dart, StreamSink};
use librustdesk::{flutter, flutter_ffi};
use std::{
    path::Path,
    thread::sleep,
    time::{Duration, Instant},
};

#[cfg(windows)]
#[link(name = "winmm")]
extern "system" {
    fn timeBeginPeriod(period: u32) -> u32;
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [address, local, remote, timer, result] = &args[..] else {
        panic!("five arguments expected");
    };
    let password = std::env::var("E2E_PASSWORD").expect("E2E_PASSWORD is not set");
    #[cfg(windows)]
    if timer == "1ms" {
        assert_eq!(unsafe { timeBeginPeriod(1) }, 0);
    }
    let _ = timer;
    flutter_ffi::main_init(String::new(), String::new());
    let id = flutter_ffi::SessionID::new_v4();
    let error = flutter_ffi::session_add_sync(
        id,
        address.clone(),
        true,
        false,
        false,
        false,
        false,
        String::new(),
        false,
        password,
        false,
        None,
        String::new(),
    );
    assert!(error.0.is_empty(), "{}", error.0);
    // Nobody listens to the events.
    flutter::session_start_(&id, address, StreamSink::new(Rust2Dart::new(0))).expect("no session");
    sleep(Duration::from_secs(5));
    let start = Instant::now();
    flutter_ffi::session_send_files(id, 1, local.clone(), remote.clone(), 0, true, false, false);
    if let Ok(after) = std::env::var("E2E_CANCEL_AFTER_MS") {
        sleep(Duration::from_millis(after.parse().expect("not a number")));
        let partial = format!("{remote}.download");
        let size = || std::fs::metadata(&partial).map_or(0, |file| file.len());
        let (cancelled, sent) = (Instant::now(), size());
        flutter_ffi::session_cancel_job(id, 1);
        let (mut last, mut changed) = (sent, cancelled);
        while changed.elapsed() < Duration::from_secs(2) {
            if size() > last {
                (last, changed) = (size(), Instant::now());
            }
            sleep(Duration::from_millis(5));
        }
        let text = format!(
            "{:.3} {} {}",
            (changed - cancelled).as_secs_f64(),
            last.saturating_sub(sent),
            Path::new(remote).exists()
        );
        std::fs::write(result, text).expect("no result");
        std::process::exit(0);
    }
    // The host gives the file its name when it is complete.
    while !Path::new(remote).exists() {
        if start.elapsed() > Duration::from_secs(300) {
            eprintln!("the file did not arrive within 300 s");
            std::process::exit(1);
        }
        sleep(Duration::from_millis(5));
    }
    std::fs::write(result, format!("{:.3}", start.elapsed().as_secs_f64())).expect("no result");
    std::process::exit(0);
}
