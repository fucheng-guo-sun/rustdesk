//! timerbench relay <listen> <target> <bytes/s> <delay ms>   a slow link between two sockets
//! timerbench send <timer> <bytes/s> <block KiB> <seconds> <1ms|default>
//!     the client's upload loop over a slow link of its own; prints MB/s
//! The timers are src/common.rs of master and of the PR, word for word, and one variant.
use std::{
    future::poll_fn,
    io::{Read, Write},
    net::{SocketAddr, TcpListener, TcpStream},
    sync::{
        atomic::{AtomicU64, Ordering},
        mpsc, Arc,
    },
    task::Poll,
    time::{Duration as D, Instant as I},
};
use tokio::time::{Duration, Instant, Interval};

const MAX_CATCH_UP: Duration = Duration::from_millis(50);

#[derive(Clone, Copy, PartialEq)]
enum Late {
    Reset,
    ResetImmediately,
}

struct ThrottledInterval {
    interval: Interval,
    next_tick: Instant,
    min_interval: Duration,
    late: Late,
    ticks_after_wait: u64,
}

impl ThrottledInterval {
    fn new(i: Interval) -> Self {
        let period = i.period();
        Self {
            interval: i,
            next_tick: Instant::now(),
            min_interval: Duration::from_secs_f64(period.as_secs_f64() * 0.9),
            late: Late::Reset,
            ticks_after_wait: 0,
        }
    }
    async fn tick(&mut self) -> Instant {
        poll_fn(|cx| self.poll_tick(cx)).await
    }
    fn poll_tick(&mut self, cx: &mut std::task::Context<'_>) -> Poll<Instant> {
        match self.interval.poll_tick(cx) {
            Poll::Ready(instant) => {
                let now = Instant::now();
                if self.next_tick <= now {
                    self.next_tick = now + self.min_interval;
                    if self.min_interval.is_zero() && now - instant > MAX_CATCH_UP {
                        match self.late {
                            Late::Reset => self.interval.reset(),
                            Late::ResetImmediately => self.interval.reset_immediately(),
                        }
                        self.ticks_after_wait += 1;
                    }
                    Poll::Ready(instant)
                } else {
                    cx.waker().wake_by_ref();
                    Poll::Pending
                }
            }
            Poll::Pending => Poll::Pending,
        }
    }
}

fn timer(name: &str) -> ThrottledInterval {
    let base = ThrottledInterval::new(tokio::time::interval(Duration::from_millis(1)));
    match name {
        "master" => base,
        "pr" => ThrottledInterval { min_interval: Duration::ZERO, ..base },
        "alt" => ThrottledInterval { min_interval: Duration::ZERO, late: Late::ResetImmediately, ..base },
        _ => panic!("unknown timer {name}"),
    }
}

#[cfg(windows)]
#[link(name = "winmm")]
extern "system" {
    fn timeBeginPeriod(period: u32) -> u32;
}

fn exact_timer() {
    #[cfg(windows)]
    assert_eq!(unsafe { timeBeginPeriod(1) }, 0);
}

fn wait_until(at: I) {
    loop {
        let now = I::now();
        if now >= at {
            return;
        }
        if at - now > D::from_millis(3) {
            std::thread::sleep(at - now - D::from_millis(2));
        } else {
            std::hint::spin_loop();
        }
    }
}

fn listener(addr: &str) -> TcpListener {
    let addr: SocketAddr = addr.parse().unwrap();
    let s = socket2::Socket::new(socket2::Domain::for_address(addr), socket2::Type::STREAM, None).unwrap();
    // Small, so that the queue is on the sender's side, as in front of a slow uplink.
    s.set_recv_buffer_size(64 * 1024).unwrap();
    s.bind(&addr.into()).unwrap();
    s.listen(8).unwrap();
    s.into()
}

/// Copies at most `rate` bytes a second and hands them over `delay` later.
fn pump(mut from: TcpStream, to: Option<TcpStream>, rate: u64, delay: D, count: Arc<AtomicU64>) {
    let (tx, rx) = mpsc::channel::<(I, Vec<u8>)>();
    let out = std::thread::spawn(move || {
        let mut to = to;
        for (at, data) in rx {
            wait_until(at);
            if let Some(to) = to.as_mut() {
                if to.write_all(&data).is_err() {
                    return;
                }
            }
        }
        if let Some(to) = to {
            to.shutdown(std::net::Shutdown::Write).ok();
        }
    });
    let mut buf = vec![0u8; 16 * 1024];
    let mut free = I::now();
    loop {
        let n = match from.read(&mut buf) {
            Ok(n) if n > 0 => n,
            _ => break,
        };
        count.fetch_add(n as u64, Ordering::Relaxed);
        // The link is busy with this for n / rate. Time that passed idle is lost.
        free = free.max(I::now()) + D::from_secs_f64(n as f64 / rate as f64);
        if tx.send((free + delay, buf[..n].to_vec())).is_err() {
            break;
        }
        wait_until(free);
    }
    drop(tx);
    out.join().ok();
}

fn relay(listen: &str, target: &str, rate: u64, delay: D) {
    exact_timer();
    let l = listener(listen);
    for s in l.incoming() {
        let s = s.unwrap();
        s.set_nodelay(true).ok();
        let target = target.to_owned();
        std::thread::spawn(move || {
            let t = TcpStream::connect(&target).unwrap();
            t.set_nodelay(true).ok();
            let (s2, t2) = (s.try_clone().unwrap(), t.try_clone().unwrap());
            let back = std::thread::spawn(move || pump(t2, Some(s2), 1 << 32, delay, Default::default()));
            pump(s, Some(t), rate, delay, Default::default());
            back.join().ok();
        });
    }
}

fn send(name: &str, rate: u64, block_kib: usize, seconds: f64, res: &str) {
    if res == "1ms" {
        exact_timer();
    }
    // The link runs in a process of its own: the timer resolution belongs to the process.
    let port = 20000 + (std::process::id() % 20000) as u16;
    let addr = format!("127.0.0.1:{port}");
    let out = std::env::temp_dir().join(format!("timerbench-{port}"));
    let mut link = std::process::Command::new(std::env::current_exe().unwrap())
        .args(["sink", &addr, &rate.to_string(), &seconds.to_string(), out.to_str().unwrap()])
        .spawn()
        .unwrap();
    let rt = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
    let (late, sent) = rt.block_on(async {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let mut tries = 0;
        let mut stream = loop {
            match tokio::net::TcpStream::connect(&addr).await {
                Ok(s) => break s,
                Err(e) if tries > 200 => panic!("{e}"),
                Err(_) => {
                    tries += 1;
                    tokio::time::sleep(Duration::from_millis(25)).await;
                }
            }
        };
        stream.set_nodelay(true).unwrap();
        let block = vec![7u8; block_kib * 1024];
        let mut timer = timer(name);
        let mut sent = 0u64;
        let mut b = [0u8; 16];
        let (mut r, mut w) = stream.split();
        loop {
            tokio::select! {
                _ = r.read(&mut b) => break,
                _ = timer.tick() => {
                    if w.write_all(&block).await.is_err() { break; }
                    sent += block.len() as u64;
                }
            }
        }
        (timer.ticks_after_wait, sent)
    });
    link.wait().unwrap();
    let got = std::fs::read_to_string(&out).unwrap();
    std::fs::remove_file(&out).ok();
    println!("{name} rate={:.1} block={block_kib} res={res} MB/s={got} resets={late} sent={}", rate as f64 / 1e6, sent / 1_000_000);
}

fn sink(listen: &str, rate: u64, seconds: f64, out: &str) {
    exact_timer();
    let (s, _) = listener(listen).accept().unwrap();
    let keep = s.try_clone().unwrap();
    let count = Arc::new(AtomicU64::new(0));
    let c = count.clone();
    std::thread::spawn(move || pump(s, None, rate, D::ZERO, c));
    std::thread::sleep(D::from_millis(700));
    let (a, t) = (count.load(Ordering::Relaxed), I::now());
    std::thread::sleep(D::from_secs_f64(seconds));
    let b = count.load(Ordering::Relaxed);
    std::fs::write(out, format!("{:.2}", (b - a) as f64 / t.elapsed().as_secs_f64() / 1e6)).unwrap();
    keep.shutdown(std::net::Shutdown::Both).ok();
}

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let n = |i: usize| a[i].parse::<f64>().unwrap();
    match a[0].as_str() {
        "relay" => relay(&a[1], &a[2], n(3) as u64, D::from_millis(n(4) as u64)),
        "send" => send(&a[1], n(2) as u64, n(3) as usize, n(4), &a[5]),
        "sink" => sink(&a[1], n(2) as u64, n(3), &a[4]),
        _ => panic!("usage"),
    }
}
